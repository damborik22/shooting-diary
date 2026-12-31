import XCTest
@testable import ShootingDiary

final class SyncTests: XCTestCase {
    /// A device with its own clock, which only sees the others through snapshots
    private struct Device {
        let name: String
        var snapshot = Snapshot()
        mutating func change(_ time: Double, _ work: (inout Diary) -> Void) {
            let old = snapshot.diary
            work(&snapshot.diary)
            snapshot.note(from: old, device: name, at: Date(timeIntervalSince1970: time))
        }
        mutating func read(_ other: Device) { snapshot = snapshot.merged(with: other.snapshot) }
    }

    /// Lists other than drills may be in another order
    private func same(_ a: Snapshot, _ b: Snapshot, _ text: String = "", line: UInt = #line) {
        func sorted(_ d: Diary) -> Diary {
            var d = d
            d.sessions.sort { $0.id.uuidString < $1.id.uuidString }; d.guns.sort { $0.id.uuidString < $1.id.uuidString }
            return d
        }
        XCTAssertEqual(sorted(a.diary), sorted(b.diary), text, line: line)
        XCTAssertEqual(a.stamps, b.stamps, text, line: line)
    }

    private let day = Date(timeIntervalSince1970: 1_800_000_000)

    private func pair() -> (Device, Device) {
        var phone = Device(name: "A")
        phone.change(10) { $0.guns = [Gun(code: "G1")]; $0.sessions = [Session(code: "S0001", date: day, drills: [Drill(name: "1")])]; $0.limits = ["x": 5] }
        var pad = Device(name: "B")
        pad.read(phone)
        return (phone, pad)
    }

    func testEmptyDeviceGetsEverything() {
        let (phone, pad) = pair()
        same(phone.snapshot, pad.snapshot)
        XCTAssertEqual(pad.snapshot.diary.sessions[0].drills.count, 1)
    }

    func testReviewAndDrillsTogether() {
        var (phone, pad) = pair()
        phone.change(20) { $0.sessions[0].drills.append(Drill(name: "2")) }
        pad.change(21) { $0.sessions[0].worked = "Dech" }
        phone.change(22) { $0.sessions[0].drills.append(Drill(name: "3")) }
        pad.change(23) { $0.guns[0].notes = "olej" }
        let before = phone
        phone.read(pad); pad.read(before)
        same(phone.snapshot, pad.snapshot)
        XCTAssertEqual(pad.snapshot.diary.sessions[0].drills.map(\.name), ["1", "2", "3"])
        XCTAssertEqual(phone.snapshot.diary.sessions[0].worked, "Dech")
    }

    func testDeletedStaysDeletedUnlessSomeoneWroteLater() {
        var (phone, pad) = pair()
        pad.change(20) { $0.guns = []; $0.sessions = []; $0.limits = [:] }
        var old = phone
        phone.read(pad)
        XCTAssertTrue(phone.snapshot.diary.isEmpty && phone.snapshot.diary.limits.isEmpty)
        // the other one had been on the range without a signal
        old.change(30) { $0.sessions[0].drills.append(Drill(name: "2")) }
        let before = old
        old.read(pad); pad.read(before)
        same(old.snapshot, pad.snapshot)
        XCTAssertEqual(old.snapshot.diary.sessions[0].drills.map(\.name), ["1", "2"])
        XCTAssertTrue(old.snapshot.diary.guns.isEmpty)
    }

    func testLaterChangeWinsEvenWithTheClockSetBack() {
        var (phone, pad) = pair()
        phone.change(50) { $0.guns[0].notes = "a" }
        pad.read(phone)
        pad.change(3) { $0.guns[0].notes = "b" }
        phone.read(pad)
        XCTAssertEqual(phone.snapshot.diary.guns[0].notes, "b")
    }

    func testSameNumberOnTwoDevices() {
        var (phone, pad) = pair()
        phone.change(20) { $0.sessions.append(Session(code: "S0002", date: day.addingTimeInterval(1))) }
        pad.change(21) { $0.sessions.append(Session(code: "S0002", date: day.addingTimeInterval(2))) }
        let before = phone
        phone.read(pad); phone.snapshot.renumber(device: "A", at: Date(timeIntervalSince1970: 30))
        pad.read(before); pad.snapshot.renumber(device: "B", at: Date(timeIntervalSince1970: 31))
        let again = phone
        phone.read(pad); pad.read(again)
        same(phone.snapshot, pad.snapshot)
        XCTAssertEqual(phone.snapshot.diary.sessions.map(\.code).sorted(), ["S0001", "S0002", "S0003"])
    }

    func testBothHadTheSameBackup() {
        // no stamps on either side
        var diary = Diary()
        diary.guns = [Gun(code: "G1")]
        var other = diary
        other.guns[0].notes = "x"
        let a = Snapshot(diary: diary), b = Snapshot(diary: other)
        same(a.merged(with: b), b.merged(with: a))
        XCTAssertEqual(a.merged(with: b).diary.guns.count, 1)
    }

    /// Random work on three devices that meet at random. In the end all have the same diary.
    func testRandomWork() {
        var random = SeededRandom(state: 7)
        for round in 0..<60 {
            var all = ["A", "B", "C"].map { Device(name: $0) }
            for step in 0..<40 {
                let i = Int.random(in: 0..<3, using: &random), kind = Int.random(in: 0..<8, using: &random)
                if kind < 2 { all[i].read(all[(i + 1 + kind) % 3]); continue }
                all[i].change(Double(step) + Double.random(in: -3...3, using: &random)) { d in
                    let s = d.sessions.indices.randomElement(using: &random)
                    switch kind {
                    case 2: d.sessions.append(Session(code: "S\(round)-\(step)", date: day))
                    case 3: if let s { d.sessions[s].drills.append(Drill(name: "\(step)")) }
                    case 4: if let s { d.sessions[s].worked = "\(step)" }
                    case 5: if let s, !d.sessions[s].drills.isEmpty { d.sessions[s].drills.removeFirst() }
                    case 6: if let s, step % 2 == 0 { d.sessions.remove(at: s) } else { d.guns.append(Gun(code: "\(step)")) }
                    default: d.limits["k\(step % 3)"] = step % 2 == 0 ? step : nil
                    }
                }
            }
            for _ in 0..<3 { for i in 0..<3 { for k in 1..<3 { all[i].read(all[(i + k) % 3]) } } }
            same(all[0].snapshot, all[1].snapshot, "round \(round)")
            same(all[0].snapshot, all[2].snapshot, "round \(round)")
        }
    }

    func testFile() throws {
        let (phone, _) = pair()
        XCTAssertEqual(try Backup.decoder.decode(Snapshot.self, from: Backup.encoder.encode(phone.snapshot)), phone.snapshot)
    }
}

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
