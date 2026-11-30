import Foundation

/// 修复 Apple 导出文件中已知的格式问题，生成一个能被标准 XML 解析器读取的副本。
/// 已知问题（来自 Apple 社区和开源解析工具的反馈）：
///  1. 文件开头的 DTD（<!DOCTYPE HealthData [ ... ]>）在部分 iOS 版本中语法错误；
///  2. 文本中夹带 XML 不允许的控制字符（例如 \x0b）；
///  3. iOS 16 某些元素把 endDate 也写成了 startDate，导致同一元素出现两个 startDate 属性。
/// 只有在原文件解析失败时才会调用（需要与原文件差不多大的空余空间）。
enum ExportSanitizer {

    struct Result {
        var removedDTDLines = 0
        var removedControlChars = 0
        var fixedDuplicateAttributes = 0
        var error: String?
    }

    private static let startAttr = Array(" startDate=\"".utf8)
    private static let endAttr = Array(" endDate=\"".utf8)
    private static let dupAttr = Array(" i2hDuplicateDate=\"".utf8)
    private static let doctype = Array("<!DOCTYPE".utf8)
    private static let rootTag = Array("<HealthData".utf8)
    private static let dtdEnd = Array("]>".utf8)

    static func sanitize(input: URL, output: URL, totalBytes: Int64,
                         onProgress: (Double) -> Void, isCancelled: () -> Bool) -> Result {
        var r = Result()
        let fm = FileManager.default
        try? fm.removeItem(at: output)
        guard fm.createFile(atPath: output.path, contents: nil),
              let out = try? FileHandle(forWritingTo: output) else {
            r.error = "无法创建修复副本"
            return r
        }
        guard let inp = try? FileHandle(forReadingFrom: input) else {
            try? out.close()
            r.error = "无法读取原文件"
            return r
        }
        defer {
            try? inp.close()
            try? out.close()
        }

        var carry: [UInt8] = []
        var outBuf: [UInt8] = []
        outBuf.reserveCapacity(9 << 20)
        var state = LineState()
        var readBytes: Int64 = 0

        func flushOut(force: Bool) throws {
            if outBuf.count >= (8 << 20) || (force && !outBuf.isEmpty) {
                try out.write(contentsOf: outBuf)
                outBuf.removeAll(keepingCapacity: true)
            }
        }

        do {
            while true {
                if isCancelled() { r.error = "已取消"; return r }
                guard let chunk = try inp.read(upToCount: 8 << 20), !chunk.isEmpty else { break }
                readBytes += Int64(chunk.count)
                carry.append(contentsOf: chunk)
                var lineStart = 0
                carry.withUnsafeBufferPointer { buf in
                    var i = 0
                    while i < buf.count {
                        if buf[i] == 10 { // '\n'
                            processLine(buf, lineStart, i + 1, &outBuf, &state, &r)
                            lineStart = i + 1
                        }
                        i += 1
                    }
                }
                carry.removeFirst(lineStart)
                try flushOut(force: false)
                onProgress(min(1, Double(readBytes) / Double(max(totalBytes, 1))))
            }
            if !carry.isEmpty {
                carry.withUnsafeBufferPointer { buf in
                    processLine(buf, 0, buf.count, &outBuf, &state, &r)
                }
            }
            try flushOut(force: true)
        } catch {
            r.error = "写入修复副本失败（可能空间不足）：\(error.localizedDescription)"
        }
        return r
    }

    struct LineState {
        var sawRoot = false
        var inDTD = false
    }

    private static func find(_ buf: UnsafeBufferPointer<UInt8>, _ pattern: [UInt8], from: Int, to: Int) -> Int? {
        let n = pattern.count
        guard to - from >= n else { return nil }
        let first = pattern[0]
        var i = from
        while i <= to - n {
            if buf[i] == first {
                var k = 1
                while k < n && buf[i + k] == pattern[k] { k += 1 }
                if k == n { return i }
            }
            i += 1
        }
        return nil
    }

    private static func processLine(_ buf: UnsafeBufferPointer<UInt8>, _ s: Int, _ e: Int,
                                    _ out: inout [UInt8], _ st: inout LineState, _ r: inout Result) {
        // 1) 去掉根元素之前的 DTD
        if !st.sawRoot {
            if st.inDTD {
                r.removedDTDLines += 1
                if find(buf, dtdEnd, from: s, to: e) != nil { st.inDTD = false }
                return
            }
            if find(buf, doctype, from: s, to: e) != nil {
                r.removedDTDLines += 1
                if find(buf, dtdEnd, from: s, to: e) == nil, find(buf, Array("[".utf8), from: s, to: e) != nil {
                    st.inDTD = true
                }
                return
            }
            if find(buf, rootTag, from: s, to: e) != nil { st.sawRoot = true }
        }

        // 2) 同一个标签里出现两个 startDate 属性：把第二个改名（只在同一 <...> 内判断，不跨元素）
        var dups: [Int: [UInt8]] = [:] // 位置 -> 替换内容
        if find(buf, startAttr, from: s, to: e) != nil {
            var tagStart = s
            var seenInTag = false
            var i = s
            while i < e {
                let c = buf[i]
                if c == 60 { // '<'
                    tagStart = i
                    seenInTag = false
                } else if c == 32, i + startAttr.count <= e, buf[i + 1] == startAttr[1],
                          find(buf, startAttr, from: i, to: i + startAttr.count) == i {
                    if seenInTag {
                        var tagEnd = i
                        while tagEnd < e && buf[tagEnd] != 62 { tagEnd += 1 } // '>'
                        let hasEnd = find(buf, endAttr, from: tagStart, to: min(e, tagEnd + 1)) != nil
                        dups[i] = hasEnd ? dupAttr : endAttr
                        r.fixedDuplicateAttributes += 1
                    }
                    seenInTag = true
                }
                i += 1
            }
        }

        // 3) 逐字节复制，去掉 XML 1.0 不允许的控制字符
        var i = s
        while i < e {
            if !dups.isEmpty, let replacement = dups[i] {
                out.append(contentsOf: replacement)
                i += startAttr.count
                continue
            }
            let c = buf[i]
            if c < 0x20 && c != 0x09 && c != 0x0A && c != 0x0D {
                r.removedControlChars += 1
            } else {
                out.append(c)
            }
            i += 1
        }
    }
}
