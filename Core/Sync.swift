import Foundation

/// When something was last changed, and where. The later stamp wins on every device, so all of them end up with the same diary.
struct Stamp: Codable, Equatable, Comparable {
    /// Milliseconds since 1970
    var time: Int
    var device: String
    var gone = false

    static func < (a: Stamp, b: Stamp) -> Bool { (a.time, a.device) < (b.time, b.device) }
}

/// A diary with the stamps of its parts. Each device writes its own into the shared folder and only reads the others,
/// so two devices never write the same file.
struct Snapshot: Codable, Equatable {
    var version = 1
    var diary = Diary()
    /// By part: "guns/<id>", "drills/<session>/<drill>"... What was there before stamps has none and loses to anything newer.
    var stamps: [String: Stamp] = [:]

    // MARK: Changes on this device

    /// Stamps everything that is different from the diary before
    mutating func note(from old: Diary, device: String, at date: Date = Date()) {
        let now = Int(date.timeIntervalSince1970 * 1000), new = diary
        func stamp(_ key: String, gone: Bool = false) {
            // a clock that was set back must not make a change look old
            stamps[key] = Stamp(time: max(now, (stamps[key]?.time ?? 0) + 1), device: device, gone: gone)
        }
        func compare<Item: Identifiable & Equatable>(_ name: String, _ before: [Item], _ after: [Item]) where Item.ID == UUID {
            guard before != after else { return }
            let known = Self.byID(before), left = Set(after.map(\.id))
            for item in after where known[item.id] != item { stamp("\(name)/\(item.id)") }
            for item in before where !left.contains(item.id) { stamp("\(name)/\(item.id)", gone: true) }
        }
        compare("guns", old.guns, new.guns); compare("ammo", old.ammo, new.ammo); compare("upkeep", old.upkeep, new.upkeep)
        compare("gear", old.gear, new.gear); compare("ranges", old.ranges, new.ranges); compare("shooters", old.shooters, new.shooters)
        compare("targets", old.targets, new.targets); compare("papers", old.papers, new.papers)
        for kind in Set(old.limits.keys).union(new.limits.keys) where old.limits[kind] != new.limits[kind] { stamp("limits/\(kind)", gone: new.limits[kind] == nil) }

        guard old.sessions != new.sessions else { return }
        // drills have stamps of their own: one device can add a drill while another writes the review
        compare("sessions", old.sessions.map(\.withoutDrills), new.sessions.map(\.withoutDrills))
        let known = Self.byID(old.sessions), left = Set(new.sessions.map(\.id))
        for session in new.sessions {
            let before = known[session.id]?.drills ?? []
            compare("drills/\(session.id)", before, session.drills)
            if before.map(\.id) != session.drills.map(\.id) { stamp("order/\(session.id)") }
        }
        for session in old.sessions where !left.contains(session.id) { forgetDrills(of: session.id) }
    }

    private mutating func forgetDrills(of id: UUID) {
        stamps["order/\(id)"] = nil
        for key in stamps.keys where key.hasPrefix("drills/\(id)/") { stamps[key] = nil }
    }

    // MARK: Changes from another device

    /// Both together. The result is the same whichever of the two is asked.
    func merged(with other: Snapshot) -> Snapshot {
        var all = Snapshot()
        all.version = max(version, other.version)

        func pick<Value: Codable & Equatable>(_ key: String, _ mine: Value?, _ theirs: Value?) -> Value? {
            let old = Stamp(time: 0, device: "")
            let a = stamps[key] ?? (mine == nil ? nil : old), b = other.stamps[key] ?? (theirs == nil ? nil : old)
            let isMine: Bool
            switch (a, b) {
            case (nil, nil): return nil
            case (_, nil): isMine = true
            case (nil, _): isMine = false
            case let (a?, b?): isMine = a == b ? mine == theirs || Self.text(mine) > Self.text(theirs) : a > b
            }
            if let stamp = isMine ? stamps[key] : other.stamps[key] { all.stamps[key] = stamp }
            return isMine ? mine : theirs
        }
        func join<Item: Identifiable & Codable & Equatable>(_ name: String, _ mine: [Item], _ theirs: [Item]) -> [Item] where Item.ID == UUID {
            let a = Self.byID(mine), b = Self.byID(theirs), prefix = name + "/"
            // what is gone on both sides is remembered too
            for (key, stamp) in stamps.merging(other.stamps, uniquingKeysWith: max) where stamp.gone && key.hasPrefix(prefix) { all.stamps[key] = stamp }
            return (mine.map(\.id) + theirs.map(\.id).filter { a[$0] == nil }).compactMap { pick("\(name)/\($0)", a[$0], b[$0]) }
        }
        let a = diary, b = other.diary
        all.diary.version = max(a.version, b.version)
        all.diary.guns = join("guns", a.guns, b.guns)
        all.diary.ammo = join("ammo", a.ammo, b.ammo)
        all.diary.upkeep = join("upkeep", a.upkeep, b.upkeep)
        all.diary.gear = join("gear", a.gear, b.gear)
        all.diary.ranges = join("ranges", a.ranges, b.ranges)
        all.diary.shooters = join("shooters", a.shooters, b.shooters)
        all.diary.targets = join("targets", a.targets, b.targets)
        all.diary.papers = join("papers", a.papers, b.papers)
        let kinds = Set((Array(stamps.keys) + Array(other.stamps.keys)).filter { $0.hasPrefix("limits/") }.map { String($0.dropFirst(7)) })
        for kind in kinds.union(a.limits.keys).union(b.limits.keys) { all.diary.limits[kind] = pick("limits/\(kind)", a.limits[kind], b.limits[kind]) }

        let mine = Self.byID(a.sessions), theirs = Self.byID(b.sessions)
        all.diary.sessions = join("sessions", a.sessions.map(\.withoutDrills), b.sessions.map(\.withoutDrills))
        // a session deleted on one device while the other was still writing drills into it comes back
        for (deleter, keeper) in [(self, other), (other, self)] {
            for session in keeper.diary.sessions where !all.diary.sessions.contains(where: { $0.id == session.id }) {
                let last = keeper.stamps.filter { $0.key.hasPrefix("drills/\(session.id)/") && !$0.value.gone }.values.max()
                if let last, let deleted = deleter.stamps["sessions/\(session.id)"], last > deleted {
                    all.diary.sessions.append(session.withoutDrills)
                    all.stamps["sessions/\(session.id)"] = last
                }
            }
        }
        for i in all.diary.sessions.indices {
            let id = all.diary.sessions[i].id, x = mine[id]?.drills ?? [], y = theirs[id]?.drills ?? []
            let order = pick("order/\(id)", mine[id] == nil ? nil : x.map(\.id), theirs[id] == nil ? nil : y.map(\.id)) ?? []
            let drills = Self.byID(join("drills/\(id)", x, y))
            let rest = drills.keys.filter { !order.contains($0) }.sorted { $0.uuidString < $1.uuidString }
            all.diary.sessions[i].drills = (order + rest).compactMap { drills[$0] }
        }
        return all
    }

    /// Two devices without a signal can both start S0013. The later one gets the next free number.
    mutating func renumber(device: String, at date: Date = Date()) {
        let before = diary
        var used = Set<String>()
        for session in before.sessions.sorted(by: { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }) where !session.code.isEmpty {
            if used.insert(session.code).inserted { continue }
            let code = diary.nextSessionCode
            if let i = diary.sessions.firstIndex(where: { $0.id == session.id }) { diary.sessions[i].code = code; used.insert(code) }
        }
        if diary != before { note(from: before, device: device, at: date) }
    }

    private static func byID<Item: Identifiable>(_ items: [Item]) -> [Item.ID: Item] { Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
    private static func text<Value: Encodable>(_ value: Value) -> String { (try? Backup.encoder.encode([value])).map { String(decoding: $0, as: UTF8.self) } ?? "" }
}

private extension Session { var withoutDrills: Session { var copy = self; copy.drills = []; return copy } }
