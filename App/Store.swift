import SwiftUI
import UserNotifications

/// A drill that is being written down. Kept on disk, so nothing is lost when the phone is put away on the range.
struct DrillDraft: Codable, Equatable {
    var sessionID: UUID
    var drill: Drill
    var isNew: Bool
    /// Opened by "Uložit a znovu"; left empty, it just goes away
    var isFollowUp: Bool?
    var hasContent: Bool { !isNew || !drill.shots.isEmpty || drill.typedHits != nil || !drill.photos.isEmpty || !drill.jams.isEmpty }
}

enum Tab: Hashable { case diary, guns, stock, stats, more }
enum Route: Hashable { case session(UUID), drill, review(UUID) }

/// What the user can hide in Více. Hiding never deletes anything.
enum Part: String, CaseIterable, Identifiable {
    case dry, signal, jams, conditions, shooters, ratings, gear, papers, costs, stock, stats
    var id: String { rawValue }
    var name: String {
        switch self {
        case .dry: "Nácvik na sucho"
        case .signal: "Startovní signál"
        case .jams: "Závady zbraní"
        case .conditions: "Podmínky: dráha, světlo, počasí"
        case .shooters: "Další střelci"
        case .ratings: "Hodnocení sezení"
        case .gear: "Příslušenství"
        case .papers: "Doklady a jejich platnost"
        case .costs: "Ceny a náklady"
        case .stock: "Sklad střeliva"
        case .stats: "Statistiky"
        }
    }
}

/// The diary on this device. It is one file; it leaves the device only when the user turns `sync` on.
@MainActor @Observable
final class Store {
    var diary: Diary {
        didSet {
            guard diary != oldValue else { return }
            if !isTaking {
                var new = snapshot
                new.note(from: oldValue, device: device)
                stamps = new.stamps
            }
            save()
            sync.changed()
        }
    }
    /// When each part of the diary was last changed, for `sync`
    @ObservationIgnored private var stamps: [String: Stamp] = [:]
    @ObservationIgnored private var isTaking = false
    @ObservationIgnored let device: String
    @ObservationIgnored private(set) lazy var sync = FolderSync(store: self, defaults: defaults)
    var snapshot: Snapshot { Snapshot(diary: diary, stamps: stamps) }
    /// Goes up when pictures came from another device
    var photosArrived = 0
    var draft: DrillDraft? { didSet { if draft != oldValue { saveDraft() } } }
    var tab = Tab.diary
    var path: [Route] = []
    private(set) var hidden: Set<String> { didSet { defaults.set(hidden.sorted(), forKey: "hidden") } }
    /// Shown to the user in an alert
    var problem: String?
    /// The file could not even be read: do not write over it
    @ObservationIgnored private var isLocked = false
    @ObservationIgnored private var reminders: Task<Void, Never>?
    let folder: URL
    private let remindsUser: Bool
    private let defaults: UserDefaults

    var photoFolder: URL { folder.appending(path: "photos", directoryHint: .isDirectory) }
    private var file: URL { folder.appending(path: "diary.json") }
    private var stampFile: URL { folder.appending(path: "stamps.json") }
    private var draftFile: URL { folder.appending(path: "draft.json") }
    /// The diary as it was before an import, a restore or an erase
    private var beforeFile: URL { folder.appending(path: "before.json") }

    init(folder: URL = .applicationSupportDirectory.appending(path: "Diary", directoryHint: .isDirectory), remindsUser: Bool = true,
         defaults: UserDefaults = .standard, device: String? = nil) {
        self.device = device ?? String((UIDevice.current.identifierForVendor ?? UUID()).uuidString.prefix(8))
        self.folder = folder
        self.remindsUser = remindsUser
        self.defaults = defaults
        hidden = Set(defaults.stringArray(forKey: "hidden") ?? [])
        diary = Diary()
        let files = FileManager.default
        try? files.createDirectory(at: folder.appending(path: "photos"), withIntermediateDirectories: true)
        if files.fileExists(atPath: file.path) {
            do {
                let data = try Data(contentsOf: file)
                do { diary = try Backup.decoder.decode(Diary.self, from: data) } catch {
                    // keep what cannot be understood, and start a new file
                    let aside = folder.appending(path: "diary-\(Int(Date().timeIntervalSince1970)).json")
                    try files.moveItem(at: file, to: aside)
                    problem = "Uložený deník se nepodařilo přečíst. Zůstal v zařízení jako \(aside.lastPathComponent). Obnov deník ze zálohy."
                }
            } catch {
                isLocked = true
                problem = "Deník se teď nedá otevřít a změny se neukládají. Zavři aplikaci a otevři ji znovu. (\(error.localizedDescription))"
            }
        }
        stamps = (try? Data(contentsOf: stampFile)).flatMap { try? Backup.decoder.decode([String: Stamp].self, from: $0) } ?? [:]
        draft = (try? Data(contentsOf: draftFile)).flatMap { try? Backup.decoder.decode(DrillDraft.self, from: $0) }
        if let id = draft?.sessionID, session(id) == nil { draft = nil }
        if problem == nil { removeLoosePhotos() }
    }

    private func save() {
        guard !isLocked else { return }
        do {
            try Backup.encoder.encode(stamps).write(to: stampFile, options: .atomic)
            try Backup.encoder.encode(diary).write(to: file, options: .atomic)
        } catch {
            problem = "Deník se nepodařilo uložit: \(error.localizedDescription)"
        }
        remind()
    }

    private func saveDraft() {
        guard let draft else { try? FileManager.default.removeItem(at: draftFile); return }
        do { try Backup.encoder.encode(draft).write(to: draftFile, options: .atomic) } catch {
            problem = "Rozepsaný drill se nepodařilo uložit: \(error.localizedDescription)"
        }
    }

    func shows(_ part: Part) -> Bool { !hidden.contains(part.rawValue) }

    func show(_ part: Part, _ isOn: Bool) {
        if isOn { hidden.remove(part.rawValue) } else { hidden.insert(part.rawValue) }
        if part == .papers { remind() }
    }

    // MARK: Items

    func put<Item: Identifiable>(_ list: WritableKeyPath<Diary, [Item]>, _ item: Item) {
        if let i = diary[keyPath: list].firstIndex(where: { $0.id == item.id }) { diary[keyPath: list][i] = item } else { diary[keyPath: list].append(item) }
    }

    func remove<Item: Identifiable>(_ list: WritableKeyPath<Diary, [Item]>, _ item: Item) { diary[keyPath: list].removeAll { $0.id == item.id } }

    func session(_ id: UUID) -> Session? { diary.sessions.first { $0.id == id } }

    func binding(_ id: UUID) -> Binding<Session> {
        Binding(get: { self.session(id) ?? Session() }, set: { if self.session(id) != nil { self.put(\.sessions, $0) } })
    }

    func delete(_ session: Session) {
        if draft?.sessionID == session.id { draft = nil }
        path = []
        remove(\.sessions, session)
    }

    /// Removes the shooter with their drills, which would otherwise count as the owner's
    func delete(_ shooter: Shooter) {
        if draft?.drill.shooterID == shooter.id { draft = nil }
        var new = diary
        for i in new.sessions.indices { new.sessions[i].drills.removeAll { $0.shooterID == shooter.id } }
        new.shooters.removeAll { $0.id == shooter.id }
        diary = new
    }

    // MARK: Drills

    /// Opens a drill. One that is already being written is saved first.
    func open(_ drill: Drill, in sessionID: UUID, isNew: Bool) {
        if draft?.drill.id != drill.id { keepDraft(); draft = DrillDraft(sessionID: sessionID, drill: drill, isNew: isNew) }
        if path.last != .drill { path.append(.drill) }
    }

    /// Puts the drill into its session, unless there is nothing in it
    func keepDraft() {
        if let draft, draft.hasContent { commit(draft) }
        draft = nil
    }

    private func commit(_ draft: DrillDraft) {
        guard var session = session(draft.sessionID) else { return }
        if let i = session.drills.firstIndex(where: { $0.id == draft.drill.id }) { session.drills[i] = draft.drill } else { session.drills.append(draft.drill) }
        put(\.sessions, session)
    }

    /// Saves the drill, even an empty one, and starts the same again or goes back
    func finishDraft(again: Bool) {
        guard let done = draft else { return }
        commit(done)
        if again, let session = session(done.sessionID) {
            var next = diary.nextDrill(in: session)
            if let i = session.drills.firstIndex(where: { $0.id == done.drill.id }), i < session.drills.count - 1 {
                next = Drill(name: done.drill.name, distance: done.drill.distance, rounds: done.drill.rounds, gunID: done.drill.gunID,
                             ammoID: done.drill.ammoID, shooterID: done.drill.shooterID, targetID: done.drill.targetID)
            }
            draft = DrillDraft(sessionID: done.sessionID, drill: next, isNew: true, isFollowUp: true)
        } else {
            draft = nil
            if path.last == .drill { path.removeLast() }
        }
    }

    // MARK: Whole diary

    var canGoBack: Bool { FileManager.default.fileExists(atPath: beforeFile.path) }

    /// Replaces everything, keeping the present state for "Vrátit zpět"
    func replace(with new: Diary, photos: [(name: String, data: Data)] = []) throws {
        try keepForReturn()
        for photo in photos { try photo.data.write(to: photoFolder.appending(path: photo.name), options: .atomic) }
        draft = nil
        path = []
        diary = new
    }

    func keepForReturn() throws { try Backup.encoder.encode(diary).write(to: beforeFile, options: .atomic) }

    // MARK: Other devices

    /// Takes in what other devices wrote
    func take(_ others: [Snapshot]) {
        guard !others.isEmpty, !isLocked else { return }
        var new = others.reduce(snapshot) { $0.merged(with: $1) }
        // someone deleted the session that a drill is being written into
        if let id = draft?.sessionID, let open = session(id), !new.diary.sessions.contains(where: { $0.id == id }) {
            let before = new.diary
            new.diary.sessions.append(open)
            new.note(from: before, device: device)
        }
        new.renumber(device: device)
        set(new)
        // an open session or review may be gone
        if path.contains(where: { route in
            switch route { case .session(let id), .review(let id): session(id) == nil; case .drill: draft == nil }
        }) { path = [] }
    }

    /// Uses the diary of the other devices instead of this one
    func adopt(_ other: Snapshot) throws {
        try keepForReturn()
        draft = nil
        path = []
        set(other)
    }

    private func set(_ new: Snapshot) {
        guard new != snapshot else { return }
        isTaking = true
        defer { isTaking = false }
        stamps = new.stamps
        if diary != new.diary { diary = new.diary } else { save() }
    }

    func goBack() throws { try replace(with: Backup.decoder.decode(Diary.self, from: Data(contentsOf: beforeFile))) }

    // MARK: Photos

    func url(_ photo: String) -> URL { photoFolder.appending(path: photo) }

    /// Saves a smaller copy and returns its name
    func add(_ image: UIImage) -> String? {
        let scale = min(1, 1800 / max(image.size.width, image.size.height, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let name = UUID().uuidString + ".jpg"
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        do { try data.write(to: url(name), options: .atomic); return name } catch {
            problem = "Fotku se nepodařilo uložit: \(error.localizedDescription)"
            return nil
        }
    }

    private static func photos(in diary: Diary) -> [String] {
        diary.sessions.flatMap { $0.photos + $0.drills.flatMap(\.photos) } + diary.targets.compactMap(\.photo)
    }

    var backupPhotos: [String] { Array(Set(Self.photos(in: diary))).sorted() }

    /// Removes photos that nothing shows any more, a day after they were made
    private func removeLoosePhotos() {
        var used = Set(Self.photos(in: diary) + (draft?.drill.photos ?? []))
        if canGoBack {
            guard let before = (try? Data(contentsOf: beforeFile)).flatMap({ try? Backup.decoder.decode(Diary.self, from: $0) }) else { return }
            used.formUnion(Self.photos(in: before))
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: photoFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where !used.contains(file.lastPathComponent) {
            let changed = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            if changed < Date(timeIntervalSinceNow: -86400) { try? FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: Reminders

    /// Asked for only when the user writes down something that runs out
    func allowReminders() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            remind()
        }
    }

    /// One notification at 9:00 on the day when it is time to renew
    func remind() {
        guard remindsUser else { return }
        reminders?.cancel()
        let papers = shows(.papers) ? diary.expiries : []
        reminders = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("paper-") }
            guard !Task.isCancelled else { return }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for paper in papers {
                guard let day = Calendar.current.date(byAdding: .day, value: -paper.days, to: paper.until),
                      let time = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: day), time > Date() else { continue }
                let content = UNMutableNotificationContent()
                content.title = paper.name
                content.body = "Platí do \(Dates.short(paper.until))."
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: time)
                try? await center.add(UNNotificationRequest(identifier: "paper-\(paper.id)", content: content,
                                                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
            }
        }
    }
}
