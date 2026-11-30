import Foundation
import HealthKit
import CryptoKit

// MARK: - 捕获 Objective-C 异常

/// 执行可能抛出 NSException 的 HealthKit 调用。返回 (结果, 异常描述)。
func objcTry<T>(_ body: () -> T?) -> (T?, String?) {
    var result: T?
    let exception = I2HObjC.catchException {
        result = body()
    }
    return (exception == nil ? result : nil, exception)
}

// MARK: - 同步等待 HealthKit 回调（导入在后台线程顺序执行，用信号量串行化，天然形成背压）

func waitBool(_ body: (@escaping (Bool, Error?) -> Void) -> Void) -> Error? {
    let sem = DispatchSemaphore(value: 0)
    var outError: Error?
    var outOK = false
    body { ok, err in
        outOK = ok
        outError = err
        sem.signal()
    }
    sem.wait()
    if outOK { return nil }
    return outError ?? NSError(domain: "Import2Healthapp", code: -1, userInfo: [NSLocalizedDescriptionKey: "未知错误"])
}

func waitValue<T>(_ body: (@escaping (T?, Error?) -> Void) -> Void) -> (T?, Error?) {
    let sem = DispatchSemaphore(value: 0)
    var outValue: T?
    var outError: Error?
    body { v, err in
        outValue = v
        outError = err
        sem.signal()
    }
    sem.wait()
    return (outValue, outError)
}

extension Error {
    var hkCode: HKError.Code? {
        let ns = self as NSError
        guard ns.domain == HKErrorDomain else { return nil }
        return HKError.Code(rawValue: ns.code)
    }
    var isDatabaseInaccessible: Bool { hkCode == .errorDatabaseInaccessible }
    var isAuthorizationProblem: Bool {
        hkCode == .errorAuthorizationDenied || hkCode == .errorAuthorizationNotDetermined
    }
    var shortText: String {
        let ns = self as NSError
        return "[\(ns.domain) \(ns.code)] \(ns.localizedDescription)"
    }
}

// MARK: - 单位缓存（HKUnit(from:) 遇到不认识的字符串会抛异常，必须包起来）

final class UnitCache {
    private var cache: [String: HKUnit] = [:]
    private var bad: Set<String> = []

    func unit(_ string: String) -> HKUnit? {
        if let u = cache[string] { return u }
        if bad.contains(string) { return nil }
        let (u, ex) = objcTry { HKUnit(from: string) }
        if let u = u, ex == nil {
            cache[string] = u
            return u
        }
        bad.insert(string)
        return nil
    }
}

// MARK: - 设备信息解析
// 原文形如：<<HKDevice: 0x283e2c1e0>, name:Apple Watch, manufacturer:Apple Inc., model:Watch, hardware:Watch6,1, software:9.0>

final class DeviceCache {
    private var cache: [String: HKDevice] = [:]
    private static let keys: Set<String> = [
        "name", "manufacturer", "model", "hardware", "firmware", "software",
        "localIdentifier", "UDIDeviceIdentifier", "creation date",
    ]

    func device(for raw: String?) -> HKDevice? {
        guard let raw = raw, !raw.isEmpty else { return nil }
        if let d = cache[raw] { return d }
        var body = raw
        if let r = body.range(of: ">, ") { body = String(body[r.upperBound...]) }
        if body.hasSuffix(">") { body.removeLast() }
        var fields: [String: String] = [:]
        var lastKey: String?
        for part in body.components(separatedBy: ", ") {
            if let colon = part.firstIndex(of: ":") {
                let key = String(part[..<colon])
                if Self.keys.contains(key) {
                    fields[key] = String(part[part.index(after: colon)...])
                    lastKey = key
                    continue
                }
            }
            if let k = lastKey { fields[k, default: ""] += ", " + part }
        }
        let d = HKDevice(name: fields["name"], manufacturer: fields["manufacturer"], model: fields["model"],
                         hardwareVersion: fields["hardware"], firmwareVersion: fields["firmware"],
                         softwareVersion: fields["software"], localIdentifier: fields["localIdentifier"],
                         udiDeviceIdentifier: fields["UDIDeviceIdentifier"])
        cache[raw] = d
        return d
    }
}

// MARK: - 元数据转换

/// 导出文件里的元数据全是字符串。HealthKit 对系统键（HK 开头）有类型要求，
/// 所以只把下面这些已知的系统键按类型还原；其余键加上 "orig." 前缀作为字符串保留，
/// 既不丢信息，也不会因为类型不符导致保存失败。
final class MetadataConverter {
    static let typedKeys: Set<String> = [
        HKMetadataKeyTimeZone, HKMetadataKeyWasUserEntered, HKMetadataKeyHeartRateMotionContext,
        HKMetadataKeyIndoorWorkout, HKMetadataKeyWeatherTemperature, HKMetadataKeyAverageMETs,
        HKMetadataKeyElevationAscended, HKMetadataKeyElevationDescended, HKMetadataKeySwimmingLocationType,
        HKMetadataKeySwimmingStrokeStyle, HKMetadataKeyLapLength, HKMetadataKeyHeartRateSensorLocation,
        HKMetadataKeyBodyTemperatureSensorLocation, HKMetadataKeyDeviceName, HKMetadataKeyDeviceManufacturerName,
        HKMetadataKeyWorkoutBrandName, HKMetadataKeyAverageSpeed, HKMetadataKeyMaximumSpeed,
        HKMetadataKeyGroupFitness, HKMetadataKeyCoachedWorkout, HKMetadataKeyFoodType,
        HKMetadataKeyBloodGlucoseMealTime, HKMetadataKeyWasTakenInLab, HKMetadataKeyMenstrualCycleStart,
        HKMetadataKeySexualActivityProtectionUsed, HKMetadataKeyVO2MaxTestType, HKMetadataKeyAudioExposureLevel,
        HKMetadataKeyAlpineSlopeGrade, HKMetadataKeyInsulinDeliveryReason, HKMetadataKeyReferenceRangeLowerLimit,
        HKMetadataKeyReferenceRangeUpperLimit, HKMetadataKeyHeartRateEventThreshold,
    ]
    /// 本工具自己写入的键：原始来源名称和版本（导入后“来源”会统一变成本 App，用这个能追溯）。
    static let sourceKey = "I2HOriginalSource"
    static let sourceVersionKey = "I2HOriginalSourceVersion"
    static let ownKeys: Set<String> = [HKMetadataKeySyncIdentifier, HKMetadataKeySyncVersion, sourceKey, sourceVersionKey]

    private let units: UnitCache
    init(units: UnitCache) { self.units = units }

    func convert(_ entries: [(String, String)]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in entries {
            if key.hasPrefix("_") { continue }
            if key == HKMetadataKeySyncIdentifier || key == HKMetadataKeySyncVersion { continue }
            if Self.typedKeys.contains(key) {
                out[key] = typedValue(value)
            } else {
                out["orig." + key] = value
            }
        }
        return out
    }

    func typedValue(_ value: String) -> Any {
        if let i = Int(value) { return NSNumber(value: i) }
        if let d = Double(value) { return NSNumber(value: d) }
        if let space = value.firstIndex(of: " ") {
            let numPart = String(value[..<space])
            let unitPart = String(value[value.index(after: space)...])
            if let d = Double(numPart), let u = units.unit(unitPart) {
                return HKQuantity(unit: u, doubleValue: d)
            }
        }
        if value.count == 25, let date = FastDate.parse(value) { return date }
        return value as NSString
    }

    static func minimal(_ metadata: [String: Any]?) -> [String: Any]? {
        guard let metadata = metadata else { return nil }
        let m = metadata.filter { ownKeys.contains($0.key) }
        return m.isEmpty ? nil : m
    }
}

// MARK: - 同步标识
// 每条记录根据其原始内容算出一个稳定的 ID，作为 HKMetadataKeySyncIdentifier 写入，便于以后识别本工具导入的数据。

enum SyncID {
    static func make(_ parts: String...) -> String {
        let joined = parts.joined(separator: "|")
        let digest = Insecure.MD5.hash(data: Data(joined.utf8))
        return "i2h1:" + digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - 区间工具（Int32 扁平数组：[s0, e0, s1, e1, ...]，按开始时间排序且已合并）

enum Intervals {
    /// 把一堆（可能无序、可能重叠的）区间排序并合并。
    static func normalize(_ flat: [Int32]) -> [Int32] {
        let n = flat.count / 2
        if n == 0 { return [] }
        var idx = Array(0..<n)
        idx.sort { flat[2 * $0] < flat[2 * $1] }
        var out: [Int32] = []
        out.reserveCapacity(flat.count)
        var cs = flat[2 * idx[0]], ce = flat[2 * idx[0] + 1]
        for k in idx.dropFirst() {
            let s = flat[2 * k], e = flat[2 * k + 1]
            if s <= ce {
                if e > ce { ce = e }
            } else {
                out.append(cs); out.append(ce)
                cs = s; ce = e
            }
        }
        out.append(cs); out.append(ce)
        return out
    }

    static func union(_ a: [Int32], _ b: [Int32]) -> [Int32] {
        if a.isEmpty { return normalize(b) }
        if b.isEmpty { return a }
        return normalize(a + b)
    }

    /// 第一个结束时间 > t 的区间下标。
    private static func firstEndingAfter(_ u: [Int32], _ t: Int32) -> Int {
        var lo = 0, hi = u.count / 2
        while lo < hi {
            let mid = (lo + hi) / 2
            if u[2 * mid + 1] > t { hi = mid } else { lo = mid + 1 }
        }
        return lo
    }

    /// [s, e) 与合并后区间集合 u 的重叠秒数。
    static func overlap(_ u: [Int32], _ s: Int32, _ e: Int32) -> Int {
        if u.isEmpty || e <= s { return 0 }
        var i = firstEndingAfter(u, s)
        var total = 0
        let n = u.count / 2
        while i < n {
            let ps = u[2 * i], pe = u[2 * i + 1]
            if ps >= e { break }
            total += Int(min(e, pe)) - Int(max(s, ps))
            i += 1
        }
        return total
    }

    static func contains(_ u: [Int32], _ t: Int32) -> Bool {
        let i = firstEndingAfter(u, t)
        guard i < u.count / 2 else { return false }
        return u[2 * i] <= t
    }
}
