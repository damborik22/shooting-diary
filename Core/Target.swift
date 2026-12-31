import Foundation

/// A target: its picture and where its zones are. Lengths are parts of the picture's width.
struct Target: Codable, Equatable, Identifiable {
    enum Picture: String, Codable { case pistol, pistolNegative, prone, rifle, photo, none }

    var id = UUID()
    var code = ""
    var name = ""
    var kind = ""
    var picture = Picture.none
    var photo: String?
    /// Height of the picture for a width of 1
    var aspect = 1.0
    var centerX = 0.5
    var centerY = 0.5
    /// Outer edge of the largest ring
    var radius = 0.46875
    /// Outer edge of the smallest ring, when it is not as wide as the others
    var bull: Double?
    var topZone = 10
    var lowZone = 1
    var hasInnerTen = false
    /// Points for a hit outside the rings but still on the figure
    var restZone: Int?
    /// Real width of the whole picture, for distances in millimetres
    var widthMM: Double?
    var use = ""
    var notes = ""

    /// Zones to offer as buttons, best first
    var zones: [Int] {
        let rings = Array((min(lowZone, topZone)...max(lowZone, topZone)).reversed())
        return (hasInnerTen ? [11] : []) + rings + (restZone.map { rings.contains($0) || $0 <= 0 ? [] : [$0] } ?? [])
    }

    var canTap: Bool { picture != .none && (picture != .photo || photo != nil) }
    private var inner: Double { bull ?? radius / Double(topZone - lowZone + 1) }
    private var ringWidth: Double { topZone > lowZone ? (radius - inner) / Double(topZone - lowZone) : 0 }
    var innerTen: Double { inner / 2 }

    /// Rings from the largest, as (radius, zone)
    var rings: [(radius: Double, zone: Int)] {
        (lowZone...topZone).map { (inner + ringWidth * Double(topZone - $0), $0) }
    }

    /// The zone at a place on the picture. A hole that touches a line counts as the higher zone.
    func zone(x: Double, y: Double, holeMM: Double = 9) -> Int {
        let hole = (widthMM ?? 0) > 0 ? holeMM / 2 / widthMM! : 0
        let away = max(0, (pow(x - centerX, 2) + pow((y - centerY) * aspect, 2)).squareRoot() - hole)
        if hasInnerTen, away <= innerTen { return 11 }
        // the figure is cut out: the rings go on around it, points do not
        guard isOnFigure(x: x, y: y, slack: hole) else { return 0 }
        if let ring = rings.last(where: { away <= $0.radius }) { return ring.zone }
        return restZone ?? 0
    }

    private func isOnFigure(x: Double, y: Double, slack: Double) -> Bool {
        guard picture == .prone else { return true }
        return Self.proneFigure.contains { x >= $0.0 - slack && x <= $0.2 + slack && y >= $0.1 - slack && y <= $0.3 + slack }
    }

    /// Head and body of target 135, as left, top, right, bottom
    static let proneFigure = [(0.284375, 0.03125, 0.715625, 0.371875), (0.03125, 0.371875, 0.96875, 0.96875)]

    /// Targets that anybody can add with a tap
    static let catalogue: [Target] = [
        Target(name: "Nekrytě ležící figura", kind: "135 P1", picture: .prone, lowZone: 6, restZone: 5, widthMM: 533),
        Target(name: "Nekrytě ležící figura malá", kind: "135 P-II", picture: .prone, lowZone: 6, restZone: 5, widthMM: 265),
        Target(name: "Pistolový mezinárodní 50/20", kind: "pistolový 11-0", picture: .pistol, hasInnerTen: true, widthMM: 533),
        Target(name: "Pistolový 50/20 negativní", kind: "pistolový 11-0", picture: .pistolNegative, hasInnerTen: true, widthMM: 533),
        Target(name: "Malorážkový", kind: "pistolový 10-1", picture: .rifle, bull: 0.0316, widthMM: 164.7),
    ]
}

extension Gun {
    /// Width of the hole in paper, from calibers such as "9x19", ".223" or "7,62x39"
    var holeMM: Double {
        if let hole = Caliber.known(caliber)?.hole { return hole }
        let digits = caliber.replacingOccurrences(of: ",", with: ".").drop { !$0.isNumber && $0 != "." }.prefix { $0.isNumber || $0 == "." }
        guard let size = Double(digits), size > 0 else { return 9 }
        // .22 and 223 are parts of an inch, 9 and 7.62 are millimetres
        if size < 1 { return size * 25.4 }
        if size > 100 { return size * 0.0254 }
        return size >= 20 ? size * 0.254 : size
    }
}

/// The middle of the shots placed on a target
struct ShotGroup: Equatable {
    /// To the right and down, in parts of the picture's width
    let dx: Double, dy: Double
    /// Largest distance between two shots
    let spread: Double
    let widthMM: Double?

    init?(_ shots: [Shot], on target: Target) {
        let places = shots.compactMap { shot in shot.x.flatMap { x in shot.y.map { (x, $0 * target.aspect) } } }
        guard places.count > 1 else { return nil }
        dx = places.map(\.0).reduce(0, +) / Double(places.count) - target.centerX
        dy = places.map(\.1).reduce(0, +) / Double(places.count) - target.centerY * target.aspect
        var widest = 0.0
        for a in places { for b in places { widest = max(widest, (pow(a.0 - b.0, 2) + pow(a.1 - b.1, 2)).squareRoot()) } }
        spread = widest
        widthMM = target.widthMM
    }

    var text: String {
        guard let widthMM else { return "Skupina je " + (drift == .center ? "na středu" : drift.name) }
        let across = Int((abs(dx) * widthMM).rounded()), along = Int((abs(dy) * widthMM).rounded())
        return "Střed skupiny: \(across) mm \(dx < 0 ? "vlevo" : "vpravo"), \(along) mm \(dy < 0 ? "nahoře" : "dole")"
    }

    /// Which way the shots go, or the centre when they are close to it
    var drift: Drift {
        guard (dx * dx + dy * dy).squareRoot() > 0.03 else { return .center }
        let sectors: [Drift] = [.right, .downRight, .down, .downLeft, .left, .upLeft, .up, .upRight]
        let turn = atan2(dy, dx) / (.pi / 4)
        return sectors[(Int(turn.rounded()) + 8) % 8]
    }
}
