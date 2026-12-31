import SwiftUI

/// Keeps the diary the same on more devices through a folder that all of them can see, usually on iCloud Drive.
/// Each device writes only its own file there and reads the files of the others.
@MainActor @Observable
final class FolderSync {
    enum Status: Equatable { case off, working, done(Date), waiting, failed(String) }
    private(set) var status = Status.off
    private(set) var folderName: String?
    /// The folder already has a diary, and this device has one too: the user decides
    private(set) var found: Snapshot?
    var isOn: Bool { folderName != nil }

    @ObservationIgnored private unowned let store: Store
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var pass: Task<Void, Never>?
    @ObservationIgnored private var again = false
    @ObservationIgnored private var delay: Task<Void, Never>?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var written: Snapshot?
    /// The files of the others that have been taken in, by the time of their last change
    @ObservationIgnored private var seen: [String: Date] = [:]

    init(store: Store, defaults: UserDefaults) {
        self.store = store
        self.defaults = defaults
        if let bookmark = defaults.data(forKey: "syncFolder") {
            folderName = Self.open(bookmark)?.lastPathComponent ?? "?"
            status = .waiting
        }
    }

    private static func open(_ bookmark: Data) -> URL? {
        var isStale = false
        return try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale)
    }

    // MARK: On and off

    func turnOn(_ folder: URL) async {
        turnOff()
        let isAllowed = folder.startAccessingSecurityScopedResource()
        defer { if isAllowed { folder.stopAccessingSecurityScopedResource() } }
        do {
            let bookmark = try folder.bookmarkData()
            status = .working
            let device = store.device
            let others = try await Task.detached { try SharedFolder.others(in: folder, than: device, seen: [:]) }.value
            defaults.set(bookmark, forKey: "syncFolder")
            folderName = folder.lastPathComponent
            let theirs = others.snapshots.reduce(Snapshot()) { $0.merged(with: $1) }
            // a file that is still on its way has to be seen before anything is decided
            if !store.diary.isEmpty, !theirs.diary.isEmpty || others.isWaiting {
                if others.isWaiting { turnOff(); status = .failed("iCloud složku ještě stahuje. Zkus to za chvíli znovu."); return }
                found = theirs
                return
            }
            await sync()
        } catch { turnOff(); status = .failed(error.localizedDescription) }
    }

    /// The answer about `found`
    func join(keepingMine: Bool) async {
        guard let theirs = found else { return }
        do {
            if keepingMine { try store.keepForReturn(); store.take([theirs]) } else { try store.adopt(theirs) }
            found = nil
            await sync()
        } catch { turnOff(); store.problem = error.localizedDescription }
    }

    /// The diary stays on this device and the files stay in the folder
    func turnOff() {
        pass?.cancel(); delay?.cancel()
        found = nil; written = nil; seen = [:]; folderName = nil; status = .off
        defaults.removeObject(forKey: "syncFolder")
    }

    // MARK: Work

    /// Something was written into the diary
    func changed() {
        guard isOn else { return }
        delay?.cancel()
        delay = Task { [weak self] in try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { await self?.sync() } }
    }

    func follow(_ phase: ScenePhase) {
        clock?.cancel()
        guard isOn else { return }
        if phase == .active {
            clock = Task { [weak self] in while !Task.isCancelled { await self?.sync(); try? await Task.sleep(for: .seconds(10)) } }
        } else if phase == .background {
            // a moment more to write down the last change
            let app = UIApplication.shared
            var id = UIBackgroundTaskIdentifier.invalid
            id = app.beginBackgroundTask { app.endBackgroundTask(id) }
            Task { await sync(); app.endBackgroundTask(id) }
        }
    }

    /// Reads the others, then writes this one. Only one pass runs at a time.
    func sync() async {
        guard isOn, found == nil else { return }
        if let pass { again = true; await pass.value; return }
        let new = Task { repeat { again = false; await once() } while again && !Task.isCancelled }
        pass = new
        await new.value
        pass = nil
    }

    private func once() async {
        guard let bookmark = defaults.data(forKey: "syncFolder"), let folder = Self.open(bookmark) else {
            status = .failed("Složka není dostupná. Vyber ji znovu."); return
        }
        let isAllowed = folder.startAccessingSecurityScopedResource()
        defer { if isAllowed { folder.stopAccessingSecurityScopedResource() } }
        if case .done = status {} else { status = .working }
        do {
            let device = store.device, seen = seen, photoFolder = store.photoFolder
            let others = try await Task.detached { try SharedFolder.others(in: folder, than: device, seen: seen) }.value
            guard isOn, !Task.isCancelled else { return }
            store.take(others.snapshots)
            self.seen.merge(others.dates) { $1 }

            let mine = store.snapshot, isNew = mine != written, names = store.backupPhotos
            let result = try await Task.detached {
                // pictures first, so that nobody reads about one that is not there yet
                let pictures = try SharedFolder.exchange(names, between: photoFolder, and: folder)
                if isNew { try SharedFolder.write(Backup.encoder.encode(mine), to: folder.appending(path: SharedFolder.file(of: device))) }
                return pictures
            }.value
            guard isOn, !Task.isCancelled else { return }
            written = mine
            if result.arrived { store.photosArrived += 1 }
            status = others.isWaiting || result.isWaiting ? .waiting : .done(Date())
        } catch { if isOn, !Task.isCancelled { status = .failed(error.localizedDescription) } }
    }
}

/// Files in the shared folder. Everything here may take long and runs off the main thread.
enum SharedFolder {
    static let photos = "Fotky"
    static func file(of device: String) -> String { "Soustrel-\(device).json" }

    struct Others: Sendable { var snapshots: [Snapshot] = [], dates: [String: Date] = [:], isWaiting = false }

    /// What the other devices wrote since the dates in `seen`
    static func others(in folder: URL, than device: String, seen: [String: Date]) throws -> Others {
        var others = Others()
        for name in try names(in: folder) where name.hasPrefix("Soustrel-") && name.hasSuffix(".json") && name != file(of: device) {
            let url = folder.appending(path: name)
            guard isHere(url) else { others.isWaiting = true; continue }
            let date = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate]) as? Date ?? .distantPast
            if seen[name] == date { continue }
            others.snapshots.append(try Backup.decoder.decode(Snapshot.self, from: read(url)))
            others.dates[name] = date
        }
        return others
    }

    /// Copies pictures that are only on one side. They never change once they are made.
    static func exchange(_ wanted: [String], between mine: URL, and folder: URL) throws -> (arrived: Bool, isWaiting: Bool) {
        guard !wanted.isEmpty else { return (false, false) }
        let files = FileManager.default, shared = folder.appending(path: photos, directoryHint: .isDirectory)
        try files.createDirectory(at: shared, withIntermediateDirectories: true)
        let there = try names(in: shared)
        var arrived = false, isWaiting = false
        for name in wanted where !name.contains("/") && !name.hasPrefix(".") {
            let here = mine.appending(path: name), far = shared.appending(path: name)
            if files.fileExists(atPath: here.path) {
                if !there.contains(name) { try write(Data(contentsOf: here), to: far) }
            } else if there.contains(name), isHere(far) {
                try read(far).write(to: here, options: .atomic)
                arrived = true
            } else { isWaiting = true }
        }
        return (arrived, isWaiting)
    }

    /// A file that is still only on iCloud can be listed as ".name.icloud"
    private static func names(in folder: URL) throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: folder.path).map { name in
            name.hasPrefix(".") && name.hasSuffix(".icloud") ? String(name.dropFirst().dropLast(7)) : name
        })
    }

    /// Asks iCloud for a newer version, and says whether there is at least some version to read now
    private static func isHere(_ url: URL) -> Bool {
        let status = (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]))?.ubiquitousItemDownloadingStatus
        guard let status else {
            if FileManager.default.fileExists(atPath: url.path) { return true }
            try? FileManager.default.startDownloadingUbiquitousItem(at: url)
            return false
        }
        if status != .current { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        return status != .notDownloaded
    }

    private static func read(_ url: URL) throws -> Data {
        var problem: NSError?, result: Swift.Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &problem) { url in result = Swift.Result { try Data(contentsOf: url) } }
        if let problem { throw problem }
        return try result?.get() ?? Data()
    }

    static func write(_ data: Data, to url: URL) throws {
        var problem: NSError?, failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &problem) { url in
            do { try data.write(to: url, options: .atomic) } catch { failure = error }
        }
        if let problem { throw problem }
        if let failure { throw failure }
    }
}

struct SyncView: View {
    @Environment(Store.self) private var store
    @State private var isPicking = false

    var body: some View {
        let sync = store.sync
        Page {
            Card(spacing: 12) {
                Text("iPhone a iPad, jeden deník").font(.text(20, .bold))
                Text("Vyber na obou zařízeních stejnou složku na iCloud Drive. Aplikace do ní změny sama ukládá a sama si z ní bere, co přibylo jinde. Bez signálu píšeš normálně dál a změny se přenesou později.").foregroundStyle(Color.dim)
                if let name = sync.folderName {
                    Line()
                    Fact("Složka", name)
                    Line()
                    Fact("Stav", text(sync.status), color(sync.status))
                    Button("Synchronizovat teď") { Task { await sync.sync() } }.buttonStyle(Second())
                    Button("Vypnout synchronizaci") { sync.turnOff() }.buttonStyle(Second(color: .bad))
                } else {
                    if case .failed(let problem) = sync.status { Text(problem).foregroundStyle(Color.bad) }
                    Button("Vybrat složku") { isPicking = true }.buttonStyle(Main()).disabled(sync.status == .working)
                }
            }
            Text(sync.isOn ? "Po vypnutí deník v zařízení zůstane, jen se přestane přenášet. Soubory ve složce můžeš potom smazat."
                 : "Deník z Excelu načti jen na jednom zařízení, na druhé se přenese. Ve výběru si můžeš založit novou složku, třeba Soustřel.")
                .font(.text(14)).foregroundStyle(Color.dim).padding(.horizontal, 4)
        }
        .navigationTitle("Synchronizace").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): Task { await sync.turnOn(folder); sync.follow(.active) }
            case .failure(let error): store.problem = error.localizedDescription
            }
        }
        .alert("Ve složce už deník je", isPresented: Binding(get: { sync.found != nil }, set: { _ in })) {
            Button("Použít deník ze složky") { Task { await sync.join(keepingMine: false) } }
            Button("Spojit oba deníky") { Task { await sync.join(keepingMine: true) } }
            Button("Zrušit", role: .cancel) { sync.turnOff() }
        } message: {
            Text("Ve složce je \(Num.count(sync.found?.diary.sessions.count ?? 0, "sezení", "sezení", "sezení")), tady \(Num.count(store.diary.sessions.count, "sezení", "sezení", "sezení")). Pokud jsi stejný Excel načetl na obou zařízeních, nespojuj je, všechno by tam bylo dvakrát.")
        }
    }

    private func text(_ status: FolderSync.Status) -> String {
        switch status {
        case .off: "vypnuto"
        case .working: "synchronizuje se"
        case .done(let date): "v pořádku, \(date.formatted(.dateTime.hour().minute().locale(Dates.czech)))"
        case .waiting: "čeká na iCloud"
        case .failed(let problem): problem
        }
    }

    private func color(_ status: FolderSync.Status) -> Color {
        switch status { case .done: .good; case .failed: .bad; case .waiting: .warn; default: .ink }
    }
}
