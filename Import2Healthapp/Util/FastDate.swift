import Foundation

/// export.xml 里的时间格式固定为 "2023-01-01 09:50:00 +0800"。
/// 几百万条记录用 DateFormatter 解析太慢，这里手写一个定长解析器，失败时再退回 DateFormatter。
enum FastDate {
    private static let fallback: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
        return f
    }()
    private static let fallbackLock = NSLock()

    static func parse(_ string: String) -> Date? {
        if let d = fastParse(string) { return d }
        fallbackLock.lock()
        defer { fallbackLock.unlock() }
        return fallback.date(from: string)
    }

    private static func fastParse(_ string: String) -> Date? {
        var s = string
        return s.withUTF8 { buf -> Date? in
            guard buf.count == 25 else { return nil }
            func num(_ start: Int, _ len: Int) -> Int? {
                var v = 0
                for k in start..<(start + len) {
                    let c = buf[k]
                    guard c >= 48 && c <= 57 else { return nil }
                    v = v * 10 + Int(c - 48)
                }
                return v
            }
            guard buf[4] == 45, buf[7] == 45, buf[10] == 32, buf[13] == 58, buf[16] == 58, buf[19] == 32,
                  let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
                  let h = num(11, 2), let mi = num(14, 2), let se = num(17, 2),
                  let oh = num(21, 2), let om = num(23, 2),
                  mo >= 1, mo <= 12, d >= 1, d <= 31
            else { return nil }
            let sign = buf[20]
            guard sign == 43 || sign == 45 else { return nil } // '+' or '-'
            let days = daysFromCivil(y, mo, d)
            var secs = days * 86_400 + h * 3_600 + mi * 60 + se
            let offset = (oh * 3_600 + om * 60) * (sign == 45 ? -1 : 1)
            secs -= offset
            return Date(timeIntervalSince1970: TimeInterval(secs))
        }
    }

    /// Howard Hinnant 的 days_from_civil 算法：公历日期 -> 距 1970-01-01 的天数。
    static func daysFromCivil(_ year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}

/// 以 2001-01-01 为起点的整秒时间戳（Int32 可覆盖 1933~2069 年），用于省内存地保存时间区间。
@inline(__always) func secFloor(_ d: Date) -> Int32 {
    Int32(clamping: Int(d.timeIntervalSinceReferenceDate.rounded(.down)))
}
@inline(__always) func secCeil(_ d: Date) -> Int32 {
    Int32(clamping: Int(d.timeIntervalSinceReferenceDate.rounded(.up)))
}
