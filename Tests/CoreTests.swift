import XCTest
@testable import ShootingDiary

final class CoreTests: XCTestCase {
    private func day(_ text: String) -> Date { Workbook.day(text)! }

    // MARK: Targets

    func testProneFigure() {
        let t = Target.catalogue[0]
        XCTAssertEqual(t.zones, [10, 9, 8, 7, 6, 5])
        XCTAssertEqual(t.zone(x: 0.5, y: 0.5), 10)
        XCTAssertEqual(t.zone(x: 0.5 + 0.12, y: 0.5), 9)
        XCTAssertEqual(t.zone(x: 0.05, y: 0.95), 5, "a corner of the body, outside the rings")
        XCTAssertEqual(t.zone(x: 0.1, y: 0.1), 0, "beside the head, inside the largest ring's square")
        XCTAssertEqual(t.zone(x: 0.5, y: 0.01), 0, "above the head")
    }

    func testLineCountsAsHigherZone() {
        let t = Target.catalogue[2] // 50/20: the ten is 50 mm wide
        let mm = 1 / t.widthMM!
        XCTAssertEqual(t.zone(x: 0.5 + 24.9 * mm, y: 0.5), 10)
        XCTAssertEqual(t.zone(x: 0.5 + 29.4 * mm, y: 0.5), 10, "9 mm hole touches the line")
        XCTAssertEqual(t.zone(x: 0.5 + 29.6 * mm, y: 0.5), 9)
        XCTAssertEqual(t.zone(x: 0.5, y: 0.5 + 12 * mm), 11)
        XCTAssertEqual(t.zone(x: 0.5, y: 0.5 + 253 * mm), 1)
        XCTAssertEqual(t.zone(x: 0.5, y: 0.5 + 256 * mm), 0)
    }

    func testRifleRings() {
        let t = Target.catalogue[4], mm = 1 / t.widthMM!
        XCTAssertEqual(t.zone(x: 0.5 + 5 * mm, y: 0.5, holeMM: 0), 10)
        XCTAssertEqual(t.zone(x: 0.5 + 13 * mm, y: 0.5, holeMM: 0), 9)
        XCTAssertEqual(t.zone(x: 0.5 + 77 * mm, y: 0.5, holeMM: 0), 1)
    }

    func testGroup() throws {
        let t = Target.catalogue[0]
        let shots = [Shot(zone: 10, x: 0.4, y: 0.5), Shot(zone: 10, x: 0.3, y: 0.5), Shot(zone: 0)]
        let group = try XCTUnwrap(ShotGroup(shots, on: t))
        XCTAssertEqual(group.drift, .left)
        XCTAssertEqual(group.text, "Střed skupiny: 80 mm vlevo, 0 mm dole")
        XCTAssertNil(ShotGroup([Shot(zone: 9)], on: t))
    }

    // MARK: Sums

    private func sample() -> Diary {
        var d = Diary()
        d.guns = [Gun(code: "G1", caliber: "9x19", price: 1000, roundsBefore: 100, cleaningInterval: 50)]
        d.ammo = [Ammo(code: "N0001", caliber: "9x19", count: 100, price: 500), Ammo(code: "N0001", caliber: "9x19", count: 10)]
        d.ranges = [Place(name: "A", passPrice: 300)]
        d.shooters = [Shooter(name: "X")]
        for (i, date) in ["2026-01-01", "2026-01-02", "2026-01-03"].enumerated() {
            var s = Session(code: "S000\(i + 1)", date: day(date), placeID: d.ranges[0].id, gunID: d.guns[0].id)
            s.drills = [Drill(distance: "5", rounds: 10, ammoID: d.ammo[0].id, shots: Array(repeating: Shot(zone: 9), count: 9) + [Shot(zone: 0)]),
                        Drill(distance: "10", rounds: 30, ammoID: d.ammo[0].id, shooterID: d.shooters[0].id)]
            d.sessions.append(s)
        }
        d.upkeep = [Upkeep(gunID: d.guns[0].id, date: day("2026-01-02"), price: 50)]
        return d
    }

    func testMissIsNotAHit() {
        let d = sample()
        XCTAssertEqual(d.sessions[0].drills[0].hits, 9)
        XCTAssertNil(d.sessions[0].drills[1].hits)
        XCTAssertEqual(d.tally(d.sessions[0], mine: true).hitRate, 0.9)
        XCTAssertEqual(d.tally(d.sessions[0], mine: false).rounds, 40)
        XCTAssertEqual(d.tally(d.sessions[0], mine: true).average, 8.1)
    }

    func testCleaningStockAndCost() {
        let d = sample(), sums = d.sums(d.guns[0])
        XCTAssertEqual(sums.rounds, 220)
        XCTAssertEqual(sums.sinceCleaning, 40, "cleaned after shooting on the same day")
        XCTAssertEqual(sums.state, .soon)
        XCTAssertEqual(sums.total, 1050)
        XCTAssertEqual(d.left(d.ammo[0]), -20)
        XCTAssertEqual(d.left(d.ammo[1]), 10, "the same code is another lot")
        XCTAssertEqual(d.stock.first?.count, 10)
        XCTAssertEqual(d.cost(d.sessions[0]), 40 * 5 + 100)
        XCTAssertEqual(d.nextSessionCode, "S0004")
        XCTAssertEqual(Diary().nextSessionCode, "S0001")
        XCTAssertEqual(d.newSession().ammoID, d.ammo[1].id, "a used up lot is not offered")
    }

    func testDryFireUsesNothing() {
        var d = sample()
        let before = (d.sums(d.guns[0]), d.left(d.ammo[0]), d.passShare(d.sessions[0]), d.tally(shooter: nil))
        var s = Session(code: "S0004", date: day("2026-01-04"), placeID: d.ranges[0].id, gunID: d.guns[0].id, dry: true)
        s.drills = [Drill(rounds: 50, ammoID: d.ammo[0].id)]
        d.sessions.append(s)
        XCTAssertEqual(d.sums(d.guns[0]), before.0)
        XCTAssertEqual(d.left(d.ammo[0]), before.1)
        XCTAssertEqual(d.passShare(d.sessions[0]), before.2)
        XCTAssertEqual(d.passShare(d.sessions[3]), 0)
        XCTAssertEqual(d.tally(shooter: nil), before.3)
        XCTAssertEqual(d.cost(d.sessions[3]), 0)
    }

    func testStockWarnsOnlyWhenAsked() {
        var d = sample()
        d.ammo.append(Ammo(code: "N0002", maker: "Special", caliber: "9x19", count: 50))
        XCTAssertTrue(d.lowStock.isEmpty)
        d.limits[d.ammo[0].kind] = 200 // both lots of the same kind together: 0 + 10
        XCTAssertEqual(d.lowStock.map(\.left), [10])
        d.limits[d.ammo[2].kind] = 50
        XCTAssertEqual(d.lowStock.count, 1, "exactly at the limit is enough")
    }

    func testExpiries() {
        var d = sample()
        d.papers = [Paper(name: "Zbrojní oprávnění", until: day("2026-03-01"), days: 60)]
        d.ranges[0].to = day("2026-01-10")
        XCTAssertEqual(d.expiring(on: day("2025-12-01")).count, 0)
        XCTAssertEqual(d.expiring(on: day("2026-01-01")).map(\.daysLeft), [9, 59])
        XCTAssertEqual(d.expiring(on: day("2026-02-01")).map(\.paper.name), ["Zbrojní oprávnění"])
        XCTAssertEqual(d.expiring(on: day("2026-03-05")).map(\.daysLeft), [-4])
    }

    func testJamsAndShotsByGun() {
        var d = sample()
        let target = Target.catalogue[0]
        d.targets = [target]
        d.guns.append(Gun(code: "G2"))
        d.sessions[0].drills[0].jams = [.feed, .feed, .misfire]
        d.sessions[0].drills[1].gunID = d.guns[1].id
        d.sessions[0].drills[1].jams = [.eject]
        d.sessions[1].drills[0].targetID = target.id
        d.sessions[1].drills[0].shots = [Shot(zone: 10, x: 0.5, y: 0.5), Shot(zone: 9)]
        XCTAssertEqual(Jam.text(d.jams(gun: d.guns[0].id)), "2× FTF, 1× selhač")
        XCTAssertEqual(d.jams(gun: d.guns[1].id), [.eject])
        XCTAssertEqual(d.jams(lot: d.ammo[0].id).count, 4)
        XCTAssertEqual(d.shots(on: target.id).count, 1)
        XCTAssertEqual(d.shots(on: target.id, gun: d.guns[1].id).count, 0)
        XCTAssertEqual(d.shots(on: target.id, since: day("2026-01-03")).count, 0)
        XCTAssertEqual(d.tally(gun: d.guns[1].id, mine: false).rounds, 30)
        XCTAssertEqual(d.tally(gun: d.guns[1].id, mine: true).rounds, 0)
        XCTAssertEqual(d.tally(shooter: d.shooters[0].id).rounds, 90)
    }

    func testHoleSize() {
        for (caliber, size) in [("9x19", 9.0), (".223", 5.66), ("223", 5.66), ("7,62x39", 7.62), (".22 LR", 5.59), ("", 9), (".45 ACP", 11.43), ("5.56x45", 5.56), ("22 LR", 5.59)] {
            XCTAssertEqual(Gun(caliber: caliber).holeMM, size, accuracy: 0.01, caliber)
        }
    }

    /// The first version's file. Later versions must still read it.
    func testReadsOldDiary() throws {
        let old = #"{"ammo":[],"gear":[],"guns":[],"limits":{},"papers":[],"ranges":[],"sessions":[{"code":"S0001","date":"2026-01-01T12:00:00Z","drills":[{"diagnosis":"","distance":"5","id":"00000000-0000-0000-0000-000000000002","jams":["FTF"],"name":"A","notes":"","photos":[],"rounds":1,"shots":[{"x":0.5,"y":0.5,"zone":10}]}],"dry":false,"goal":"","id":"00000000-0000-0000-0000-000000000001","improve":"","light":"","malfunctions":"","mistakes":[],"next":"","notes":"","photos":[],"wind":"","worked":""}],"shooters":[],"targets":[],"upkeep":[],"version":1}"#
        XCTAssertEqual(try Backup.decoder.decode(Diary.self, from: Data(old.utf8)).sessions[0].drills[0].points, 10)
    }

    func testEmptyDiary() throws {
        let d = Diary()
        XCTAssertTrue(d.isEmpty)
        XCTAssertNil(d.newSession().gunID)
        XCTAssertEqual(d.spending.total, 0)
        XCTAssertTrue(try Excel.read(Excel.write(d)).diary.sessions.isEmpty)
    }

    func testNumbers() {
        XCTAssertEqual(Num.parse("1 234,5"), 1234.5)
        XCTAssertNil(Num.parse("-"))
        XCTAssertNil(Num.parse("50 - 15"))
        XCTAssertEqual(Num.text(28204, digits: 0), "28\u{a0}204")
        XCTAssertEqual(Num.text(8.276, digits: 2), "8,28")
        XCTAssertEqual(Num.text(9, digits: 2, always: true), "9,00")
        XCTAssertEqual(Num.text(1_000_005), "1\u{a0}000\u{a0}005")
    }

    // MARK: Files

    func testZip() throws {
        let long = Data(String(repeating: "terč ", count: 5000).utf8)
        XCTAssertEqual(try Zip.read(Zip.write([("a/ř.txt", long), ("b", Data())])), ["a/ř.txt": long, "b": Data()])
        XCTAssertThrowsError(try Zip.read(Data("not a zip at all, just some text".utf8)))
        XCTAssertEqual(Zip.crc(Data("123456789".utf8)), 0xCBF43926)
    }

    func testExcelThereAndBack() throws {
        var d = sample()
        d.targets = [Target.catalogue[0]]
        d.targets[0].code = "T01"
        d.sessions[0].drills[0].targetID = d.targets[0].id
        d.sessions[0].goal = "Rychlost & <přesnost>"
        d.sessions[0].drift = .downLeft
        d.sessions[1].dry = true
        d.sessions[0].drills[0].jams = [.feed, .misfire]
        d.limits[d.ammo[0].kind] = 200
        d.papers = [Paper(name: "Prohlídka", until: day("2027-05-01"), days: 30)]
        d.sessions[0].drills[1].distance = "50 - 15"
        let back = try Excel.read(Excel.write(d))
        XCTAssertEqual(back.remarks, [])
        XCTAssertEqual(back.diary.sessions.map(\.code), ["S0001", "S0002", "S0003"])
        XCTAssertEqual(back.diary.sessions[0].goal, "Rychlost & <přesnost>")
        XCTAssertEqual(back.diary.sessions[0].date, d.sessions[0].date)
        XCTAssertEqual(back.diary.sessions[0].drift, .downLeft)
        XCTAssertEqual(back.diary.sessions[0].drills[1].distance, "50 - 15")
        XCTAssertEqual(back.diary.sessions.map(\.dry), [false, true, false])
        XCTAssertEqual(back.diary.sessions[0].drills[0].jams, [.feed, .misfire])
        XCTAssertEqual(back.diary.limits, d.limits)
        XCTAssertEqual(back.diary.papers.map(\.until), d.papers.map(\.until))
        XCTAssertEqual(back.diary.targets[0].picture, .prone)
        XCTAssertEqual(back.diary.ammo.map { back.diary.left($0) }, [20, 10])
        XCTAssertEqual(back.diary.sums(back.diary.guns[0]), d.sums(d.guns[0]))
        XCTAssertEqual(back.diary.spending, d.spending)
        XCTAssertThrowsError(try Excel.read(Data("abc".utf8)))
        XCTAssertThrowsError(try Excel.read(Workbook.write([Sheet(name: "Jiný", rows: [])])))
    }

    func testBackup() throws {
        let d = sample(), photo = Data([1, 2, 3])
        let back = try Backup.read(Backup.write(d, photos: [("a.jpg", photo)]))
        XCTAssertEqual(back.diary, d)
        XCTAssertEqual(back.photos.map(\.name), ["a.jpg"])
        let bad = Zip.write([("diary.json", try Backup.encoder.encode(d)), ("photos/../../x", photo)])
        XCTAssertTrue(try Backup.read(bad).photos.isEmpty)
    }

    /// Run with DIARY=/path/file.xlsx to check a real workbook. It is never part of the project.
    func testRealWorkbook() throws {
        guard let path = ProcessInfo.processInfo.environment["DIARY"] else { throw XCTSkip("no workbook given") }
        let result = try Excel.read(Data(contentsOf: URL(fileURLWithPath: path))), d = result.diary
        print("counts", d.sessions.count, d.sessions.flatMap(\.drills).count, d.guns.count, d.ammo.count, d.upkeep.count, d.gear.count, d.ranges.count, d.shooters.count, d.targets.count)
        result.remarks.forEach { print("remark", $0) }
        for g in d.guns { print(g.name, d.sums(g)) }
        print("stock", d.stock, d.ammo.map { "\($0.code) \(d.left($0))" })
        print("spent", d.spending, d.spending.total)
        for a in d.averages(mine: true) { print(a.distance, a.tally.average ?? 0, a.tally.scored) }
        for s in d.sessions { print(s.code, Workbook.number(of: s.date), d.cost(s), d.tally(s, mine: true)) }
        print("targets", d.targets.map { "\($0.code) \($0.picture) \($0.zones)" })
        let out = Excel.write(d)
        try out.write(to: URL(fileURLWithPath: "/tmp/export.xlsx"))
        let again = try Excel.read(out).diary
        XCTAssertEqual(again.spending, d.spending)
        XCTAssertEqual(again.sessions.map { again.tally($0, mine: true) }, d.sessions.map { d.tally($0, mine: true) })
    }
}

final class AmmoChoiceTests: XCTestCase {
    func testCalibers() {
        XCTAssertTrue(Caliber.fits("223", ".223 Rem"))
        XCTAssertTrue(Caliber.fits("9x19", "9 x 19 Luger"))
        XCTAssertTrue(Caliber.fits("7,62x39", "7.62x39"))
        XCTAssertTrue(Caliber.fits("", "9x19"))
        XCTAssertTrue(Caliber.fits("223", "5.56x45"))
        XCTAssertTrue(Caliber.fits("5,56 x 45 NATO", ".223 Remington"))
        XCTAssertTrue(Caliber.fits("9 mm Luger", "9x19"))
        XCTAssertFalse(Caliber.fits("9x18", "9x19"))
        XCTAssertFalse(Caliber.fits("7.62x39", ".308 Win"))
        XCTAssertFalse(Caliber.fits("9 mm Browning", "9x19"))
        XCTAssertFalse(Caliber.fits(".22 WMR", ".22 LR"))
        XCTAssertFalse(Caliber.fits("22", "223"))
        XCTAssertFalse(Caliber.fits("9x19", ".223"))
    }

    func testCatalogue() {
        XCTAssertEqual(Set(Caliber.all.map(\.name)).count, Caliber.all.count)
        // every name means its own caliber
        for caliber in Caliber.all { for name in [caliber.name] + caliber.others { XCTAssertEqual(Caliber.known(name)?.name, caliber.name, name) } }
        XCTAssertNil(Caliber.known("6 ARC"))
        XCTAssertTrue(Caliber.fits("6 ARC", "6 ARC"))
        XCTAssertEqual(Caliber.choices(for: Gun(caliber: "223")), [".223 Rem", "5,56x45"])
        XCTAssertEqual(Caliber.choices(for: Gun(caliber: "6 ARC")), ["6 ARC"])
        XCTAssertEqual(Gun(caliber: "12/70").holeMM, 18.5)
        XCTAssertEqual(Gun(caliber: "5,56x45").holeMM, 5.56, accuracy: 0.01)
        XCTAssertEqual(Caliber.all.filter { $0.matches("luger") }.map(\.name), ["9x19"])
    }

    /// A session with a rifle that has no ammunition in stock: the pistol's is offered too, together with the pistol
    func testAmmoForAnotherGun() {
        var diary = Diary()
        let rifle = Gun(code: "R", caliber: "223"), pistol = Gun(code: "P", caliber: "9x19")
        diary.guns = [rifle, pistol]
        diary.ammo = [Ammo(code: "N1", caliber: "9x19", count: 50), Ammo(code: "N2", caliber: "12/70", count: 10), Ammo(code: "N3", caliber: "9x19", count: 0)]
        XCTAssertTrue(diary.lots(for: rifle.id).isEmpty)
        let others = diary.otherLots(for: rifle.id)
        XCTAssertEqual(others.map(\.gun?.code), ["P", nil])
        XCTAssertEqual(others.map { $0.lots.map(\.code) }, [["N1"], ["N2"]])
        XCTAssertEqual(diary.lots(for: pistol.id).map(\.code), ["N1"])
    }
}
