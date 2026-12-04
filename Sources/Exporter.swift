import Foundation

/// Scrive l'esportazione in CSV (per il foglio) e JSON (per lo script), una riga per giorno.
enum Exporter {
    static func write(_ records: [DayRecord]) throws -> [URL] {
        let cols = Catalog.allColumns
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"

        var csv = (["data"] + cols.map(\.key)).joined(separator: ",") + "\n"
        var json: [[String: Any]] = []
        for r in records {
            let date = df.string(from: r.date)
            var row = [date]
            var obj: [String: Any] = ["data": date]
            for c in cols {
                if c.isText {
                    let t = r.texts[c.key] ?? ""
                    row.append("\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"")
                    if !t.isEmpty { obj[c.key] = t }
                } else if let v = r.values[c.key] {
                    let s = String(format: "%.\(c.decimals)f", v)
                    row.append(s)
                    obj[c.key] = Double(s) ?? v
                } else {
                    row.append("")
                }
            }
            csv += row.joined(separator: ",") + "\n"
            json.append(obj)
        }

        let dir = FileManager.default.temporaryDirectory
        let stamp = df.string(from: Date())
        let csvURL = dir.appendingPathComponent("forma-salute-\(stamp).csv")
        let jsonURL = dir.appendingPathComponent("forma-salute-\(stamp).json")
        try csv.write(to: csvURL, atomically: true, encoding: .utf8)
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: jsonURL)
        return [csvURL, jsonURL]
    }
}
