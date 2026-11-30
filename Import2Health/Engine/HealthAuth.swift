import Foundation
import HealthKit

/// 负责：检查 HealthKit 权限是否随签名带上；申请写入权限并自动剔除 Apple 不允许第三方写入的类型。
enum HealthAuth {

    enum EntitlementStatus {
        case ok
        case unavailable(String)
    }

    /// 不弹窗地检查 HealthKit 能否使用（签名里缺 HealthKit 权限时这里会报错）。
    static func checkEntitlement(store: HKHealthStore) -> EntitlementStatus {
        guard HKHealthStore.isHealthDataAvailable() else {
            return .unavailable("此设备不支持 HealthKit。")
        }
        guard let steps = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            return .unavailable("无法创建 HealthKit 数据类型。")
        }
        var thrown: String?
        let (_, err) = waitValue { (done: @escaping (HKAuthorizationRequestStatus?, Error?) -> Void) in
            thrown = I2HObjC.catchException {
                store.getRequestStatusForAuthorization(toShare: [steps], read: []) { status, error in
                    done(status, error)
                }
            }
            if thrown != nil { done(nil, nil) }
        }
        if let t = thrown { return .unavailable("HealthKit 调用异常：\(t)") }
        if let e = err { return .unavailable("HealthKit 不可用：\(e.localizedDescription)\n\n多半是安装时签名没有带上 HealthKit 权限，见说明文档“HealthKit 权限”一节。") }
        return .ok
    }

    static func sampleType(for identifier: String) -> HKSampleType? {
        if identifier == Mappings.workoutTypeIdentifier { return HKObjectType.workoutType() }
        if identifier.hasPrefix("HKQuantityTypeIdentifier") {
            return HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: identifier))
        }
        if identifier.hasPrefix("HKCategoryTypeIdentifier") {
            return HKObjectType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: identifier))
        }
        return nil
    }

    private static func disallowedIdentifiers(in message: String) -> Set<String> {
        guard let re = try? NSRegularExpression(pattern: "HK[A-Za-z]*TypeIdentifier[A-Za-z0-9]+") else { return [] }
        let ns = message as NSString
        var out: Set<String> = []
        for m in re.matches(in: message, range: NSRange(location: 0, length: ns.length)) {
            out.insert(ns.substring(with: m.range))
        }
        return out
    }

    /// 先用不弹窗的接口探测哪些类型不允许写入，剔除后再正式弹出授权界面。
    /// 返回 (最终申请的类型, 被系统拒绝写入的类型标识, 错误)。
    static func requestWrite(store: HKHealthStore, identifiers: Set<String>, log: ImportLog)
        -> (granted: Set<String>, disallowed: Set<String>, error: String?) {

        var types: [String: HKSampleType] = [:]
        var disallowed: Set<String> = []
        for id in identifiers {
            if let t = sampleType(for: id) { types[id] = t } else { disallowed.insert(id) }
        }
        for id in Mappings.knownReadOnly where types[id] != nil {
            types[id] = nil
            disallowed.insert(id)
        }

        // 探测阶段：最多 40 轮，每轮从错误信息里找出被拒绝的类型并移除。
        for _ in 0..<40 {
            let share = Set(types.values)
            if share.isEmpty { break }
            var message: String?
            let (_, err) = waitValue { (done: @escaping (HKAuthorizationRequestStatus?, Error?) -> Void) in
                let ex = I2HObjC.catchException {
                    store.getRequestStatusForAuthorization(toShare: share, read: []) { s, e in done(s, e) }
                }
                if let ex = ex { message = ex; done(nil, nil) }
            }
            if let e = err { message = (message ?? "") + " " + (e as NSError).description }
            guard let msg = message else { break } // 没有错误，说明全部可写
            let bad = disallowedIdentifiers(in: msg).filter { types[$0] != nil }
            if bad.isEmpty {
                log.write("权限探测返回无法识别的错误：\(msg)")
                break
            }
            for b in bad { types[b] = nil; disallowed.insert(b) }
            log.write("以下类型 Apple 不允许第三方写入，已跳过：\(bad.sorted().joined(separator: ", "))")
        }

        // 正式申请（弹出系统授权界面）。如果仍有类型被拒，同样剔除后重试。
        var finalError: String?
        for _ in 0..<20 {
            var share = Set(types.values)
            if share.isEmpty { return ([], disallowed, "没有可以写入的数据类型。") }
            if types[Mappings.workoutTypeIdentifier] != nil { share.insert(HKSeriesType.workoutRoute()) }

            var message: String?
            let ex = I2HObjC.catchException {
                let err = waitBool { done in
                    store.requestAuthorization(toShare: share, read: []) { ok, e in done(ok, e) }
                }
                if let err = err { message = (err as NSError).description }
            }
            if let ex = ex { message = ex }
            guard let msg = message else { finalError = nil; break }
            let bad = disallowedIdentifiers(in: msg).filter { types[$0] != nil }
            if bad.isEmpty { finalError = "申请权限时出错：\(msg)"; break }
            for b in bad { types[b] = nil; disallowed.insert(b) }
            log.write("申请权限时被拒绝的类型，已跳过：\(bad.sorted().joined(separator: ", "))")
        }
        return (Set(types.keys), disallowed, finalError)
    }
}
