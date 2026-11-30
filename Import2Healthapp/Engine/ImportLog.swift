import Foundation

/// 写入 App 的“文稿”目录（在“文件”App -> 我的 iPhone -> Import2Healthapp 里能看到）。
final class ImportLog {
    let url: URL
    private var handle: FileHandle?
    private var buffer = ""
    private let lock = NSLock()
    private var perKeyCount: [String: Int] = [:]

    init(name: String) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        url = docs.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)
    }

    func write(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        let ts = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullTime, .withColonSeparatorInTime])
        buffer += "[\(ts)] \(line)\n"
        if buffer.utf8.count > 32_000 { flushLocked() }
    }

    /// 同一类问题最多记录 limit 条，避免日志爆炸。
    func limited(_ key: String, limit: Int = 20, _ line: @autoclosure () -> String) {
        lock.lock()
        let n = perKeyCount[key, default: 0] + 1
        perKeyCount[key] = n
        lock.unlock()
        if n <= limit {
            write(line())
        } else if n == limit + 1 {
            write("（\(key) 类问题后续不再逐条记录）")
        }
    }

    func flush() {
        lock.lock()
        defer { lock.unlock() }
        flushLocked()
    }

    private func flushLocked() {
        guard !buffer.isEmpty, let h = handle else { return }
        h.seekToEndOfFile()
        h.write(Data(buffer.utf8))
        buffer = ""
    }

    func close() {
        flush()
        try? handle?.close()
        handle = nil
    }
}
