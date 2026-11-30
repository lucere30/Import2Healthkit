import Foundation
import HealthKit
import CoreLocation

/// 用户在界面上选定的导入范围。
struct ImportOptions {
    var selectedSources: Set<String>
    /// 来源优先级，从高到低（用于多来源累计数据去重）。
    var sourcePriority: [String]
    var selectedTypes: Set<String>
    var fromDate: Date?
    var toDate: Date?
    var importRoutes = true
    var associateWithWorkouts = true
    var dedupeCumulative = true
    /// 断点续传：这个序号（含）之前的单元已保存过。
    var resumeAfterUnit = 0

    /// 用来判断续传时选项是否与上次一致。
    var fingerprint: String {
        let parts = [
            selectedSources.sorted().joined(separator: ","),
            sourcePriority.joined(separator: ","),
            selectedTypes.sorted().joined(separator: ","),
            fromDate.map { String(Int($0.timeIntervalSince1970)) } ?? "-",
            toDate.map { String(Int($0.timeIntervalSince1970)) } ?? "-",
            "\(importRoutes)\(associateWithWorkouts)\(dedupeCumulative)",
        ]
        return SyncID.make(parts.joined(separator: "#"))
    }
}

struct ImportProgress {
    var unitsDone = 0
    var unitsTotal = 0
    var saved = 0
    var failed = 0
    var skipped = 0
    var workoutsSaved = 0
    var routesSaved = 0
    var status = ""
}

final class ImportStats {
    var saved: [String: Int] = [:]
    var failed: [String: Int] = [:]
    var notWritable: [String: Int] = [:]
    var filteredOut = 0
    var inCorrelation = 0
    var dedupSkipped = 0
    var dedupScaled = 0
    var unknownValue = 0
    var workoutsSaved = 0
    var workoutsFailed = 0
    var workoutsSynthStats = 0
    var routesSaved = 0
    var routesFailed = 0
    var resumedSkipped = 0

    var totalSaved: Int { saved.values.reduce(0, +) }
    var totalFailed: Int { failed.values.reduce(0, +) }
}

/// 第二遍：流式解析并写入 HealthKit。全部在一个后台线程里顺序执行。
final class ImportEngine: NSObject, XMLParserDelegate {

    // 外部依赖
    private let store: HKHealthStore
    private let scan: ScanResult
    private let opts: ImportOptions
    private let exportFolder: URL
    private let log: ImportLog
    private let writable: Set<String>
    private let onProgress: (ImportProgress) -> Void
    private let onCommit: (Int) -> Void
    private let isCancelled: () -> Bool

    // 工具
    private let units = UnitCache()
    private let devices = DeviceCache()
    private lazy var meta = MetadataConverter(units: units)
    private let typeInfo = TypeInfoCache()

    // 状态
    let stats = ImportStats()
    private var stack: [String] = []
    private var unitIndex = 0
    private var workoutOrdinal = -1
    private var elementCounter = 0
    private var cancelled = false
    /// 在等待解锁时被取消，最后一批没有保存成功，不能推进续传进度
    private var saveAborted = false
    private var deniedTypes: Set<String> = []

    private var curRecord: RawRecord?
    private var curCorrelation: RawCorrelation?
    private var curWorkout: RawWorkout?
    private var curRoute: RawRoute?

    private var pending: [HKObject] = []
    private let batchSize = 1_000
    /// 体能训练序号 -> 等待挂到该训练上的样本
    private var buckets: [Int: [HKSample]] = [:]

    // 去重索引：type -> (来源 -> 排名, 每个排名对应“比它优先的所有来源”的合并区间)
    private struct DedupeIndex {
        var rank: [String: Int]
        var higherUnion: [[Int32]]
    }
    private var dedupe: [String: DedupeIndex] = [:]
    /// 所选来源该类型的全部区间（用于判断体能训练是否已有明细数据）
    private var allUnion: [String: [Int32]] = [:]
    /// 每个来源的可导入体能训练：(start, end, ordinal, unitIndex)，按开始时间排序
    private var workoutIndex: [String: [(Int32, Int32, Int, Int)]] = [:]
    private var importableWorkouts: Set<Int> = []

    struct RawRecord {
        var attrs: [String: String]
        var meta: [(String, String)] = []
    }
    struct RawCorrelation {
        var attrs: [String: String]
        var meta: [(String, String)] = []
        var records: [RawRecord] = []
    }
    struct RawEvent {
        var attrs: [String: String]
        var meta: [(String, String)] = []
    }
    struct RawRoute {
        var attrs: [String: String]
        var meta: [(String, String)] = []
        var files: [String] = []
    }
    struct RawWorkout {
        var attrs: [String: String]
        var ordinal: Int
        var meta: [(String, String)] = []
        var events: [RawEvent] = []
        var statistics: [[String: String]] = []
        var routes: [RawRoute] = []
    }

    init(store: HKHealthStore, scan: ScanResult, options: ImportOptions, exportFolder: URL,
         writableTypes: Set<String>, log: ImportLog,
         onProgress: @escaping (ImportProgress) -> Void,
         onCommit: @escaping (Int) -> Void,
         isCancelled: @escaping () -> Bool) {
        self.store = store
        self.scan = scan
        self.opts = options
        self.exportFolder = exportFolder
        self.writable = writableTypes
        self.log = log
        self.onProgress = onProgress
        self.onCommit = onCommit
        self.isCancelled = isCancelled
        super.init()
    }

    // MARK: - 入口

    func run(xmlURL: URL) -> String? {
        prepareIndexes()
        log.write("开始导入。总单元 \(scan.totalUnits)，从第 \(opts.resumeAfterUnit + 1) 个开始。")
        guard let s = InputStream(url: xmlURL) else { return "无法打开文件" }
        let parser = XMLParser(stream: s)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()

        // 收尾：保存剩余批次
        let completedUnits = (curRecord != nil || curCorrelation != nil || curWorkout != nil) ? unitIndex - 1 : unitIndex
        if !pending.isEmpty {
            let batch = pending
            pending.removeAll()
            saveObjects(batch)
        }
        if cancelled || !ok {
            // 取消或解析中断时不保存挂起的训练明细：续传时它们会被重新收集并随训练一起保存
            if !saveAborted { onCommit(completedUnits) }
        } else {
            let leftovers = buckets.values.flatMap { $0 }
            if !leftovers.isEmpty {
                log.write("有 \(leftovers.count) 条训练期间记录没有找到对应训练，按普通记录保存。")
                saveObjects(leftovers)
            }
            onCommit(unitIndex)
        }
        buckets.removeAll()
        report(status: cancelled ? "已取消" : "完成")
        log.flush()

        if cancelled { return "已取消（进度已保存，可以继续）" }
        if !ok {
            let err = parser.parserError.map { $0.localizedDescription } ?? "未知"
            return "XML 解析在第 \(parser.lineNumber) 行中断：\(err)"
        }
        return nil
    }

    // MARK: - 预处理：去重索引、训练时间段索引

    private func passesFilters(source: String, type: String, start: Date) -> Bool {
        guard opts.selectedSources.contains(source), opts.selectedTypes.contains(type) else { return false }
        if let f = opts.fromDate, start < f { return false }
        if let t = opts.toDate, start > t { return false }
        return true
    }

    private func prepareIndexes() {
        // 1) 体能训练索引
        let wt = Mappings.workoutTypeIdentifier
        if opts.associateWithWorkouts, writable.contains(wt) {
            for (ordinal, w) in scan.workouts.enumerated() where passesFilters(source: w.source, type: wt, start: w.startDate) {
                workoutIndex[w.source, default: []].append((w.start, w.end, ordinal, w.unitIndex))
                importableWorkouts.insert(ordinal)
            }
            for k in workoutIndex.keys { workoutIndex[k]!.sort { $0.0 < $1.0 } }
        }

        // 2) 多来源去重索引
        for (type, bySource) in scan.cumulativeIntervals where opts.selectedTypes.contains(type) {
            let ordered = opts.sourcePriority.filter { opts.selectedSources.contains($0) && bySource[$0] != nil }
            if ordered.count >= 2 && opts.dedupeCumulative {
                var rank: [String: Int] = [:]
                var unions: [[Int32]] = [[]]
                for (i, src) in ordered.enumerated() {
                    rank[src] = i
                    if i > 0 { unions.append(Intervals.union(unions[i - 1], bySource[ordered[i - 1]]!)) }
                }
                dedupe[type] = DedupeIndex(rank: rank, higherUnion: unions)
                if Mappings.workoutAssociatedTypes.contains(type) {
                    allUnion[type] = Intervals.union(unions[ordered.count - 1], bySource[ordered[ordered.count - 1]]!)
                }
            } else if Mappings.workoutAssociatedTypes.contains(type) {
                var flat: [Int32] = []
                for src in ordered { flat.append(contentsOf: bySource[src]!) }
                allUnion[type] = Intervals.normalize(flat)
            }
        }
        scan.cumulativeIntervals = [:] // 释放内存
        let dd = dedupe.keys.map { Mappings.displayName($0) }.sorted().joined(separator: "、")
        log.write("多来源去重的类型：\(dd.isEmpty ? "无" : dd)")
    }

    // MARK: - XML 回调

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        let parent = stack.last
        stack.append(name)
        elementCounter += 1
        if elementCounter % 5_000 == 0 {
            report(status: "导入中…")
            if isCancelled() {
                cancelled = true
                parser.abortParsing()
                return
            }
        }

        switch name {
        case "Record":
            if parent == "HealthData" { unitIndex += 1 }
            if parent == "HealthData" || parent == "Correlation" { curRecord = RawRecord(attrs: a) }
        case "Correlation":
            if parent == "HealthData" {
                unitIndex += 1
                curCorrelation = RawCorrelation(attrs: a)
            }
        case "Workout":
            if parent == "HealthData" {
                unitIndex += 1
                workoutOrdinal += 1
                curWorkout = RawWorkout(attrs: a, ordinal: workoutOrdinal)
            }
        case "MetadataEntry":
            guard let k = a["key"], let v = a["value"] else { break }
            switch parent {
            case "Record": curRecord?.meta.append((k, v))
            case "Correlation": curCorrelation?.meta.append((k, v))
            case "Workout": curWorkout?.meta.append((k, v))
            case "WorkoutEvent":
                if stack.count >= 3 && stack[stack.count - 3] == "Workout", let n = curWorkout?.events.count, n > 0 {
                    curWorkout?.events[n - 1].meta.append((k, v))
                }
            case "WorkoutRoute": curRoute?.meta.append((k, v))
            default: break
            }
        case "WorkoutEvent":
            if parent == "Workout" { curWorkout?.events.append(RawEvent(attrs: a)) }
        case "WorkoutStatistics":
            if parent == "Workout" { curWorkout?.statistics.append(a) }
        case "WorkoutRoute":
            if parent == "Workout" { curRoute = RawRoute(attrs: a) }
        case "FileReference":
            if parent == "WorkoutRoute", let p = a["path"] { curRoute?.files.append(p) }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        stack.removeLast()
        let parent = stack.last
        switch name {
        case "Record":
            guard let r = curRecord else { break }
            curRecord = nil
            if parent == "HealthData" {
                handleTopRecord(r)
            } else if parent == "Correlation" {
                curCorrelation?.records.append(r)
            }
        case "Correlation":
            if parent == "HealthData", let c = curCorrelation {
                curCorrelation = nil
                if unitIndex > opts.resumeAfterUnit { handleCorrelation(c) } else { stats.resumedSkipped += 1 }
            }
        case "WorkoutRoute":
            if parent == "Workout", let r = curRoute {
                curWorkout?.routes.append(r)
                curRoute = nil
            }
        case "Workout":
            if parent == "HealthData", let w = curWorkout {
                curWorkout = nil
                if unitIndex > opts.resumeAfterUnit {
                    handleWorkout(w)
                } else {
                    stats.resumedSkipped += 1
                }
            }
        default:
            break
        }
    }

    // MARK: - 进度

    private func report(status: String) {
        var p = ImportProgress()
        p.unitsDone = unitIndex
        p.unitsTotal = scan.totalUnits
        p.saved = stats.totalSaved
        p.failed = stats.totalFailed
        p.skipped = stats.filteredOut + stats.dedupSkipped + stats.notWritable.values.reduce(0, +) + stats.inCorrelation
        p.workoutsSaved = stats.workoutsSaved
        p.routesSaved = stats.routesSaved
        p.status = status
        onProgress(p)
    }

    // MARK: - 普通记录

    private func handleTopRecord(_ r: RawRecord) {
        guard let type = r.attrs["type"], let source = r.attrs["sourceName"],
              let startStr = r.attrs["startDate"], let endStr = r.attrs["endDate"],
              var start = FastDate.parse(startStr), let end = FastDate.parse(endStr) else {
            if unitIndex > opts.resumeAfterUnit {
                stats.failed["(字段缺失)", default: 0] += 1
                log.limited("missing", "记录缺少必要字段：\(r.attrs)")
            }
            return
        }
        if start > end { start = end } // 个别记录开始时间晚于结束时间，HealthKit 会拒绝
        guard passesFilters(source: source, type: type, start: start) else {
            if unitIndex > opts.resumeAfterUnit { stats.filteredOut += 1 }
            return
        }
        if !writable.contains(type) || deniedTypes.contains(type) {
            if unitIndex > opts.resumeAfterUnit { stats.notWritable[type, default: 0] += 1 }
            return
        }
        if let corrType = scan.correlationChildKeys[ScanResult.recordKey(r.attrs)],
           opts.selectedTypes.contains(corrType) {
            // 这条记录会随血压/食物组合记录一起导入
            if unitIndex > opts.resumeAfterUnit { stats.inCorrelation += 1 }
            return
        }

        // 多来源去重：被更优先来源覆盖的部分按比例扣除
        var scale = 1.0
        let s32 = secFloor(start), e32 = secCeil(end)
        if let idx = dedupe[type], let rank = idx.rank[source], rank > 0 {
            let u = idx.higherUnion[rank]
            if e32 <= s32 {
                if Intervals.contains(u, s32) {
                    if unitIndex > opts.resumeAfterUnit { stats.dedupSkipped += 1 }
                    return
                }
            } else {
                let ov = Intervals.overlap(u, s32, e32)
                let frac = 1.0 - Double(ov) / Double(e32 - s32)
                if frac < 0.01 {
                    if unitIndex > opts.resumeAfterUnit { stats.dedupSkipped += 1 }
                    return
                }
                if frac < 0.999 {
                    scale = frac
                    if unitIndex > opts.resumeAfterUnit { stats.dedupScaled += 1 }
                }
            }
        }

        // 是否挂到某次体能训练上
        var bucketOrdinal: Int?
        var bucketWorkoutUnit = 0
        if opts.associateWithWorkouts, Mappings.workoutAssociatedTypes.contains(type), let list = workoutIndex[source] {
            // 二分找最后一个 start <= s32 的训练
            var lo = 0, hi = list.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if list[mid].0 <= s32 { lo = mid + 1 } else { hi = mid }
            }
            if lo > 0 {
                let w = list[lo - 1]
                if e32 <= w.1 { bucketOrdinal = w.2; bucketWorkoutUnit = w.3 }
            }
        }

        // 断点续传：已保存过的单元跳过；但“挂在尚未保存的训练上”的记录当时没有单独保存，需要重新收集。
        if unitIndex <= opts.resumeAfterUnit {
            guard bucketOrdinal != nil, bucketWorkoutUnit > opts.resumeAfterUnit else {
                stats.resumedSkipped += 1
                return
            }
        }

        let (sample, err) = makeSample(type: type, attrs: r.attrs, meta: r.meta, start: start, end: end,
                                       scale: scale, startStr: startStr, endStr: endStr)
        guard let smp = sample else {
            stats.failed[type, default: 0] += 1
            log.limited("make-\(type)", "无法创建 \(Mappings.displayName(type)) 样本：\(err ?? "?")  原始：\(r.attrs)")
            return
        }
        if let o = bucketOrdinal {
            buckets[o, default: []].append(smp)
        } else {
            pending.append(smp)
            if pending.count >= batchSize { flushPending() }
        }
    }

    /// 创建数量型或分类型样本。返回 (样本, 错误描述)。
    private func makeSample(type: String, attrs: [String: String], meta rawMeta: [(String, String)],
                            start: Date, end: Date, scale: Double, startStr: String, endStr: String) -> (HKSample?, String?) {
        let source = attrs["sourceName"] ?? ""
        let device = devices.device(for: attrs["device"])
        var md = meta.convert(rawMeta)
        md[HKMetadataKeySyncIdentifier] = SyncID.make(type, startStr, endStr, attrs["value"] ?? "", source, attrs["unit"] ?? "") as NSString
        md[HKMetadataKeySyncVersion] = NSNumber(value: 1)
        md[MetadataConverter.sourceKey] = source as NSString
        if let v = attrs["sourceVersion"] { md[MetadataConverter.sourceVersionKey] = v as NSString }

        if type.hasPrefix("HKQuantityTypeIdentifier") {
            guard let qt = HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: type)) else {
                return (nil, "系统不认识该类型")
            }
            guard let unitStr = attrs["unit"], let unit = units.unit(unitStr) else {
                return (nil, "无法识别单位 \(attrs["unit"] ?? "(空)")")
            }
            guard let raw = attrs["value"], let v = Double(raw) else { return (nil, "数值无效") }
            let (s, ex) = objcTry { () -> HKSample? in
                HKQuantitySample(type: qt, quantity: HKQuantity(unit: unit, doubleValue: v * scale),
                                 start: start, end: end, device: device, metadata: md)
            }
            return (s, ex)
        }
        if type.hasPrefix("HKCategoryTypeIdentifier") {
            guard let ct = HKObjectType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: type)) else {
                return (nil, "系统不认识该类型")
            }
            guard let v = Mappings.categoryValue(attrs["value"]) else {
                stats.unknownValue += 1
                return (nil, "无法识别的分类值 \(attrs["value"] ?? "")")
            }
            let (s, ex) = objcTry { () -> HKSample? in
                HKCategorySample(type: ct, value: v, start: start, end: end, device: device, metadata: md)
            }
            return (s, ex)
        }
        return (nil, "不支持的数据类型")
    }

    // MARK: - 组合记录（血压、食物）

    private func handleCorrelation(_ c: RawCorrelation) {
        guard let type = c.attrs["type"], let source = c.attrs["sourceName"],
              let startStr = c.attrs["startDate"], let endStr = c.attrs["endDate"],
              let start = FastDate.parse(startStr), let end = FastDate.parse(endStr) else {
            stats.failed["(组合记录字段缺失)", default: 0] += 1
            return
        }
        guard passesFilters(source: source, type: type, start: start) else { stats.filteredOut += 1; return }

        var children: [HKSample] = []
        for r in c.records {
            guard let ct = r.attrs["type"], let cs = r.attrs["startDate"], let ce = r.attrs["endDate"],
                  let sd = FastDate.parse(cs), let ed = FastDate.parse(ce) else { continue }
            guard writable.contains(ct), !deniedTypes.contains(ct) else {
                stats.notWritable[ct, default: 0] += 1
                continue
            }
            let (s, err) = makeSample(type: ct, attrs: r.attrs, meta: r.meta, start: sd, end: ed, scale: 1, startStr: cs, endStr: ce)
            if let s = s { children.append(s) } else {
                log.limited("corr-child", "组合记录子项创建失败：\(err ?? "?")")
            }
        }
        guard !children.isEmpty else { return }

        guard let corrType = HKObjectType.correlationType(forIdentifier: HKCorrelationTypeIdentifier(rawValue: type)) else {
            pending.append(contentsOf: children as [HKObject])
            return
        }
        var md = meta.convert(c.meta)
        md[HKMetadataKeySyncIdentifier] = SyncID.make(type, startStr, endStr, source) as NSString
        md[HKMetadataKeySyncVersion] = NSNumber(value: 1)
        md[MetadataConverter.sourceKey] = source as NSString
        let device = devices.device(for: c.attrs["device"])
        let (corr, ex) = objcTry { () -> HKCorrelation? in
            HKCorrelation(type: corrType, start: start, end: end, objects: Set(children), device: device, metadata: md)
        }
        if let corr = corr {
            pending.append(corr)
        } else {
            log.limited("corr", "无法创建组合记录 \(Mappings.displayName(type))，改为分别保存子项：\(ex ?? "?")")
            pending.append(contentsOf: children as [HKObject])
        }
        if pending.count >= batchSize { flushPending() }
    }

    // MARK: - 保存（带错误回退）

    private func flushPending() {
        guard !pending.isEmpty else {
            if unitIndex > opts.resumeAfterUnit { onCommit(unitIndex) }
            return
        }
        let batch = pending
        pending.removeAll(keepingCapacity: true)
        saveObjects(batch)
        if !saveAborted { onCommit(unitIndex) }
        report(status: "导入中…")
    }

    private static func typeID(_ o: HKObject) -> String {
        (o as? HKSample)?.sampleType.identifier ?? "?"
    }

    /// 保存一组对象。整批失败时二分拆开，定位到具体出错的那一条。
    private func saveObjects(_ objs: [HKObject]) {
        if objs.isEmpty { return }
        if saveAborted { return }
        let err = saveWithUnlockWait(objs)
        if saveAborted { return }
        if err == nil {
            for o in objs { stats.saved[Self.typeID(o), default: 0] += 1 }
            return
        }
        if objs.count > 1 {
            let mid = objs.count / 2
            saveObjects(Array(objs[..<mid]))
            saveObjects(Array(objs[mid...]))
            return
        }
        // 单条失败
        let o = objs[0]
        let t = Self.typeID(o)
        if err!.isAuthorizationProblem {
            if !deniedTypes.contains(t) {
                deniedTypes.insert(t)
                log.write("【未授权】\(Mappings.displayName(t))（\(t)）写入被拒绝，可能在授权界面里没有打开。后续该类型全部跳过。")
            }
            stats.failed[t, default: 0] += 1
            return
        }
        // 用最精简的元数据再试一次
        if let rebuilt = rebuildMinimal(o), saveWithUnlockWait([rebuilt]) == nil {
            stats.saved[t, default: 0] += 1
            log.limited("meta-\(t)", "\(Mappings.displayName(t))：原始元数据不被接受，已去掉元数据后保存。原错误 \(err!.shortText)")
            return
        }
        stats.failed[t, default: 0] += 1
        log.limited("save-\(t)", "保存 \(Mappings.displayName(t)) 失败：\(err!.shortText)  时间 \((o as? HKSample)?.startDate.description ?? "")")
    }

    private func rebuildMinimal(_ o: HKObject) -> HKObject? {
        let md = MetadataConverter.minimal(o.metadata)
        if let q = o as? HKQuantitySample {
            return objcTry { () -> HKObject? in
                HKQuantitySample(type: q.quantityType, quantity: q.quantity, start: q.startDate, end: q.endDate, device: q.device, metadata: md)
            }.0
        }
        if let c = o as? HKCategorySample {
            return objcTry { () -> HKObject? in
                HKCategorySample(type: c.categoryType, value: c.value, start: c.startDate, end: c.endDate, device: c.device, metadata: md)
            }.0
        }
        return nil
    }

    /// 手机锁屏时 HealthKit 数据库不可访问，等待解锁后重试。
    private func saveWithUnlockWait(_ objs: [HKObject]) -> Error? {
        while true {
            let err = waitBool { done in
                store.save(objs) { ok, e in done(ok, e) }
            }
            guard let e = err, e.isDatabaseInaccessible else { return err }
            report(status: "手机已锁屏，HealthKit 暂不可写，解锁后自动继续…")
            if isCancelled() { cancelled = true; saveAborted = true; return e }
            Thread.sleep(forTimeInterval: 3)
        }
    }

    // MARK: - 体能训练

    private func handleWorkout(_ w: RawWorkout) {
        let bucket = buckets.removeValue(forKey: w.ordinal) ?? []
        let wt = Mappings.workoutTypeIdentifier
        guard let source = w.attrs["sourceName"],
              let startStr = w.attrs["startDate"], let endStr = w.attrs["endDate"],
              let start = FastDate.parse(startStr), let end = FastDate.parse(endStr),
              importableWorkouts.contains(w.ordinal) || (!opts.associateWithWorkouts && passesFilters(source: source, type: wt, start: start)),
              writable.contains(wt), !deniedTypes.contains(wt)
        else {
            if !bucket.isEmpty { pending.append(contentsOf: bucket as [HKObject]) }
            stats.filteredOut += 1
            flushPending()
            return
        }

        let activity = Mappings.workoutActivityType(w.attrs["workoutActivityType"])
        let device = devices.device(for: w.attrs["device"])
        var md = meta.convert(w.meta)
        md[HKMetadataKeySyncIdentifier] = SyncID.make("workout", w.attrs["workoutActivityType"] ?? "", startStr, endStr, source) as NSString
        md[HKMetadataKeySyncVersion] = NSNumber(value: 1)
        md[MetadataConverter.sourceKey] = source as NSString

        let extra = synthesizedStatistics(w, activity: activity, start: start, end: end, bucket: bucket, source: source)
        let events = makeEvents(w, start: start, end: end)

        var workout: HKWorkout?
        var lastError = ""
        for attempt in 0..<2 {
            let full = attempt == 0
            let result = buildWorkout(activity: activity, meta: w.meta, device: device, start: start, end: end,
                                      samples: bucket + extra, events: full ? events : [],
                                      metadata: full ? md : (MetadataConverter.minimal(md) ?? [:]))
            if let wk = result.0 { workout = wk; break }
            lastError = result.1 ?? "?"
            if cancelled { break }
        }

        guard let savedWorkout = workout else {
            stats.workoutsFailed += 1
            log.limited("workout", "体能训练保存失败（\(startStr) \(Mappings.displayName(w.attrs["workoutActivityType"] ?? ""))）：\(lastError)；其期间的明细记录将按普通记录保存。")
            if !bucket.isEmpty { pending.append(contentsOf: bucket as [HKObject]) }
            flushPending()
            return
        }
        stats.workoutsSaved += 1
        for s in bucket { stats.saved[s.sampleType.identifier, default: 0] += 1 }
        for s in extra { stats.saved[s.sampleType.identifier, default: 0] += 1 }
        stats.saved[wt, default: 0] += 1

        if opts.importRoutes {
            for r in w.routes { saveRoute(r, workout: savedWorkout) }
        }
        flushPending()
    }

    /// 没有明细数据的训练（旧版导出或第三方 App 只记了总数），用训练汇总值补一条样本，保证“健身”里能看到距离/能量。
    private func synthesizedStatistics(_ w: RawWorkout, activity: HKWorkoutActivityType, start: Date, end: Date,
                                       bucket: [HKSample], source: String) -> [HKSample] {
        var sums: [(String, String, String)] = [] // (type, value, unit)
        for st in w.statistics {
            if let t = st["type"], let sum = st["sum"], let u = st["unit"] { sums.append((t, sum, u)) }
        }
        if sums.isEmpty {
            if let v = w.attrs["totalEnergyBurned"], let u = w.attrs["totalEnergyBurnedUnit"] {
                sums.append(("HKQuantityTypeIdentifierActiveEnergyBurned", v, u))
            }
            if let v = w.attrs["totalDistance"], let u = w.attrs["totalDistanceUnit"] {
                sums.append((Mappings.distanceTypeIdentifier(for: activity), v, u))
            }
        }
        let bucketTypes = Set(bucket.map { $0.sampleType.identifier })
        let s32 = secFloor(start), e32 = secCeil(end)
        var out: [HKSample] = []
        for (type, valueStr, unitStr) in sums {
            guard Mappings.workoutAssociatedTypes.contains(type), typeInfo.isCumulative(type),
                  opts.selectedTypes.contains(type) || scan.typeCounts[type] == nil,
                  writable.contains(type), !deniedTypes.contains(type),
                  !bucketTypes.contains(type),
                  let v = Double(valueStr), v > 0, let unit = units.unit(unitStr),
                  let qt = HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: type))
            else { continue }
            // 所选来源在训练期间已有该类型明细 -> 不补，避免重复计算
            if let u = allUnion[type], Intervals.overlap(u, s32, e32) > 0 { continue }
            let md: [String: Any] = [
                HKMetadataKeySyncIdentifier: SyncID.make("wstat", type, w.attrs["startDate"] ?? "", source) as NSString,
                HKMetadataKeySyncVersion: NSNumber(value: 1),
                MetadataConverter.sourceKey: source as NSString,
            ]
            let (s, _) = objcTry { () -> HKSample? in
                HKQuantitySample(type: qt, quantity: HKQuantity(unit: unit, doubleValue: v), start: start, end: end, device: nil, metadata: md)
            }
            if let s = s { out.append(s); stats.workoutsSynthStats += 1 }
        }
        return out
    }

    private func makeEvents(_ w: RawWorkout, start: Date, end: Date) -> [HKWorkoutEvent] {
        var out: [HKWorkoutEvent] = []
        for e in w.events {
            guard let t = e.attrs["type"].flatMap({ Mappings.workoutEventTypes[$0] }),
                  let d = e.attrs["date"].flatMap(FastDate.parse) else { continue }
            var secs = 0.0
            if let durStr = e.attrs["duration"], let dur = Double(durStr) {
                let unitStr = e.attrs["durationUnit"] ?? "min"
                if let u = units.unit(unitStr) {
                    let (q, _) = objcTry { () -> Double? in HKQuantity(unit: u, doubleValue: dur).doubleValue(for: .second()) }
                    secs = q ?? 0
                }
            }
            let interval = DateInterval(start: d, duration: max(0, secs))
            guard interval.start >= start, interval.end <= end else { continue }
            let md = meta.convert(e.meta)
            let (ev, _) = objcTry { () -> HKWorkoutEvent? in
                HKWorkoutEvent(type: t, dateInterval: interval, metadata: md.isEmpty ? nil : md)
            }
            if let ev = ev { out.append(ev) }
        }
        return out.sorted { $0.dateInterval.start < $1.dateInterval.start }
    }

    private func buildWorkout(activity: HKWorkoutActivityType, meta rawMeta: [(String, String)], device: HKDevice?,
                              start: Date, end: Date, samples: [HKSample], events: [HKWorkoutEvent],
                              metadata: [String: Any]) -> (HKWorkout?, String?) {
        let config = HKWorkoutConfiguration()
        config.activityType = activity
        var dict: [String: String] = [:]
        for (k, v) in rawMeta { dict[k] = v }
        if let indoor = dict[HKMetadataKeyIndoorWorkout] {
            config.locationType = (indoor == "1") ? .indoor : .outdoor
        }
        if activity == .swimming {
            if let loc = dict[HKMetadataKeySwimmingLocationType].flatMap({ Int($0) }),
               let sl = HKWorkoutSwimmingLocationType(rawValue: loc) {
                config.swimmingLocationType = sl
            }
            if let lap = dict[HKMetadataKeyLapLength], let q = meta.typedValue(lap) as? HKQuantity {
                config.lapLength = q
            }
        }

        let (builderOpt, ex) = objcTry { () -> HKWorkoutBuilder? in
            HKWorkoutBuilder(healthStore: store, configuration: config, device: device)
        }
        guard let builder = builderOpt else { return (nil, "无法创建训练构建器：\(ex ?? "?")") }

        func fail(_ msg: String) -> (HKWorkout?, String?) {
            builder.discardWorkout()
            return (nil, msg)
        }

        var thrown: String?
        var stepErr: Error?

        thrown = I2HObjC.catchException {
            stepErr = waitBool { done in builder.beginCollection(withStart: start) { ok, e in done(ok, e) } }
        }
        if let t = thrown { return fail("开始失败：\(t)") }
        if let e = stepErr { return fail("开始失败：\(e.shortText)") }

        if !samples.isEmpty {
            // 分块添加，避免单次过大
            var i = 0
            while i < samples.count {
                let chunk = Array(samples[i..<min(i + 2_000, samples.count)])
                thrown = I2HObjC.catchException {
                    stepErr = waitBool { done in builder.add(chunk) { ok, e in done(ok, e) } }
                }
                if let t = thrown { return fail("添加明细失败：\(t)") }
                if let e = stepErr {
                    if e.isDatabaseInaccessible { return fail("手机锁屏导致写入失败") }
                    return fail("添加明细失败：\(e.shortText)")
                }
                i += 2_000
            }
        }

        if !events.isEmpty {
            thrown = I2HObjC.catchException {
                stepErr = waitBool { done in builder.addWorkoutEvents(events) { ok, e in done(ok, e) } }
            }
            if thrown != nil || stepErr != nil {
                log.limited("events", "训练事件（暂停/分段）未能添加，已忽略：\(thrown ?? stepErr?.shortText ?? "")")
            }
        }

        if !metadata.isEmpty {
            thrown = I2HObjC.catchException {
                stepErr = waitBool { done in builder.addMetadata(metadata) { ok, e in done(ok, e) } }
            }
            if thrown != nil || stepErr != nil {
                // 原始元数据不被接受时，只保留本工具自己的键再试，不让整次训练失败
                log.limited("workout-meta", "训练元数据未被接受，已改用精简元数据：\(thrown ?? stepErr?.shortText ?? "")")
                let minimal = MetadataConverter.minimal(metadata) ?? [:]
                if !minimal.isEmpty {
                    thrown = I2HObjC.catchException {
                        stepErr = waitBool { done in builder.addMetadata(minimal) { ok, e in done(ok, e) } }
                    }
                    if let t = thrown { return fail("元数据异常：\(t)") }
                    if let e = stepErr { return fail("元数据失败：\(e.shortText)") }
                }
            }
        }

        thrown = I2HObjC.catchException {
            stepErr = waitBool { done in builder.endCollection(withEnd: end) { ok, e in done(ok, e) } }
        }
        if let t = thrown { return fail("结束失败：\(t)") }
        if let e = stepErr { return fail("结束失败：\(e.shortText)") }

        var workout: HKWorkout?
        thrown = I2HObjC.catchException {
            let (wk, e) = waitValue { (done: @escaping (HKWorkout?, Error?) -> Void) in
                builder.finishWorkout { wk, e in done(wk, e) }
            }
            workout = wk
            stepErr = e
        }
        if let t = thrown { return fail("完成失败：\(t)") }
        if let wk = workout { return (wk, nil) }
        return fail("完成失败：\(stepErr?.shortText ?? "未返回训练")")
    }

    private func saveRoute(_ r: RawRoute, workout: HKWorkout) {
        var locations: [CLLocation] = []
        for path in r.files {
            let rel = path.hasPrefix("/") ? String(path.dropFirst()) : path
            let url = exportFolder.appendingPathComponent(rel)
            guard FileManager.default.fileExists(atPath: url.path) else {
                stats.routesFailed += 1
                log.limited("route-missing", "找不到路线文件：\(rel)")
                continue
            }
            locations.append(contentsOf: GPXRouteParser.parse(url: url))
        }
        guard !locations.isEmpty else { return }

        let builder = HKWorkoutRouteBuilder(healthStore: store, device: nil)
        var i = 0
        while i < locations.count {
            let chunk = Array(locations[i..<min(i + 1_000, locations.count)])
            var err: Error?
            let ex = I2HObjC.catchException {
                err = waitBool { done in builder.insertRouteData(chunk) { ok, e in done(ok, e) } }
            }
            if ex != nil || err != nil {
                stats.routesFailed += 1
                log.limited("route", "写入路线点失败：\(ex ?? err?.shortText ?? "")")
                builder.discard()
                return
            }
            i += 1_000
        }
        var err: Error?
        let ex = I2HObjC.catchException {
            let (_, e) = waitValue { (done: @escaping (HKWorkoutRoute?, Error?) -> Void) in
                builder.finishRoute(with: workout, metadata: nil) { route, e in done(route, e) }
            }
            err = e
        }
        if ex != nil || err != nil {
            stats.routesFailed += 1
            log.limited("route", "完成路线失败：\(ex ?? err?.shortText ?? "")")
        } else {
            stats.routesSaved += 1
        }
    }
}
