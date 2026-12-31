import Foundation

/// Everything the app knows. Starts empty.
/// Fields added after 0.0.1 must be optional, or old diaries can no longer be read.
struct Diary: Codable, Equatable {
    var version = 1
    var sessions: [Session] = []
    var guns: [Gun] = []
    var ammo: [Ammo] = []
    var upkeep: [Upkeep] = []
    var gear: [Gear] = []
    var ranges: [Place] = []
    var shooters: [Shooter] = []
    var targets: [Target] = []
    var papers: [Paper] = []
    /// Warn when fewer rounds are left, by kind of ammunition. Nothing warns unless it is set here.
    var limits: [String: Int] = [:]

    var isEmpty: Bool {
        sessions.isEmpty && guns.isEmpty && ammo.isEmpty && upkeep.isEmpty && gear.isEmpty
            && ranges.isEmpty && shooters.isEmpty && targets.isEmpty && papers.isEmpty
    }

    func gun(_ id: UUID?) -> Gun? { guns.first { $0.id == id } }
    func lot(_ id: UUID?) -> Ammo? { ammo.first { $0.id == id } }
    func place(_ id: UUID?) -> Place? { ranges.first { $0.id == id } }
    func shooter(_ id: UUID?) -> Shooter? { shooters.first { $0.id == id } }
    func target(_ id: UUID?) -> Target? { targets.first { $0.id == id } }

    /// S0013 after S0012
    var nextSessionCode: String { Self.next("S", sessions.map(\.code)) }
    var nextAmmoCode: String { Self.next("N", ammo.map(\.code)) }
    var nextGearCode: String { Self.next("P", gear.map(\.code)) }
    var nextTargetCode: String { Self.next("T", targets.map(\.code), digits: 2) }

    private static func next(_ letter: String, _ codes: [String], digits: Int = 4) -> String {
        let top = codes.compactMap { $0.hasPrefix(letter) ? Int($0.dropFirst()) : nil }.max() ?? 0
        let number = String(top + 1)
        return letter + String(repeating: "0", count: max(0, digits - number.count)) + number
    }
}

struct Session: Codable, Equatable, Identifiable {
    var id = UUID()
    var code = ""
    var date = Date()
    var placeID: UUID?
    var gunID: UUID?
    var ammoID: UUID?
    var targetID: UUID?
    /// Dry fire: no ammunition, no rounds through the gun
    var dry = false
    var goal = ""
    var minutes: Int?
    var lane: Int?
    var indoor: Bool?
    var light = ""
    var wind = ""
    var temperature: Double?
    var fee: Double?
    var focus: Int?
    var fitness: Int?
    var satisfaction: Int?
    var mistakes: [String] = []
    var drift: Drift?
    var malfunctions = ""
    var worked = ""
    var improve = ""
    var next = ""
    var notes = ""
    var photos: [String] = []
    var drills: [Drill] = []
}

enum Drift: String, Codable, CaseIterable {
    case upLeft, up, upRight, left, center, right, downLeft, down, downRight

    /// As written in the spreadsheet
    var excel: String {
        switch self {
        case .upLeft: "high-L"
        case .up: "nahoru"
        case .upRight: "high-R"
        case .left: "doleva"
        case .center: "centr."
        case .right: "doprava"
        case .downLeft: "low-L"
        case .down: "dolů"
        case .downRight: "low-R"
        }
    }

    var name: String {
        switch self {
        case .upLeft: "vlevo nahoru"
        case .up: "nahoru"
        case .upRight: "vpravo nahoru"
        case .left: "doleva"
        case .center: "na střed"
        case .right: "doprava"
        case .downLeft: "vlevo dolů"
        case .down: "dolů"
        case .downRight: "vpravo dolů"
        }
    }

    init?(excel: String) {
        guard let match = Self.allCases.first(where: { $0.excel == excel }) else { return nil }
        self = match
    }
}

struct Drill: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    /// Text, because "50 - 15" is a distance too
    var distance = ""
    var rounds = 5
    /// Typed or imported hits, used while not every round has its zone
    var typedHits: Int?
    var seconds: Double?
    /// Empty: the gun of the session
    var gunID: UUID?
    var ammoID: UUID?
    /// Empty: the owner of the phone
    var shooterID: UUID?
    var targetID: UUID?
    var shots: [Shot] = []
    var jams: [Jam] = []
    var diagnosis = ""
    var notes = ""
    var photos: [String] = []

    /// A shot in no zone is a miss, never a hit
    var hits: Int? {
        let inZone = shots.filter { $0.zone > 0 }.count
        if !shots.isEmpty, shots.count >= rounds { return min(inZone, rounds) }
        return typedHits ?? (shots.isEmpty ? nil : inZone)
    }

    var points: Int? { shots.isEmpty ? nil : shots.reduce(0) { $0 + $1.zone } }
}

/// A malfunction, written as in the spreadsheet
enum Jam: String, Codable, CaseIterable {
    case feed = "FTF", eject = "FTE", misfire = "selhač", other = "jiná"

    var name: String {
        switch self {
        case .feed: "Nepodání (FTF)"
        case .eject: "Nevyhození (FTE)"
        case .misfire: "Selhač"
        case .other: "Jiná závada"
        }
    }

    /// "2× FTF, 1× FTE"
    static func text(_ jams: [Jam]) -> String {
        allCases.compactMap { kind in
            let count = jams.filter { $0 == kind }.count
            return count > 0 ? "\(count)× \(kind.rawValue)" : nil
        }.joined(separator: ", ")
    }
}

/// Where a round landed. 11 is the inner ten, 0 a miss.
struct Shot: Codable, Equatable {
    var zone: Int
    /// Place on the picture of the target, 0 to 1 from its top left corner
    var x: Double?
    var y: Double?
}

struct Gun: Codable, Equatable, Identifiable {
    var id = UUID()
    var code = ""
    var maker = ""
    var model = ""
    var caliber = ""
    var serial = ""
    var year: Int?
    var price: Double?
    var roundsBefore = 0
    var cleaningInterval: Int?
    var state = "aktivní"
    var notes = ""

    var name: String {
        let full = [maker, model].filter { !$0.isEmpty }.joined(separator: " ")
        return full.isEmpty ? code : full
    }
}

struct Ammo: Codable, Equatable, Identifiable {
    var id = UUID()
    /// Not unique: two loads of one batch may share it
    var code = ""
    var bought: Date?
    var maker = ""
    var bullet = ""
    var caliber = ""
    var grains: Double?
    var lot = ""
    var count = 0
    var price: Double?
    var notes = ""

    /// Lots of the same ammunition share a kind
    var kind: String { [caliber, maker, bullet, grains.map { Num.plain($0) } ?? ""].map { $0.lowercased() }.joined(separator: "|") }
    var pricePerRound: Double { count > 0 ? (price ?? 0) / Double(count) : 0 }
    var name: String { [maker, grains.map { "\(Num.text($0)) gr" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ") }

    /// The text that the spreadsheet uses as the key of a lot
    var excelName: String {
        "\(code) — \(maker) \(caliber) \(grains.map { Num.plain($0) } ?? "")gr" + (lot.isEmpty ? "" : " Lot \(lot)")
    }
}

struct Upkeep: Codable, Equatable, Identifiable {
    static let kinds = ["čištění", "kontrola", "servis", "oprava", "upgrade"]
    var id = UUID()
    var gunID: UUID?
    var date = Date()
    var kind = "čištění"
    var what = ""
    var parts = ""
    var price: Double?
    var who = ""
    var notes = ""
}

struct Gear: Codable, Equatable, Identifiable {
    static let kinds = ["red dot", "optika", "svítilna", "laser", "pažba", "pouzdro", "opasek", "zásobník", "nábojnice", "spoušť",
                        "mířidla", "tlumič", "sluchátka", "brýle", "terče", "jiné"]
    var id = UUID()
    var code = ""
    var bought: Date?
    var kind = "jiné"
    var maker = ""
    var model = ""
    var gunID: UUID?
    var price: Double?
    var shop = ""
    var state = ""
    var notes = ""

    var name: String { [maker, model].filter { !$0.isEmpty }.joined(separator: " ") }
}

struct Place: Codable, Equatable, Identifiable {
    static let kinds = ["per-visit", "permanentka roční", "permanentka půlroční", "permanentka měsíční", "brigáda", "jiné"]
    var id = UUID()
    var name = ""
    var kind = "per-visit"
    var passPrice: Double?
    var visitPrice: Double?
    var from: Date?
    var to: Date?
    var notes = ""
}

struct Shooter: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var kind = "host"
    var notes = ""
}

/// A licence, a medical check or anything else that runs out
struct Paper: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var until = Date()
    /// How many days ahead to remind
    var days = 60
    var notes = ""
}
