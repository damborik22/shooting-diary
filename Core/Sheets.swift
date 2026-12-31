import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// One sheet of a workbook: its cells as text, by row and column from 0
struct Sheet {
    var name: String
    var rows: [[Cell]]

    enum Cell: Equatable {
        case empty, text(String), number(Double), date(Date)

        var string: String {
            switch self {
            case .empty: ""
            case .text(let text): text.trimmingCharacters(in: .whitespacesAndNewlines)
            case .number(let value): Num.plain(value)
            case .date: ""
            }
        }
        var double: Double? {
            if case .number(let value) = self { return value }
            return Num.parse(string)
        }
        var int: Int? { double.flatMap { abs($0) < 1e9 ? Int($0.rounded()) : nil } }
        /// A date cell is a number of days since the end of 1899
        var day: Date? {
            switch self {
            case .date(let date): date
            case .number(let days) where days > 1000 && days < 200_000: Workbook.day(days)
            case .text(let text): Workbook.day(text)
            default: nil
            }
        }
    }
}

enum Workbook {
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    /// Noon, so that the day stays the same after a change of the time zone or the clocks
    static func day(_ days: Double) -> Date? {
        calendar.date(from: DateComponents(year: 1899, month: 12, day: 30 + Int(days), hour: 12))
    }

    static func day(_ text: String) -> Date? {
        let parts = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let (y, m, d) = parts[0] > 31 ? (parts[0], parts[1], parts[2]) : (parts[2], parts[1], parts[0])
        guard y > 1900, y < 2200, (1...12).contains(m), (1...31).contains(d) else { return nil }
        return calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))
    }

    static func number(of date: Date) -> Int {
        let c = calendar
        let start = c.date(from: DateComponents(year: 1899, month: 12, day: 30, hour: 12))!
        let noon = c.date(bySettingHour: 12, minute: 0, second: 0, of: date)!
        return c.dateComponents([.day], from: start, to: noon).day ?? 0
    }

    // MARK: Reading

    static func read(_ data: Data) throws -> [Sheet] {
        let files = try Zip.read(data)
        guard let book = files["xl/workbook.xml"], let links = files["xl/_rels/workbook.xml.rels"] else { throw Zip.Broken() }
        var paths: [String: String] = [:]
        try Reader.run(links) { name, facts in
            if name == "Relationship", let id = facts["Id"], let target = facts["Target"] {
                paths[id] = target.hasPrefix("/") ? String(target.dropFirst()) : "xl/" + target
            }
        }
        var list: [(String, String)] = []
        try Reader.run(book) { name, facts in
            if name == "sheet", let title = facts["name"], let id = facts["r:id"], let path = paths[id] { list.append((title, path)) }
        }
        let shared = try files["xl/sharedStrings.xml"].map { try SharedStrings.read($0) } ?? []
        return try list.compactMap { title, path in
            try files[path].map { Sheet(name: title, rows: try SheetReader.read($0, shared)) }
        }
    }

    // MARK: Writing

    static func write(_ sheets: [Sheet]) -> Data {
        let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let package = "http://schemas.openxmlformats.org/package/2006"
        var types = "", names = "", links = "", files: [(name: String, data: Data)] = []
        for (i, sheet) in sheets.enumerated() {
            types += "<Override PartName=\"/xl/worksheets/sheet\(i + 1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
            names += "<sheet name=\"\(escape(sheet.name))\" sheetId=\"\(i + 1)\" r:id=\"rId\(i + 1)\"/>"
            links += "<Relationship Id=\"rId\(i + 1)\" Type=\"\(office)/worksheet\" Target=\"worksheets/sheet\(i + 1).xml\"/>"
            var rows = ""
            for (r, row) in sheet.rows.enumerated() {
                rows += "<row r=\"\(r + 1)\">"
                for (c, cell) in row.enumerated() {
                    let place = column(c) + String(r + 1), bold = r == 0 ? " s=\"2\"" : ""
                    switch cell {
                    case .empty: break
                    case .number(let value): rows += "<c r=\"\(place)\"><v>\(Num.plain(value))</v></c>"
                    case .date(let date): rows += "<c r=\"\(place)\" s=\"1\"><v>\(number(of: date))</v></c>"
                    case .text(let text): rows += "<c r=\"\(place)\"\(bold) t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(text))</t></is></c>"
                    }
                }
                rows += "</row>"
            }
            let view = "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>"
            let body = "\(head)<worksheet xmlns=\"\(main)\">\(view)<sheetFormatPr defaultRowHeight=\"15\" defaultColWidth=\"16\"/><sheetData>\(rows)</sheetData></worksheet>"
            files.append(("xl/worksheets/sheet\(i + 1).xml", Data(body.utf8)))
        }
        let styles = "\(head)<styleSheet xmlns=\"\(main)\"><fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"3\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/><xf numFmtId=\"14\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\"/><xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/></cellXfs></styleSheet>"
        links += "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"\(office)/styles\" Target=\"styles.xml\"/>"
        let sheetTypes = "\(head)<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>\(types)</Types>"
        return Zip.write([
            ("[Content_Types].xml", Data(sheetTypes.utf8)),
            ("_rels/.rels", Data("\(head)<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>".utf8)),
            ("xl/workbook.xml", Data("\(head)<workbook xmlns=\"\(main)\" xmlns:r=\"\(office)\"><sheets>\(names)</sheets></workbook>".utf8)),
            ("xl/_rels/workbook.xml.rels", Data("\(head)<Relationships xmlns=\"\(package)/relationships\">\(links)</Relationships>".utf8)),
            ("xl/styles.xml", Data(styles.utf8)),
        ] + files)
    }

    static func column(_ index: Int) -> String {
        var rest = index, name = ""
        repeat { name = String(UnicodeScalar(UInt8(65 + rest % 26))) + name; rest = rest / 26 - 1 } while rest >= 0
        return name
    }

    private static func escape(_ text: String) -> String {
        // characters that XML does not allow would break the whole file
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 32 || $0 == "\n" || $0 == "\t" }))
            .replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// Calls back for every element
private final class Reader: NSObject, XMLParserDelegate {
    let found: (String, [String: String]) -> Void
    init(_ found: @escaping (String, [String: String]) -> Void) { self.found = found }

    static func run(_ data: Data, _ found: @escaping (String, [String: String]) -> Void) throws {
        let reader = Reader(found), parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw Zip.Broken() }
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        found(name, attributes)
    }
}

private final class SharedStrings: NSObject, XMLParserDelegate {
    var strings: [String] = [], current = "", reading = false, phonetic = false

    static func read(_ data: Data) throws -> [String] {
        let reader = SharedStrings(), parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw Zip.Broken() }
        return reader.strings
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        if name == "si" { current = "" } else if name == "t" { reading = !phonetic } else if name == "rPh" { phonetic = true }
    }
    func parser(_ parser: XMLParser, foundCharacters text: String) { if reading { current += text } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "si" { strings.append(current) } else if name == "t" { reading = false } else if name == "rPh" { phonetic = false }
    }
}

private final class SheetReader: NSObject, XMLParserDelegate {
    var rows: [[Sheet.Cell]] = [], text = "", kind = "", row = 0, column = 0, reading = false
    let shared: [String]
    init(_ shared: [String]) { self.shared = shared }

    static func read(_ data: Data, _ shared: [String]) throws -> [[Sheet.Cell]] {
        let reader = SheetReader(shared), parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw Zip.Broken() }
        return reader.rows
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        switch name {
        case "row":
            row = attributes["r"].flatMap { Int($0) }.map { $0 - 1 } ?? rows.count
            column = -1
        case "c":
            kind = attributes["t"] ?? ""
            text = ""
            let letters = (attributes["r"] ?? "").unicodeScalars.prefix { $0.value >= 65 && $0.value <= 90 }
            column = letters.isEmpty ? column + 1 : letters.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1
        case "v", "t": reading = true
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters found: String) { if reading { text += found } }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "v" || name == "t" { reading = false }
        guard name == "c", !text.isEmpty, (0..<20_000).contains(row), (0..<500).contains(column) else { return }
        let cell: Sheet.Cell
        switch kind {
        case "s": cell = Int(text).flatMap { shared.indices.contains($0) ? .text(shared[$0]) : nil } ?? .empty
        case "str", "inlineStr": cell = .text(text)
        case "e": cell = .empty
        case "b": cell = .text(text == "1" ? "ano" : "ne")
        case "d": cell = .text(String(text.prefix(10)))
        default: cell = Double(text).map { .number($0) } ?? .text(text)
        }
        while rows.count <= row { rows.append([]) }
        while rows[row].count <= column { rows[row].append(.empty) }
        rows[row][column] = cell
    }
}
