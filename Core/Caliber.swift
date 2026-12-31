import Foundation

/// A caliber to choose from the list. The diary keeps only its name, so one that is not here can be typed.
struct Caliber: Identifiable, Equatable {
    enum Kind: String, CaseIterable { case pistol = "Pistole a revolvery", rifle = "Pušky", rimfire = "Malorážky", shotgun = "Brokovnice", air = "Vzduchovky" }

    let name: String
    let kind: Kind
    /// Other names of the same thing
    var others: [String] = []
    /// Calibers that people use in the same guns. Only for offering them; what goes into a gun is up to its owner.
    var family = ""
    /// Width of the hole when it can't be read from the name
    var hole: Double?
    var id: String { name }

    static let all: [Caliber] = [
        Caliber(name: "9x19", kind: .pistol, others: ["9 mm Luger", "9 mm Para", "9 mm", "9 Luger", "9 Para"]),
        Caliber(name: ".22 LR", kind: .rimfire, others: ["22", "5,6x15R"]),
        Caliber(name: ".223 Rem", kind: .rifle, others: ["223"], family: "223"),
        Caliber(name: "5,56x45", kind: .rifle, others: ["5,56"], family: "223"),
        Caliber(name: "7,62x39", kind: .rifle),
        Caliber(name: ".308 Win", kind: .rifle, others: ["308"], family: "308"),
        Caliber(name: "7,62x51", kind: .rifle, family: "308"),
        Caliber(name: "6,35 Browning", kind: .pistol, others: [".25 ACP", ".25 Auto", "6,35x16"]),
        Caliber(name: "7,65 Browning", kind: .pistol, others: [".32 ACP", ".32 Auto", "7,65x17"]),
        Caliber(name: "7,62x25", kind: .pistol, others: ["7,62 Tokarev"]),
        Caliber(name: "9 mm Browning", kind: .pistol, others: [".380 ACP", ".380 Auto", "380", "9x17", "9 Browning"]),
        Caliber(name: "9x18", kind: .pistol, others: ["9 mm Makarov", "9 Makarov"]),
        Caliber(name: ".357 SIG", kind: .pistol),
        Caliber(name: ".38 Special", kind: .pistol, others: ["38"], family: "357"),
        Caliber(name: ".357 Magnum", kind: .pistol, others: ["357"], family: "357"),
        Caliber(name: ".40 S&W", kind: .pistol, others: ["40"]),
        Caliber(name: "10 mm Auto", kind: .pistol, others: ["10 mm"]),
        Caliber(name: ".44 Magnum", kind: .pistol, others: ["44"]),
        Caliber(name: ".45 ACP", kind: .pistol, others: ["45 Auto", "45", "11,43x23"]),
        Caliber(name: ".50 AE", kind: .pistol),
        Caliber(name: "5,7x28", kind: .pistol),
        Caliber(name: ".222 Rem", kind: .rifle, others: ["222"]),
        Caliber(name: "5,45x39", kind: .rifle),
        Caliber(name: ".243 Win", kind: .rifle, others: ["243"]),
        Caliber(name: "6,5 Creedmoor", kind: .rifle),
        Caliber(name: "6,5x55", kind: .rifle),
        Caliber(name: ".270 Win", kind: .rifle, others: ["270"]),
        Caliber(name: "7x57", kind: .rifle),
        Caliber(name: "7x64", kind: .rifle),
        Caliber(name: ".300 Blackout", kind: .rifle, others: [".300 AAC", ".300 BLK"]),
        Caliber(name: ".300 Win Mag", kind: .rifle),
        Caliber(name: ".30-06", kind: .rifle, others: ["30-06 Springfield"]),
        Caliber(name: "7,62x54R", kind: .rifle, others: ["7,62x54"]),
        Caliber(name: "8x57", kind: .rifle, others: ["7,92x57"]),
        Caliber(name: ".338 Lapua Magnum", kind: .rifle, others: ["338"]),
        Caliber(name: ".50 BMG", kind: .rifle, others: ["12,7x99"]),
        Caliber(name: ".17 HMR", kind: .rimfire, others: ["17"]),
        Caliber(name: ".22 WMR", kind: .rimfire, others: ["22 Magnum"]),
        Caliber(name: "12/70", kind: .shotgun, others: ["12x70"], family: "12", hole: 18.5),
        Caliber(name: "12/76", kind: .shotgun, others: ["12x76"], family: "12", hole: 18.5),
        Caliber(name: "16/70", kind: .shotgun, others: ["16x70"], hole: 16.8),
        Caliber(name: "20/70", kind: .shotgun, others: ["20x70"], family: "20", hole: 15.6),
        Caliber(name: "20/76", kind: .shotgun, others: ["20x76"], family: "20", hole: 15.6),
        Caliber(name: ".410", kind: .shotgun, others: ["36/76"], hole: 10.4),
        Caliber(name: "4,5 mm", kind: .air, others: [".177", "4,5"]),
        Caliber(name: "5,5 mm", kind: .air, others: ["5,5"]),
    ]

    /// Without spaces, the leading point and the comma, so that "9 x 19" is "9x19" and ".223" is "223"
    private static func plain(_ text: String) -> String {
        String(text.lowercased().replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "×", with: "x").filter { !$0.isWhitespace }.drop { $0 == "." })
    }

    /// "223rem" starts with "223", but "223" does not start with "22"
    private static func starts(_ long: String, _ short: String) -> Bool { long.hasPrefix(short) && long.dropFirst(short.count).first?.isNumber != true }

    private static let names: [(text: String, caliber: Caliber)] = all.flatMap { caliber in ([caliber.name] + caliber.others).map { (plain($0), caliber) } }

    /// The caliber in the list that a typed or imported text means. The longest name wins: "22 WMR" is not "22".
    static func known(_ text: String) -> Caliber? {
        let text = plain(text)
        return names.filter { starts(text, $0.text) }.max { $0.text.count < $1.text.count }?.caliber
    }

    /// Whether to offer one for the other. An empty caliber fits everything.
    static func fits(_ a: String, _ b: String) -> Bool {
        let x = plain(a), y = plain(b)
        if x.isEmpty || y.isEmpty || x == y { return true }
        if let first = known(a), let second = known(b) { return first == second || !first.family.isEmpty && first.family == second.family }
        return starts(x, y) || starts(y, x)
    }

    /// What to buy for a gun: its caliber and those used in the same guns, or its own words when they are not in the list
    static func choices(for gun: Gun) -> [String] {
        guard let known = known(gun.caliber) else { return gun.caliber.isEmpty ? [] : [gun.caliber] }
        return all.filter { $0 == known || !known.family.isEmpty && $0.family == known.family }.map(\.name)
    }

    /// For searching: "luger" finds 9x19
    func matches(_ search: String) -> Bool {
        let search = Self.plain(search)
        return search.isEmpty || ([name] + others).contains { Self.plain($0).contains(search) }
    }
}
