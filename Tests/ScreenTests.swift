import AVFoundation
import SwiftUI
import XCTest
@testable import ShootingDiary

@MainActor final class StoreTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws { folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func store() throws -> Store { Store(folder: folder, remindsUser: false, defaults: try XCTUnwrap(UserDefaults(suiteName: folder.lastPathComponent))) }

    func testStartsEmptyAndRemembers() throws {
        let first = try store()
        XCTAssertTrue(first.diary.isEmpty)
        // the file keeps whole seconds
        let session = first.diary.newSession(on: Date(timeIntervalSince1970: 1_800_000_000))
        first.put(\.sessions, session)
        first.open(Drill(rounds: 2), in: session.id, isNew: true)
        first.draft?.drill.shots = [Shot(zone: 9)]
        // the app is closed in the middle of a drill
        let second = try store()
        XCTAssertEqual(second.diary, first.diary)
        XCTAssertEqual(second.draft?.drill.shots.count, 1)
        second.finishDraft(again: true)
        XCTAssertEqual(second.session(session.id)?.drills.count, 1)
        XCTAssertEqual(second.draft?.drill.shots, [])
        XCTAssertEqual(second.draft?.isFollowUp, true)
        // nothing was written into the next one, so it leaves no trace
        second.keepDraft()
        XCTAssertEqual(try store().session(session.id)?.drills.count, 1)
    }

    func testOpeningAnotherDrillKeepsTheFirst() throws {
        let store = try store(), session = Session(code: "S0001")
        store.put(\.sessions, session)
        store.open(Drill(name: "A"), in: session.id, isNew: true)
        store.draft?.drill.shots = [Shot(zone: 8)]
        store.open(Drill(name: "B"), in: session.id, isNew: true)
        XCTAssertEqual(store.session(session.id)?.drills.map(\.name), ["A"])
        XCTAssertEqual(store.draft?.drill.name, "B")
    }

    func testBrokenFileIsKept() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not a diary".utf8).write(to: folder.appending(path: "diary.json"))
        let store = try store()
        XCTAssertNotNil(store.problem)
        store.put(\.guns, Gun(code: "G"))
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("diary-") }
        XCTAssertEqual(kept.count, 1)
        XCTAssertEqual(try String(contentsOf: folder.appending(path: kept[0]), encoding: .utf8), "not a diary")
    }

    func testReplaceAndGoBack() throws {
        let store = try store()
        store.put(\.guns, Gun(code: "OLD"))
        var new = Diary()
        new.guns = [Gun(code: "NEW")]
        try store.replace(with: new, photos: [("a.jpg", Data([1]))])
        XCTAssertEqual(store.diary.guns.map(\.code), ["NEW"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.url("a.jpg").path))
        try store.goBack()
        XCTAssertEqual(store.diary.guns.map(\.code), ["OLD"])
        try store.goBack()
        XCTAssertEqual(store.diary.guns.map(\.code), ["NEW"])
    }

    func testHidingAndDeletingShooter() throws {
        let store = try store(), person = Shooter(name: "X")
        store.show(.dry, false)
        XCTAssertFalse(try self.store().shows(.dry))
        store.put(\.shooters, person)
        store.put(\.sessions, Session(code: "S0001", drills: [Drill(shooterID: person.id), Drill()]))
        store.delete(person)
        XCTAssertEqual(store.diary.sessions[0].drills.count, 1)
        XCTAssertTrue(store.diary.shooters.isEmpty)
    }

    func testPhotoIsMadeSmaller() throws {
        let store = try store(), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3600, height: 1800), format: format).image { $0.fill(CGRect(x: 0, y: 0, width: 10, height: 10)) }
        let saved = try XCTUnwrap(UIImage(contentsOfFile: store.url(try XCTUnwrap(store.add(big))).path))
        XCTAssertEqual(saved.size, CGSize(width: 1800, height: 900))
    }

    func testSignalLastsAsLongAsTheLimit() throws {
        XCTAssertEqual(try AVAudioPlayer(data: Beep.sound(limit: 3)).duration, 3.35, accuracy: 0.01)
        XCTAssertEqual(try AVAudioPlayer(data: Beep.sound(limit: 0)).duration, 0.35, accuracy: 0.01)
    }

    func testFontsAreInTheApp() {
        for name in ["Barlow-Medium", "Barlow-SemiBold", "Barlow-Bold", "BarlowSemiCondensed-SemiBold"] { XCTAssertNotNil(UIFont(name: name, size: 12), name) }
    }
}

/// Draws the screens with made-up data, to be looked at by a person. Fails only if one cannot be drawn.
@MainActor final class ScreenTests: XCTestCase {
    /// iPhone SE, 39 points taller because the test phone has a higher status bar
    private let small = CGSize(width: 375, height: 706), phone = CGSize(width: 402, height: 874)

    private func store(_ diary: Diary = Diary(), _ tab: ShootingDiary.Tab = .diary) throws -> Store {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let store = Store(folder: folder, remindsUser: false, defaults: try XCTUnwrap(UserDefaults(suiteName: folder.lastPathComponent)))
        store.diary = diary
        store.tab = tab
        return store
    }

    private func sample() -> Diary {
        var d = Diary()
        let day = { (back: Int) in Calendar.current.date(byAdding: .day, value: -back, to: Date())! }
        d.guns = [Gun(code: "P1", maker: "Vzor", model: "Pistole 1", caliber: "9x19", serial: "000000", year: 2025, price: 15000, cleaningInterval: 60),
                  Gun(code: "K1", maker: "Vzor", model: "Karabina", caliber: ".223", year: 2026, price: 30000, cleaningInterval: 500)]
        d.ammo = [Ammo(code: "N0001", bought: day(90), maker: "Cvičné", caliber: "9x19", grains: 124, lot: "123", count: 500, price: 2500),
                  Ammo(code: "N0002", bought: day(60), maker: "Speciální", caliber: "9x19", grains: 100, count: 50, price: 1100),
                  Ammo(code: "N0003", bought: day(50), maker: "Vystřílené", caliber: "9x19", grains: 115, count: 5, price: 30)]
        d.limits[d.ammo[0].kind] = 450
        d.ranges = [Place(name: "Střelnice A", passPrice: 3000, to: day(-20)), Place(name: "Střelnice B")]
        d.papers = [Paper(name: "Zbrojní oprávnění", until: day(-300), days: 60)]
        d.shooters = [Shooter(name: "Host")]
        d.targets = [Target.catalogue[0], Target.catalogue[2]]
        d.targets[0].code = "T01"; d.targets[1].code = "T02"
        d.gear = [Gear(code: "P0001", kind: "pouzdro", maker: "Vzor", model: "Pouzdro", gunID: d.guns[0].id, price: 900), Gear(code: "P0002", kind: "brýle", model: "Brýle", price: 500)]
        d.upkeep = [Upkeep(gunID: d.guns[0].id, date: day(40), what: "Čištění s olejem")]
        for (i, back) in [45, 20, 6, 2].enumerated() {
            var s = Session(code: "S000\(i + 1)", date: day(back), placeID: d.ranges[i % 2].id, gunID: d.guns[0].id, goal: "Přesnost obouruč")
            s.focus = 4; s.fitness = 3; s.satisfaction = 4; s.worked = "Pomalé mačkání spouště"
            if i < 3 {
                for k in 0..<4 {
                    let shots = (0..<5).map { n -> Shot in
                        let x = 0.47 + Double((n * 7 + k * 3 + i) % 11 - 5) * 0.022, y = 0.52 + Double((n * 5 + k * 7 + i) % 9 - 4) * 0.03
                        return Shot(zone: d.targets[0].zone(x: x, y: y), x: x, y: y)
                    }
                    s.drills.append(Drill(name: "Dvojice", distance: ["5", "10", "15", "25"][k], rounds: 5, ammoID: d.ammo[0].id, targetID: d.targets[0].id, shots: shots, jams: k == 1 ? [.feed] : []))
                }
                s.drills.append(Drill(name: "Rychlostní", distance: "7", rounds: 10, typedHits: 9, ammoID: d.ammo[0].id, shooterID: i == 1 ? d.shooters[0].id : nil))
            }
            d.sessions.append(s)
        }
        return d
    }

    private func draw(_ name: String, _ view: some View, _ store: Store, _ size: CGSize? = nil, light: Bool = false) async throws {
        styleBars()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size ?? phone)
        window.overrideUserInterfaceStyle = light ? .light : .dark
        window.rootViewController = UIHostingController(rootView: view.environment(store).environment(\.locale, Dates.czech).tint(Color.link))
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1.2))
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        // the simulator shares the Mac's disk
        try FileManager.default.createDirectory(atPath: "/tmp/shots", withIntermediateDirectories: true)
        try XCTUnwrap(image.pngData()).write(to: URL(fileURLWithPath: "/tmp/shots/\(name).png"))
    }

    func testDrawEmpty() async throws {
        for (tab, name) in [(ShootingDiary.Tab.diary, "home"), (.guns, "guns"), (.stock, "stock"), (.stats, "stats"), (.more, "more")] {
            try await draw("empty-\(name)", RootView(), try store(Diary(), tab), small)
        }
        let store = try store()
        try await draw("empty-new", SessionEditor(session: store.diary.newSession(), isNew: true), store)
        try await draw("empty-targets", TargetPicker { _ in }, store)
    }

    func testDrawFull() async throws {
        for (tab, name) in [(ShootingDiary.Tab.diary, "home"), (.guns, "guns"), (.stock, "stock"), (.stats, "stats")] {
            try await draw("full-\(name)", RootView(), try store(sample(), tab))
        }
        let store = try store(sample())
        try await draw("full-new", SessionEditor(session: store.diary.newSession(), isNew: true), store)
        try await draw("full-session", NavigationStack { SessionView(id: store.diary.sessions[2].id) }, store)
        try await draw("full-review", NavigationStack { ReviewView(id: store.diary.sessions[2].id) }, store)
        try await draw("full-gun", NavigationStack { GunView(id: store.diary.guns[0].id) }, store)
        try await draw("full-shots", NavigationStack { ShotsView() }, store)
        try await draw("full-caliber", NavigationStack { CaliberPicker(text: .constant("9x19")) }, store)
        try await draw("full-caliber-ammo", NavigationStack { CaliberPicker(text: .constant("9x19"), isAmmo: true) }, store)
        try await draw("full-ammo", AmmoEditor(lot: store.diary.ammo[0]), store)
        try await draw("full-target", TargetEditor(target: store.diary.targets[0]), store)
        try await draw("full-signal", SignalView { _ in }, store)
        try await draw("full-parts", NavigationStack { PartsView() }, store)
        try await draw("full-data", NavigationStack { DataView() }, store)
        try await draw("full-sync", NavigationStack { SyncView() }, store)
        try await draw("light-home", RootView(), store, light: true)
    }

    func testDrawDrill() async throws {
        let store = try store(sample()), session = store.diary.sessions[2]
        store.open(session.drills[1], in: session.id, isNew: false)
        store.path = []
        try await draw("drill", NavigationStack { DrillView() }, store)
        let aim = Aim()
        aim.spot = Aim.Spot(shot: Shot(zone: 8), x: 0.3, y: 0.62, board: CGSize(width: 240, height: 240))
        try await draw("drill-aim", NavigationStack { DrillView(aim: aim) }, store)
        try await draw("drill-small", NavigationStack { DrillView() }, store, small)
        try await draw("drill-note", DrillNote(text: .constant("Bez kolimátoru")), store)
        try await draw("drill-details", DrillDetails(drill: .constant(session.drills[1]), session: session), store)
        store.draft?.drill.targetID = store.diary.targets[1].id
        try await draw("drill-light", NavigationStack { DrillView() }, store, light: true)
        UserDefaults.standard.set(true, forKey: "zonesOnly")
        defer { UserDefaults.standard.removeObject(forKey: "zonesOnly") }
        try await draw("drill-zones", NavigationStack { DrillView() }, store)
    }

    /// An iPad with a home button, both ways up. Runs only on an iPad.
    func testDrawPad() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        let wide = CGSize(width: 1024, height: 768), tall = CGSize(width: 768, height: 1024)
        for (tab, name) in [(ShootingDiary.Tab.diary, "home"), (.guns, "guns"), (.stock, "stock"), (.stats, "stats"), (.more, "more")] {
            try await draw("pad-\(name)", RootView(), try store(sample(), tab), wide)
        }
        try await draw("pad-home-tall", RootView(), try store(sample()), tall)
        let store = try store(sample()), session = store.diary.sessions[2]
        store.path = [.session(session.id)]
        try await draw("pad-session", RootView(), store, wide)
        try await draw("pad-session-tall", RootView(), store, tall)
        store.path = [.session(session.id), .review(session.id)]
        try await draw("pad-review", RootView(), store, CGSize(width: 1366, height: 1024))
        store.path = [.session(session.id)]
        store.open(session.drills[1], in: session.id, isNew: false)
        try await draw("pad-drill", RootView(), store, wide)
        try await draw("pad-drill-tall", RootView(), store, tall)
        let aim = Aim()
        aim.spot = Aim.Spot(shot: Shot(zone: 8), x: 0.3, y: 0.62, board: CGSize(width: 610, height: 610))
        try await draw("pad-drill-aim", NavigationStack { DrillView(aim: aim) }, store, wide)
        try await draw("pad-gun", NavigationStack { GunView(id: store.diary.guns[0].id) }, store, wide)
        try await draw("pad-shots", NavigationStack { ShotsView() }, store, wide)
        try await draw("pad-targets", NavigationStack { TargetGallery() }, store, wide, light: true)
        UserDefaults.standard.set(true, forKey: "zonesOnly")
        defer { UserDefaults.standard.removeObject(forKey: "zonesOnly") }
        try await draw("pad-zones", RootView(), store, wide)
    }

    func testDrawPhotoTarget() async throws {
        let store = try store(sample())
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 800)).image { context in
            UIColor.lightGray.setFill(); context.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
            UIColor.black.setFill(); context.cgContext.fillEllipse(in: CGRect(x: 100, y: 200, width: 400, height: 400))
        }
        let target = Target(code: "T03", name: "Z fotky", picture: .photo, photo: store.add(picture), aspect: 4 / 3, radius: 0.333, widthMM: 300)
        try await draw("photo-target", TargetEditor(target: target), store)
    }
}
