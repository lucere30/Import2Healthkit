import Foundation
import HealthKit

/// 第一遍扫描的结果：统计、体能训练时间段、以及用于“多来源去重”的时间区间索引。
final class ScanResult {
    var typeCounts: [String: Int] = [:]
    var sourceCounts: [String: Int] = [:]
    var otherCounts: [String: Int] = [:]
    var routeCount = 0
    var minDate: Date?
    var maxDate: Date?
    /// 顶层“单元”（Record / Correlation / Workout）总数，用于进度和断点续传。
    var totalUnits = 0
    var workouts: [WorkoutInfo] = []
    /// 出现在 Correlation（血压、食物）里的子记录键；顶层若有同样的记录则跳过，避免重复。
    var correlationChildKeys: [String: String] = [:]   // 子记录键 -> 所属组合类型
    /// 每种 Correlation 包含哪些子类型（申请权限时需要）。
    var correlationChildTypes: [String: Set<String>] = [:]
    /// 累计型数据（步数、距离、能量…）每个来源的时间区间：type -> source -> [s0,e0,s1,e1...]
    var cumulativeIntervals: [String: [String: [Int32]]] = [:]
    var exportXMLSize: Int64 = 0
    /// 体能训练汇总里出现的累计类型（文件里可能没有对应明细，导入训练时需要用它们补汇总）
    var workoutStatTypes: Set<String> = []

    struct WorkoutInfo {
        let unitIndex: Int
        let source: String
        let start: Int32
        let end: Int32
        let startDate: Date
    }

    static func recordKey(_ a: [String: String]) -> String {
        [a["type"] ?? "", a["startDate"] ?? "", a["endDate"] ?? "", a["value"] ?? "", a["sourceName"] ?? ""].joined(separator: "|")
    }
}

/// 缓存“某类型是否累计型”。
final class TypeInfoCache {
    private var cumulative: [String: Bool] = [:]
    func isCumulative(_ type: String) -> Bool {
        if let v = cumulative[type] { return v }
        var v = false
        if type.hasPrefix("HKQuantityTypeIdentifier"),
           let qt = HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: type)) {
            v = qt.aggregationStyle == .cumulative
        }
        cumulative[type] = v
        return v
    }
}

/// 第一遍：流式扫描 export.xml（不会整文件读进内存）。
final class ExportScanner: NSObject, XMLParserDelegate {
    let result = ScanResult()
    private var stack: [String] = []
    private var elementCounter = 0
    private var currentCorrelationType: String?
    private let typeInfo = TypeInfoCache()
    private var stream: InputStream?
    private let totalBytes: Int64
    private let onProgress: (Double, Int) -> Void
    private let isCancelled: () -> Bool
    private(set) var cancelled = false
    /// 是否因 XML 格式错误而失败（可以尝试修复后重扫）
    private(set) var xmlError = false

    init(totalBytes: Int64, onProgress: @escaping (Double, Int) -> Void, isCancelled: @escaping () -> Bool) {
        self.totalBytes = max(totalBytes, 1)
        self.onProgress = onProgress
        self.isCancelled = isCancelled
    }

    /// 返回 nil 表示成功，否则为错误描述。
    func run(url: URL) -> String? {
        guard let s = InputStream(url: url) else { return "无法打开文件" }
        stream = s
        let parser = XMLParser(stream: s)
        parser.delegate = self
        parser.shouldResolveExternalEntities = false
        let ok = parser.parse()
        result.exportXMLSize = totalBytes
        if cancelled { return "已取消" }
        if !ok {
            xmlError = true
            let err = parser.parserError.map { "\($0.localizedDescription)" } ?? "未知"
            return "XML 解析失败（第 \(parser.lineNumber) 行）：\(err)"
        }
        return nil
    }

    private func reportProgress(_ parser: XMLParser) {
        var fraction = 0.0
        if let off = stream?.property(forKey: .fileCurrentOffsetKey) as? NSNumber {
            fraction = min(1, Double(off.int64Value) / Double(totalBytes))
        }
        onProgress(fraction, result.totalUnits)
        if isCancelled() {
            cancelled = true
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        let parent = stack.last
        stack.append(name)
        elementCounter += 1
        if elementCounter % 20_000 == 0 { reportProgress(parser) }

        switch name {
        case "Record":
            if parent == "HealthData" {
                result.totalUnits += 1
                countUnit(a, type: a["type"])
                if let type = a["type"], let source = a["sourceName"], typeInfo.isCumulative(type),
                   let s = a["startDate"].flatMap(FastDate.parse), let e = a["endDate"].flatMap(FastDate.parse) {
                    result.cumulativeIntervals[type, default: [:]][source, default: []].append(contentsOf: [secFloor(s), secCeil(e)])
                }
            } else if parent == "Correlation" {
                result.correlationChildKeys[ScanResult.recordKey(a)] = currentCorrelationType ?? ""
                if let ct = currentCorrelationType, let t = a["type"] {
                    result.correlationChildTypes[ct, default: []].insert(t)
                }
            }
        case "Correlation":
            if parent == "HealthData" {
                result.totalUnits += 1
                currentCorrelationType = a["type"]
                countUnit(a, type: a["type"])
            }
        case "Workout":
            if parent == "HealthData" {
                result.totalUnits += 1
                countUnit(a, type: Mappings.workoutTypeIdentifier)
                // 无论日期能否解析都要登记，保证两遍扫描里“第 N 个训练”一一对应
                let activity = Mappings.workoutActivityType(a["workoutActivityType"])
                if a["totalEnergyBurned"] != nil { result.workoutStatTypes.insert("HKQuantityTypeIdentifierActiveEnergyBurned") }
                if a["totalDistance"] != nil { result.workoutStatTypes.insert(Mappings.distanceTypeIdentifier(for: activity)) }
                let s = a["startDate"].flatMap(FastDate.parse) ?? .distantPast
                let e = a["endDate"].flatMap(FastDate.parse) ?? .distantPast
                result.workouts.append(.init(unitIndex: result.totalUnits, source: a["sourceName"] ?? "",
                                             start: secFloor(s), end: secCeil(e), startDate: s))
            }
        case "WorkoutRoute":
            if parent == "Workout" { result.routeCount += 1 }
        case "WorkoutStatistics":
            if parent == "Workout", a["sum"] != nil, let t = a["type"],
               Mappings.workoutAssociatedTypes.contains(t), typeInfo.isCumulative(t) {
                result.workoutStatTypes.insert(t)
            }
        case "ActivitySummary", "Me", "ClinicalRecord", "Audiogram", "VisionPrescription":
            result.otherCounts[name, default: 0] += 1
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        stack.removeLast()
        if name == "Correlation" && stack.last == "HealthData" { currentCorrelationType = nil }
    }

    private func countUnit(_ a: [String: String], type: String?) {
        if let t = type { result.typeCounts[t, default: 0] += 1 }
        if let s = a["sourceName"] { result.sourceCounts[s, default: 0] += 1 }
        if let ds = a["startDate"], let d = FastDate.parse(ds) {
            if result.minDate == nil || d < result.minDate! { result.minDate = d }
            if result.maxDate == nil || d > result.maxDate! { result.maxDate = d }
        }
    }
}
