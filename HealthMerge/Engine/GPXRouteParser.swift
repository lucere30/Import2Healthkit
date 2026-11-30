import Foundation
import CoreLocation

/// 解析导出包 workout-routes/ 里的 GPX 文件。
/// 格式：<trkpt lon=".." lat=".."><ele>..</ele><time>2023-01-01T02:00:00Z</time>
///       <extensions><speed>..</speed><course>..</course><hAcc>..</hAcc><vAcc>..</vAcc></extensions></trkpt>
final class GPXRouteParser: NSObject, XMLParserDelegate {
    private(set) var locations: [CLLocation] = []
    private var lat: Double?
    private var lon: Double?
    private var fields: [String: String] = [:]
    private var text = ""
    private var inPoint = false

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(url: URL) -> [CLLocation] {
        var out: [CLLocation] = []
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
            guard let parser = XMLParser(contentsOf: readURL) else { return }
            let d = GPXRouteParser()
            parser.delegate = d
            _ = parser.parse()
            out = d.locations
        }
        return out.sorted { $0.timestamp < $1.timestamp }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes a: [String: String] = [:]) {
        if name == "trkpt" {
            inPoint = true
            lat = a["lat"].flatMap(Double.init)
            lon = a["lon"].flatMap(Double.init)
            fields = [:]
        }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inPoint { text += string }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        guard inPoint else { return }
        if name == "trkpt" {
            inPoint = false
            guard let lat = lat, let lon = lon,
                  let timeStr = fields["time"],
                  let time = Self.iso.date(from: timeStr) ?? Self.isoFrac.date(from: timeStr) else { return }
            let loc = CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon),
                altitude: fields["ele"].flatMap(Double.init) ?? 0,
                horizontalAccuracy: fields["hAcc"].flatMap(Double.init) ?? 5,
                verticalAccuracy: fields["vAcc"].flatMap(Double.init) ?? (fields["ele"] == nil ? -1 : 5),
                course: fields["course"].flatMap(Double.init) ?? -1,
                speed: fields["speed"].flatMap(Double.init) ?? -1,
                timestamp: time)
            locations.append(loc)
        } else {
            fields[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = ""
    }
}
