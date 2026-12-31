import Foundation

/// What a set of drills adds up to
struct Tally: Equatable {
    var drills = 0, rounds = 0, points = 0, scored = 0, hits = 0
    /// Rounds of the drills whose hits are known
    var judged = 0
    var ammoCost = 0.0

    var average: Double? { scored > 0 ? Double(points) / Double(scored) : nil }
    var hitRate: Double? { judged > 0 ? Double(hits) / Double(judged) : nil }
}

enum GunState { case clean, soon, overdue }

struct GunSums: Equatable {
    var rounds = 0, sinceCleaning = 0
    var cleaned: Date?
    var gear = 0.0, upkeep = 0.0, total = 0.0
    var interval: Int?

    var state: GunState? {
        guard let interval, interval > 0 else { return nil }
        if sinceCleaning >= interval { return .overdue }
        return Double(sinceCleaning) >= Double(interval) * 0.8 ? .soon : .clean
    }

    var left: Int? { interval.map { max(0, $0 - sinceCleaning) } }
}

extension Diary {
    func gun(of drill: Drill, in session: Session) -> UUID? { drill.gunID ?? session.gunID }

    func tally(_ drills: [Drill]) -> Tally {
        var sum = Tally()
        for drill in drills {
            sum.drills += 1
            sum.rounds += drill.rounds
            if let points = drill.points { sum.points += points; sum.scored += drill.shots.count }
            if let hits = drill.hits { sum.hits += hits; sum.judged += drill.rounds }
            sum.ammoCost += Double(drill.rounds) * (lot(drill.ammoID)?.pricePerRound ?? 0)
        }
        return sum
    }

    /// Only the owner's drills, or everybody's
    func tally(_ session: Session, mine: Bool) -> Tally { tally(session.drills.filter { !mine || $0.shooterID == nil }) }

    /// Sessions with ammunition
    var live: [Session] { sessions.filter { !$0.dry } }

    /// Everything shot with the gun, by the owner or by everybody
    func tally(gun id: UUID, mine: Bool) -> Tally {
        tally(live.flatMap { s in s.drills.filter { gun(of: $0, in: s) == id && (!mine || $0.shooterID == nil) } })
    }

    /// Everything shot by one person, nil being the owner
    func tally(shooter id: UUID?) -> Tally { tally(live.flatMap(\.drills).filter { $0.shooterID == id }) }

    func jams(gun id: UUID) -> [Jam] { live.flatMap { s in s.drills.filter { gun(of: $0, in: s) == id }.flatMap(\.jams) } }
    func jams(lot id: UUID) -> [Jam] { live.flatMap(\.drills).filter { $0.ammoID == id }.flatMap(\.jams) }

    /// Every shot placed on a target by its owner, for one picture
    func shots(on targetID: UUID, gun gunID: UUID? = nil, since: Date? = nil) -> [Shot] {
        sessions.filter { since == nil || $0.date >= since! }.flatMap { s in
            s.drills.filter { $0.targetID == targetID && $0.shooterID == nil && (gunID == nil || gun(of: $0, in: s) == gunID) }
        }.flatMap(\.shots).filter { $0.x != nil }
    }

    // MARK: What needs attention

    /// Ammunition below the limit that the owner has set for it
    var lowStock: [(name: String, left: Int, limit: Int)] {
        limits.compactMap { kind, limit in
            let lots = ammo.filter { $0.kind == kind }
            let count = lots.reduce(0) { $0 + max(0, left($1)) }
            return lots.isEmpty || count >= limit ? nil : (lots[0].name.isEmpty ? lots[0].code : lots[0].name, count, limit)
        }.sorted { $0.0 < $1.0 }
    }

    /// Papers and range passes by the day they run out
    var expiries: [Paper] {
        (papers + ranges.compactMap { range in range.to.map { Paper(id: range.id, name: "Permanentka \(range.name)", until: $0, days: 30) } })
            .sorted { $0.until < $1.until }
    }

    /// Those to renew now. A pass that was not renewed stops nagging after two weeks.
    func expiring(on day: Date = Date(), calendar: Calendar = .current) -> [(paper: Paper, daysLeft: Int)] {
        expiries.compactMap { paper in
            let left = calendar.dateComponents([.day], from: calendar.startOfDay(for: day), to: calendar.startOfDay(for: paper.until)).day ?? 0
            let isPass = !papers.contains { $0.id == paper.id }
            return left > paper.days || (isPass && left < -14) ? nil : (paper, left)
        }
    }

    // MARK: Money

    func visits(_ placeID: UUID?) -> Int { placeID == nil ? 0 : sessions.filter { $0.placeID == placeID && !$0.dry }.count }

    /// The pass, split evenly over all visits so far
    func passShare(_ session: Session) -> Double {
        guard !session.dry, let price = place(session.placeID)?.passPrice else { return 0 }
        return price / Double(max(1, visits(session.placeID)))
    }

    func cost(_ session: Session) -> Double { (session.dry ? 0 : tally(session.drills).ammoCost) + (session.fee ?? 0) + passShare(session) }

    struct Spending: Equatable {
        var guns = 0.0, gear = 0.0, ammo = 0.0, upkeep = 0.0, ranges = 0.0
        var total: Double { guns + gear + ammo + upkeep + ranges }
    }

    var spending: Spending {
        Spending(guns: guns.compactMap(\.price).reduce(0, +), gear: gear.compactMap(\.price).reduce(0, +),
                 ammo: ammo.compactMap(\.price).reduce(0, +), upkeep: upkeep.compactMap(\.price).reduce(0, +),
                 ranges: ranges.compactMap(\.passPrice).reduce(0, +) + sessions.compactMap(\.fee).reduce(0, +))
    }

    // MARK: Guns and ammunition

    func sums(_ gun: Gun, calendar: Calendar = .current) -> GunSums {
        var result = GunSums(rounds: gun.roundsBefore, interval: gun.cleaningInterval)
        let care = upkeep.filter { $0.gunID == gun.id }
        result.cleaned = care.map(\.date).max()
        if result.cleaned == nil { result.sinceCleaning = gun.roundsBefore }
        for session in sessions where !session.dry {
            let rounds = session.drills.filter { self.gun(of: $0, in: session) == gun.id }.reduce(0) { $0 + $1.rounds }
            result.rounds += rounds
            // cleaned after shooting on the same day
            if let cleaned = result.cleaned, calendar.startOfDay(for: session.date) <= calendar.startOfDay(for: cleaned) { continue }
            result.sinceCleaning += rounds
        }
        result.gear = gear.filter { $0.gunID == gun.id }.compactMap(\.price).reduce(0, +)
        result.upkeep = care.compactMap(\.price).reduce(0, +)
        result.total = (gun.price ?? 0) + result.gear + result.upkeep
        return result
    }

    func used(_ lot: Ammo) -> Int { live.flatMap(\.drills).filter { $0.ammoID == lot.id }.reduce(0) { $0 + $1.rounds } }
    func left(_ lot: Ammo) -> Int { lot.count - used(lot) }

    /// Rounds left by caliber, most first
    var stock: [(caliber: String, count: Int)] {
        var sums: [String: Int] = [:]
        for lot in ammo { sums[lot.caliber, default: 0] += max(0, left(lot)) }
        for gun in guns where !gun.caliber.isEmpty && !sums.keys.contains(where: { !$0.isEmpty && Self.fits($0, gun.caliber) }) { sums[gun.caliber] = 0 }
        return sums.map { ($0.key, $0.value) }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }
    }

    /// Lots that are not used up, the newest first
    private var lotsLeft: [Ammo] { ammo.filter { left($0) > 0 }.sorted { ($0.bought ?? .distantPast) > ($1.bought ?? .distantPast) } }

    /// Those that fit the gun
    func lots(for gunID: UUID?) -> [Ammo] { lotsLeft.filter { Self.fits($0.caliber, gun(gunID)?.caliber ?? "") } }

    /// The rest, with the gun that each of them is for
    func otherLots(for gunID: UUID?) -> [(gun: Gun?, lots: [Ammo])] {
        var rest = lotsLeft.filter { !Self.fits($0.caliber, gun(gunID)?.caliber ?? "") }, groups: [(gun: Gun?, lots: [Ammo])] = []
        for gun in guns where gun.id != gunID && gun.state != "prodaná" && !gun.caliber.isEmpty {
            let lots = rest.filter { Self.fits($0.caliber, gun.caliber) }
            if !lots.isEmpty { groups.append((gun, lots)); rest.removeAll { lot in lots.contains { $0.id == lot.id } } }
        }
        if !rest.isEmpty { groups.append((nil, rest)) }
        return groups
    }

    /// Different names for ammunition that people use in the same guns. Only for offering it; what goes into a gun is up to its owner.
    private static let sameCalibers = [["223", "5.56"], ["308", "7.62x51"], ["9x19", "9mm", "9luger", "9para"], ["380", "9x17", "9browning"], ["32acp", "7.65x17", "7.65browning"], ["45acp", "11.43x23"]]

    /// "223" is ".223 Rem" and "5.56x45", and "9x19" is "9 x 19 Luger", but "22" is not "223". An empty caliber fits everything.
    static func fits(_ a: String, _ b: String) -> Bool {
        func plain(_ text: String) -> String { String(text.lowercased().replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace }.drop { $0 == "." }) }
        func starts(_ long: String, _ short: String) -> Bool { long.hasPrefix(short) && long.dropFirst(short.count).first?.isNumber != true }
        let a = plain(a), b = plain(b)
        if a.isEmpty || b.isEmpty || starts(a, b) || starts(b, a) { return true }
        return sameCalibers.contains { names in names.contains { starts(a, $0) } && names.contains { starts(b, $0) } }
    }

    // MARK: Statistics

    /// Average points by distance, nearest first
    func averages(mine: Bool) -> [(distance: String, tally: Tally)] {
        let drills = live.flatMap(\.drills).filter { (!mine || $0.shooterID == nil) && !$0.shots.isEmpty && !$0.distance.isEmpty }
        return Dictionary(grouping: drills, by: \.distance).map { ($0.key, tally($0.value)) }
            .sorted { (Num.parse($0.0) ?? 1e9, $0.0) < (Num.parse($1.0) ?? 1e9, $1.0) }
    }

    func rating(_ key: KeyPath<Session, Int?>) -> Double? {
        let values = sessions.compactMap { $0[keyPath: key] }
        return values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
    }

    /// The last session's choices, for the next one
    func newSession(on date: Date = Date()) -> Session {
        let last = sessions.max { $0.date < $1.date }
        var session = Session(code: nextSessionCode, date: date, placeID: last?.placeID, gunID: last?.gunID)
        session.goal = last?.goal ?? ""
        session.lane = last?.lane
        session.indoor = last?.indoor
        session.light = last?.light ?? ""
        // the last session may have no drills yet
        let drill = live.filter { !$0.drills.isEmpty && (last?.gunID == nil || $0.gunID == last?.gunID) }.max { $0.date < $1.date }?.drills.last
        let lots = lots(for: session.gunID)
        session.ammoID = lots.first { $0.id == drill?.ammoID }?.id ?? lots.first?.id
        session.targetID = drill?.targetID ?? last?.targetID
        return session
    }

    /// The same drill once more, without its shots
    func nextDrill(in session: Session) -> Drill {
        guard let last = session.drills.last else {
            return Drill(ammoID: session.ammoID, targetID: session.targetID)
        }
        return Drill(name: last.name, distance: last.distance, rounds: last.rounds, gunID: last.gunID, ammoID: last.ammoID,
                     shooterID: last.shooterID, targetID: last.targetID)
    }
}
