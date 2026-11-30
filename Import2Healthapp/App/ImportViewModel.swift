import Foundation
import HealthKit
import UIKit
import SwiftUI

final class AtomicFlag {
    private let lock = NSLock()
    private var v = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return v }
        set { lock.lock(); v = newValue; lock.unlock() }
    }
}

struct SourceRow: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let count: Int
    var selected: Bool
}

struct TypeRow: Identifiable, Equatable {
    var id: String { identifier }
    let identifier: String
    let count: Int
    var selected: Bool
    let readOnly: Bool
}

enum Phase: Equatable {
    case idle, scanning, scanned, importing, finished
}

final class ImportViewModel: ObservableObject {
    let store = HKHealthStore()

    @Published var entitlementOK: Bool?
    @Published var entitlementMessage = "正在检查…"

    @Published var folderURL: URL?
    @Published var xmlURL: URL?
    @Published var xmlSize: Int64 = 0
    @Published var folderMessage: String?

    @Published var phase: Phase = .idle
    @Published var scanFraction = 0.0
    @Published var scanUnits = 0
    @Published var scanStatus = ""
    /// 本次导入是否已经成功完成（用于提示不要重复导入）
    @Published var importSucceeded = false
    /// 实际用于解析的文件：通常是原文件；原文件格式有问题时为修复后的副本
    private var parseURL: URL?
    @Published var scan: ScanResult?

    @Published var sources: [SourceRow] = []
    @Published var types: [TypeRow] = []
    @Published var useFromDate = false
    @Published var fromDate = Date(timeIntervalSince1970: 0)
    @Published var useToDate = false
    @Published var toDate = Date()
    @Published var importRoutes = true
    @Published var associateWithWorkouts = true
    @Published var dedupeCumulative = true
    @Published var resumeAvailableUnit: Int?
    @Published var useResume = true

    @Published var progress = ImportProgress()
    @Published var errorText: String?
    @Published var summary: String?
    @Published var logURL: URL?

    private let cancelFlag = AtomicFlag()
    private var lastUIUpdate = Date.distantPast
    private let uiLock = NSLock()

    // MARK: - 环境检查

    func checkEntitlement() {
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let status = HealthAuth.checkEntitlement(store: store)
            DispatchQueue.main.async {
                switch status {
                case .ok:
                    self.entitlementOK = true
                    self.entitlementMessage = "HealthKit 可用"
                case .unavailable(let msg):
                    self.entitlementOK = false
                    self.entitlementMessage = msg
                }
            }
        }
    }

    // MARK: - 选择文件夹

    func pickedFolder(_ url: URL) {
        folderURL?.stopAccessingSecurityScopedResource()
        _ = url.startAccessingSecurityScopedResource()
        folderURL = url
        scan = nil
        parseURL = nil
        importSucceeded = false
        phase = .idle
        summary = nil
        errorText = nil

        guard let xml = findExportXML(in: url) else {
            xmlURL = nil
            folderMessage = "在这个文件夹里没找到 export.xml（中文系统叫“导出.xml”）。请选择解压后的 apple_health_export 文件夹。"
            return
        }
        xmlURL = xml
        xmlSize = (try? xml.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { Int64($0) } ?? 0
        // 子文件夹按内容识别（不依赖文件夹名称）：.gpx = 运动路线，.csv = 心电图
        var gpxCount = 0, ecgCount = 0
        let base = xml.deletingLastPathComponent()
        if let subs = try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: [.isDirectoryKey]) {
            for d in subs where (try? d.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                let files = (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []
                gpxCount += files.filter { $0.lowercased().hasSuffix(".gpx") }.count
                ecgCount += files.filter { $0.lowercased().hasSuffix(".csv") }.count
            }
        }
        var msg = "找到 \(xml.lastPathComponent)（\(ByteCountFormatter.string(fromByteCount: xmlSize, countStyle: .file))）"
        msg += gpxCount > 0 ? "，运动路线 \(gpxCount) 条" : "，没有运动路线文件"
        if ecgCount > 0 { msg += "；心电图 \(ecgCount) 份（Apple 只允许读取，无法导入）" }
        msg += "。另一个 *_cda.xml 是同一批数据的子集，不需要处理。"
        folderMessage = msg
        refreshResumeInfo()
    }

    private func findExportXML(in folder: URL) -> URL? {
        let fm = FileManager.default
        let candidatesDirs = [folder, folder.appendingPathComponent("apple_health_export")]
        for dir in candidatesDirs {
            for name in ["export.xml", "导出.xml"] {
                let u = dir.appendingPathComponent(name)
                if fm.fileExists(atPath: u.path) { return u }
            }
            // 其它语言的系统文件名不同：取最大的、不是 _cda 的 xml
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) {
                let xmls = items.filter { $0.pathExtension.lowercased() == "xml" && !$0.lastPathComponent.contains("_cda") }
                let best = xmls.max { a, b in
                    ((try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) <
                    ((try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
                if let b = best { return b }
            }
        }
        return nil
    }

    // MARK: - 扫描

    func startScan() {
        guard let url = xmlURL else { return }
        phase = .scanning
        scanFraction = 0
        scanUnits = 0
        scanStatus = "正在扫描…"
        errorText = nil
        importSucceeded = false
        cancelFlag.value = false
        UIApplication.shared.isIdleTimerDisabled = true
        let size = xmlSize

        let t = Thread { [weak self] in
            guard let self = self else { return }
            var errText: String?
            var result: ScanResult?
            var usedURL: URL?
            var coordErr: NSError?
            let isCancelled: () -> Bool = { [weak self] in self?.cancelFlag.value ?? true }
            let onScan: (Double, Int) -> Void = { [weak self] f, n in
                self?.throttledMain { self?.scanFraction = f; self?.scanUnits = n }
            }
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordErr) { readURL in
                let scanner = ExportScanner(totalBytes: size, onProgress: onScan, isCancelled: isCancelled)
                errText = scanner.run(url: readURL)
                result = scanner.result
                usedURL = readURL
                guard scanner.xmlError, !isCancelled() else { return }

                // 原文件有已知格式瑕疵：生成修复副本后重新扫描
                let firstError = errText ?? ""
                let cleaned = Self.cleanedCopyURL()
                let free = (try? cleaned.deletingLastPathComponent()
                    .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                    .volumeAvailableCapacityForImportantUsage) ?? nil
                if let free = free, free < size + (200 << 20) {
                    errText = firstError + "\n\n尝试自动修复需要约 \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) 空余空间，当前不足。请清理空间后重新扫描。"
                    return
                }
                DispatchQueue.main.async {
                    self.scanStatus = "原文件有已知的格式瑕疵（\(firstError)），正在生成修复副本…"
                    self.scanFraction = 0
                }
                let fix = ExportSanitizer.sanitize(input: readURL, output: cleaned, totalBytes: size,
                                                   onProgress: { f in onScan(f, 0) }, isCancelled: isCancelled)
                if let e = fix.error {
                    errText = firstError + "\n\n自动修复失败：\(e)"
                    return
                }
                DispatchQueue.main.async {
                    self.scanStatus = "修复完成（去掉 DTD \(fix.removedDTDLines) 行、非法字符 \(fix.removedControlChars) 个、重复属性 \(fix.fixedDuplicateAttributes) 处），正在重新扫描…"
                    self.scanFraction = 0
                }
                let size2 = Int64((try? cleaned.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                let scanner2 = ExportScanner(totalBytes: size2, onProgress: onScan, isCancelled: isCancelled)
                errText = scanner2.run(url: cleaned)
                if errText != nil {
                    errText = "修复后仍无法解析：\(errText!)\n（原始错误：\(firstError)）请把这段信息发给开发者。"
                }
                result = scanner2.result
                usedURL = cleaned
            }
            if let e = coordErr { errText = "无法读取文件：\(e.localizedDescription)" }
            let finalError = errText
            let finalResult = result
            let finalURL = usedURL
            DispatchQueue.main.async {
                UIApplication.shared.isIdleTimerDisabled = false
                if let e = finalError {
                    self.errorText = e
                    self.phase = .idle
                    return
                }
                if let r = finalResult {
                    self.parseURL = finalURL
                    self.applyScan(r)
                }
            }
        }
        t.stackSize = 16 << 20
        t.qualityOfService = .userInitiated
        t.start()
    }

    func cancel() { cancelFlag.value = true }

    static func cleanedCopyURL() -> URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("export-cleaned.xml")
    }

    /// 导入成功后删除修复副本，释放空间
    private func removeCleanedCopy() {
        try? FileManager.default.removeItem(at: Self.cleanedCopyURL())
    }

    /// 能否写入：Apple 只读的类型、或系统不认识的数据类型（如 HKDataTypeSleepDurationGoal）都不能导入
    static func isImportable(_ id: String) -> Bool {
        if Mappings.knownReadOnly.contains(id) { return false }
        if id.hasPrefix("HKCorrelationTypeIdentifier") { return true }
        return HealthAuth.sampleType(for: id) != nil
    }

    private func applyScan(_ r: ScanResult) {
        scan = r
        // 默认优先级：Apple Watch > iPhone > 其它（按条数）
        func rank(_ s: String) -> Int {
            let l = s.lowercased()
            if l.contains("watch") { return 0 }
            if l.contains("iphone") { return 1 }
            return 2
        }
        sources = r.sourceCounts
            .sorted { (rank($0.key), -$0.value) < (rank($1.key), -$1.value) }
            .map { SourceRow(name: $0.key, count: $0.value, selected: true) }
        types = r.typeCounts
            .sorted { $0.value > $1.value }
            .map { TypeRow(identifier: $0.key, count: $0.value,
                           selected: Self.isImportable($0.key),
                           readOnly: !Self.isImportable($0.key)) }
        if let min = r.minDate { fromDate = min }
        if let max = r.maxDate { toDate = max }
        phase = .scanned
        refreshResumeInfo()
    }

    // MARK: - 断点续传

    private var fileKey: String {
        guard let u = xmlURL else { return "" }
        let mtime = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
        return "\(xmlSize)-\(Int(mtime))"
    }

    private func refreshResumeInfo() {
        let d = UserDefaults.standard
        if d.string(forKey: "resume.file") == fileKey, d.integer(forKey: "resume.unit") > 0 {
            resumeAvailableUnit = d.integer(forKey: "resume.unit")
        } else {
            resumeAvailableUnit = nil
        }
    }

    private func saveResume(unit: Int, fingerprint: String, fileKey: String) {
        let d = UserDefaults.standard
        d.set(fileKey, forKey: "resume.file")
        d.set(fingerprint, forKey: "resume.fingerprint")
        d.set(unit, forKey: "resume.unit")
    }

    func clearResume() {
        let d = UserDefaults.standard
        d.removeObject(forKey: "resume.file")
        d.removeObject(forKey: "resume.fingerprint")
        d.removeObject(forKey: "resume.unit")
        resumeAvailableUnit = nil
    }

    // MARK: - 导入

    func buildOptions() -> ImportOptions {
        var o = ImportOptions(
            selectedSources: Set(sources.filter(\.selected).map(\.name)),
            sourcePriority: sources.map(\.name),
            selectedTypes: Set(types.filter(\.selected).map(\.identifier)),
            fromDate: useFromDate ? Calendar.current.startOfDay(for: fromDate) : nil,
            toDate: useToDate ? Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: toDate)) : nil)
        o.importRoutes = importRoutes
        o.associateWithWorkouts = associateWithWorkouts
        o.dedupeCumulative = dedupeCumulative
        return o
    }

    var resumeMatchesOptions: Bool {
        UserDefaults.standard.string(forKey: "resume.fingerprint") == buildOptions().fingerprint
    }

    func startImport() {
        guard let scan = scan, let originalXML = xmlURL else { return }
        let xml = parseURL ?? originalXML
        var builtOpts = buildOptions()
        if useResume, let u = resumeAvailableUnit, resumeMatchesOptions { builtOpts.resumeAfterUnit = u }
        let opts = builtOpts
        let fingerprint = opts.fingerprint
        let resumeFileKey = fileKey
        let exportFolder = xml.deletingLastPathComponent()

        // 申请权限的类型：组合记录（血压/食物）本身不能直接申请，要申请其子类型
        var authIDs = Set<String>()
        for t in opts.selectedTypes {
            if t.hasPrefix("HKCorrelationTypeIdentifier") {
                authIDs.formUnion(scan.correlationChildTypes[t] ?? [])
            } else {
                authIDs.insert(t)
            }
        }
        // 训练汇总里用到、但文件中没有明细的类型（如旧版导出的训练距离），也要申请写入
        if opts.selectedTypes.contains(Mappings.workoutTypeIdentifier) {
            authIDs.formUnion(scan.workoutStatTypes.filter { scan.typeCounts[$0] == nil })
        }
        let ids = authIDs

        phase = .importing
        progress = ImportProgress()
        progress.unitsTotal = scan.totalUnits
        progress.status = "正在申请写入权限…"
        errorText = nil
        summary = nil
        cancelFlag.value = false
        UIApplication.shared.isIdleTimerDisabled = true

        let store = self.store
        let t = Thread { [weak self] in
            guard let self = self else { return }
            let df = DateFormatter()
            df.dateFormat = "yyyyMMdd-HHmmss"
            let log = ImportLog(name: "导入日志-\(df.string(from: Date())).txt")
            log.write("文件：\(xml.lastPathComponent)，大小 \(self.xmlSize) 字节")
            log.write("来源（优先级从高到低）：\(opts.sourcePriority.filter { opts.selectedSources.contains($0) }.joined(separator: " > "))")
            DispatchQueue.main.async { self.logURL = log.url }

            let auth = HealthAuth.requestWrite(store: store, identifiers: ids, log: log)
            if let e = auth.error, auth.granted.isEmpty {
                log.write("权限申请失败：\(e)")
                log.close()
                self.finish(error: e, summary: nil)
                return
            }
            if let e = auth.error { log.write("权限申请提示：\(e)") }

            // 只保留用户在授权界面里真正打开了写入权限的类型
            var writable = Set<String>()
            var denied: [String] = []
            for id in auth.granted {
                guard let type = HealthAuth.sampleType(for: id) else { continue }
                if store.authorizationStatus(for: type) == .sharingAuthorized { writable.insert(id) } else { denied.append(id) }
            }
            if !denied.isEmpty {
                log.write("以下类型在授权界面中没有允许写入，将跳过：\(denied.map { Mappings.displayName($0) }.sorted().joined(separator: "、"))")
            }
            if writable.isEmpty {
                log.close()
                self.finish(error: "没有任何类型获得写入权限。请到 设置 > 健康 > 数据访问与设备 > Import2Healthapp，打开写入权限后重试。", summary: nil)
                return
            }

            var engineError: String?
            var stats: ImportStats?
            var coordErr: NSError?
            NSFileCoordinator().coordinate(readingItemAt: xml, options: [], error: &coordErr) { readURL in
                let engine = ImportEngine(
                    store: store, scan: scan, options: opts, exportFolder: exportFolder,
                    writableTypes: writable, log: log,
                    onProgress: { [weak self] p in self?.throttledMain { self?.progress = p } },
                    onCommit: { [weak self] unit in self?.saveResume(unit: unit, fingerprint: fingerprint, fileKey: resumeFileKey) },
                    isCancelled: { [weak self] in self?.cancelFlag.value ?? true })
                engineError = engine.run(xmlURL: readURL)
                stats = engine.stats
            }
            if let e = coordErr { engineError = "无法读取文件：\(e.localizedDescription)" }

            let text = stats.map { self.makeSummary($0, denied: denied, disallowed: auth.disallowed) }
            if let t = text { log.write("\n" + t) }
            log.close()
            if engineError == nil {
                DispatchQueue.main.async {
                    self.clearResume()
                    self.importSucceeded = true
                    if xml != originalXML { self.removeCleanedCopy() }
                }
            }
            self.finish(error: engineError, summary: text)
        }
        t.stackSize = 16 << 20
        t.qualityOfService = .userInitiated
        t.start()
    }

    private func finish(error: String?, summary: String?) {
        DispatchQueue.main.async {
            UIApplication.shared.isIdleTimerDisabled = false
            self.errorText = error
            self.summary = summary
            self.phase = .finished
            self.refreshResumeInfo()
        }
    }

    private func makeSummary(_ s: ImportStats, denied: [String], disallowed: Set<String>) -> String {
        var lines: [String] = []
        lines.append("成功写入：\(s.totalSaved) 条")
        lines.append("体能训练：成功 \(s.workoutsSaved)，失败 \(s.workoutsFailed)；路线：成功 \(s.routesSaved)，失败 \(s.routesFailed)")
        if s.workoutsSynthStats > 0 { lines.append("为缺少明细的训练补充了 \(s.workoutsSynthStats) 条汇总样本") }
        lines.append("按筛选条件跳过：\(s.filteredOut) 条")
        if s.dedupSkipped + s.dedupScaled > 0 {
            lines.append("多来源去重：整条跳过 \(s.dedupSkipped)，按比例扣减 \(s.dedupScaled)")
        }
        if s.inCorrelation > 0 { lines.append("随血压/食物组合记录导入：\(s.inCorrelation) 条") }
        if s.resumedSkipped > 0 { lines.append("续传跳过（之前已导入）：\(s.resumedSkipped) 条") }
        let nw = s.notWritable.values.reduce(0, +)
        if nw > 0 {
            let detail = s.notWritable.sorted { $0.value > $1.value }.prefix(8)
                .map { "\(Mappings.displayName($0.key)) \($0.value)" }.joined(separator: "、")
            lines.append("不可写入/未授权而跳过：\(nw) 条（\(detail)）")
        }
        if s.totalFailed > 0 {
            let detail = s.failed.sorted { $0.value > $1.value }.prefix(8)
                .map { "\(Mappings.displayName($0.key)) \($0.value)" }.joined(separator: "、")
            lines.append("失败：\(s.totalFailed) 条（\(detail)），详见日志")
        }
        if !disallowed.isEmpty {
            lines.append("Apple 不允许第三方写入的类型：\(disallowed.map { Mappings.displayName($0) }.sorted().joined(separator: "、"))")
        }
        lines.append("\n每种类型写入条数：")
        for (k, v) in s.saved.sorted(by: { $0.value > $1.value }) {
            lines.append("  \(Mappings.displayName(k))：\(v)")
        }
        return lines.joined(separator: "\n")
    }

    /// 后台线程的进度回调最多每 0.3 秒刷新一次界面。
    private func throttledMain(_ block: @escaping () -> Void) {
        uiLock.lock()
        let now = Date()
        let ok = now.timeIntervalSince(lastUIUpdate) > 0.3
        if ok { lastUIUpdate = now }
        uiLock.unlock()
        if ok { DispatchQueue.main.async(execute: block) }
    }
}
