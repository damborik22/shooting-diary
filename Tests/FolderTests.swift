import SwiftUI
import XCTest
@testable import ShootingDiary

/// Two devices and one folder. Here it is an ordinary folder; iCloud itself cannot be tested in the simulator.
@MainActor final class FolderTests: XCTestCase {
    private var root: URL!
    private var shared: URL { root.appending(path: "shared") }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    private func device(_ name: String) throws -> Store {
        Store(folder: root.appending(path: name), remindsUser: false, defaults: try XCTUnwrap(UserDefaults(suiteName: "\(root.lastPathComponent)-\(name)")), device: name)
    }

    func testTwoDevices() async throws {
        let phone = try device("A"), pad = try device("B")
        var session = Session(code: "S0001", date: Date(timeIntervalSince1970: 1_800_000_000), drills: [Drill(name: "1")])
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { $0.fill(CGRect(x: 0, y: 0, width: 9, height: 9)) }
        let photo = try XCTUnwrap(phone.add(picture))
        session.photos = [photo]
        phone.put(\.sessions, session)
        await phone.sync.turnOn(shared)
        await pad.sync.turnOn(shared)
        XCTAssertEqual(pad.diary, phone.diary)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pad.url(photo).path))

        // both work without seeing each other
        phone.diary.sessions[0].drills.append(Drill(name: "2"))
        pad.diary.sessions[0].worked = "Dech"
        await phone.sync.sync(); await pad.sync.sync(); await phone.sync.sync()
        XCTAssertEqual(pad.diary, phone.diary)
        XCTAssertEqual(phone.diary.sessions[0].drills.count, 2)
        XCTAssertEqual(phone.diary.sessions[0].worked, "Dech")

        // the app starts again and still knows what was deleted, and where the folder is
        pad.delete(pad.diary.sessions[0])
        let again = try device("B")
        XCTAssertTrue(again.sync.isOn)
        await again.sync.sync(); await phone.sync.sync()
        XCTAssertTrue(phone.diary.sessions.isEmpty)
    }

    func testOpenDrillKeepsItsSession() async throws {
        let phone = try device("A"), pad = try device("B")
        phone.put(\.sessions, Session(code: "S0001"))
        await phone.sync.turnOn(shared)
        await pad.sync.turnOn(shared)
        phone.open(Drill(name: "1"), in: phone.diary.sessions[0].id, isNew: true)
        pad.delete(pad.diary.sessions[0])
        await pad.sync.sync(); await phone.sync.sync()
        phone.finishDraft(again: false)
        await phone.sync.sync(); await pad.sync.sync()
        XCTAssertEqual(pad.diary.sessions.first?.drills.map(\.name), ["1"])
    }

    func testBothHaveADiary() async throws {
        let phone = try device("A"), pad = try device("B"), third = try device("C")
        phone.put(\.guns, Gun(code: "A")); pad.put(\.guns, Gun(code: "B")); third.put(\.guns, Gun(code: "C"))
        await phone.sync.turnOn(shared)
        await pad.sync.turnOn(shared)
        XCTAssertNotNil(pad.sync.found)
        XCTAssertEqual(pad.diary.guns.map(\.code), ["B"], "nothing happens before the answer")
        await pad.sync.join(keepingMine: false)
        XCTAssertEqual(pad.diary.guns.map(\.code), ["A"])
        await third.sync.turnOn(shared)
        await third.sync.join(keepingMine: true)
        await phone.sync.sync()
        XCTAssertEqual(Set(phone.diary.guns.map(\.code)), ["A", "C"])
        XCTAssertTrue(pad.canGoBack)
    }

    func testBrokenFileChangesNothing() async throws {
        let phone = try device("A")
        phone.put(\.guns, Gun(code: "A"))
        await phone.sync.turnOn(shared)
        try Data("x".utf8).write(to: shared.appending(path: SharedFolder.file(of: "B")))
        await phone.sync.sync()
        guard case .failed = phone.sync.status else { return XCTFail("the user has to know") }
        XCTAssertEqual(phone.diary.guns.count, 1)
    }
}
