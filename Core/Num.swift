import Foundation

enum Num {
    /// Reads "1 234,5" and "1234.5". Nil for anything else, such as "-".
    static func parse(_ text: String) -> Double? {
        let clean = text.filter { !$0.isWhitespace && $0 != "\u{a0}" && $0 != "\u{202f}" }.replacingOccurrences(of: ",", with: ".")
        guard !clean.isEmpty, clean.allSatisfy({ "0123456789.-".contains($0) }), let value = Double(clean), value.isFinite else { return nil }
        return value
    }

    static func int(_ text: String) -> Int? { parse(text).flatMap { abs($0) < 1e9 ? Int($0.rounded()) : nil } }

    /// 1234.5, for files
    static func plain(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
    }

    /// 1 234,50 with at most `digits` decimals, for people
    static func text(_ value: Double, digits: Int = 1, always: Bool = false) -> String {
        var scale = 1.0
        for _ in 0..<digits { scale *= 10 }
        let whole = Int((abs(value) * scale).rounded())
        var fraction = digits > 0 ? String(whole % Int(scale)) : ""
        fraction = String(repeating: "0", count: max(0, digits - fraction.count)) + fraction
        if !always { while fraction.hasSuffix("0") { fraction.removeLast() } }
        var integer = "", rest = String(whole / Int(scale))
        while rest.count > 3 { integer = "\u{a0}" + rest.suffix(3) + integer; rest.removeLast(3) }
        return (value < 0 && whole > 0 ? "−" : "") + rest + integer + (fraction.isEmpty ? "" : "," + fraction)
    }

    /// "1 rána", "3 rány", "5 ran"
    static func count(_ value: Int, _ one: String, _ few: String, _ many: String) -> String {
        text(value) + "\u{a0}" + (value == 1 ? one : (2...4).contains(value) ? few : many)
    }

    static func rounds(_ value: Int) -> String { count(value, "rána", "rány", "ran") }

    static func text(_ value: Int) -> String { text(Double(value), digits: 0) }
    static func crowns(_ value: Double) -> String { text(value, digits: 0) + "\u{a0}Kč" }
}
