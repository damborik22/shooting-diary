import SwiftUI
import UniformTypeIdentifiers

struct MoreView: View {
    @Environment(Store.self) private var store
    @AppStorage("lock") private var isLockOn = false
    @AppStorage("look") private var look = Look.system

    var body: some View {
        NavigationStack {
            Page {
                Title("Více")
                Heading("Seznamy")
                Card(padding: 2) {
                    link("Střelnice", count(store.diary.ranges.count)) { PlacesView() }; Line()
                    link("Terče", count(store.diary.targets.count)) { TargetGallery().navigationTitle("Terče").navigationBarTitleDisplayMode(.inline) }
                    if store.shows(.shooters) { Line(); link("Střelci", store.diary.shooters.isEmpty ? "jen já" : "já a \(store.diary.shooters.count)") { ShootersView() } }
                    if store.shows(.papers) { Line(); link("Doklady a platnosti", store.diary.papers.first.map { _ in count(store.diary.papers.count) } ?? "zbrojní oprávnění, prohlídka") { PapersView() } }
                }
                Heading("Data")
                Card(padding: 2) {
                    link("Excel a záloha", "načíst, exportovat, zálohovat") { DataView() }; Line()
                    link("Synchronizace", store.sync.isOn ? "zapnutá" : "iPhone a iPad") { SyncView() }
                }
                Heading("Aplikace")
                Card(padding: 6) {
                    Toggle(Lock.name, isOn: Binding(get: { isLockOn }, set: { new in
                        Task { if await Lock.ask(new ? "Zapnout zámek deníku" : "Vypnout zámek deníku") { isLockOn = new } }
                    }))
                    .tint(Color.orange).frame(minHeight: 48)
                    Line()
                    HStack {
                        Text("Vzhled"); Spacer()
                        Picker("Vzhled", selection: $look) { ForEach(Look.allCases, id: \.self) { Text($0.name).tag($0) } }.labelsHidden()
                    }
                    .frame(minHeight: 48)
                    Line()
                    link("Zobrazené části", store.hidden.isEmpty ? "vše" : "\(store.hidden.count) skryto") { PartsView() }
                }
                Text("Soustřel \u{2013} střelecký deník. Verze \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "")). \(store.sync.isOn ? "Deník je v tomto zařízení a ve složce, kterou jsi vybral." : "Deník je jen v tomto zařízení, aplikace nic nikam neposílá.")")
                    .font(.text(14)).foregroundStyle(Color.dim).padding(.horizontal, 4)
            }
            .tabRoot("Více")
        }
    }

    private func count(_ n: Int) -> String { n == 0 ? "zatím žádné" : "\(n)" }

    private func link<Screen: View>(_ title: String, _ text: String, @ViewBuilder to screen: () -> Screen) -> some View {
        NavigationLink(destination: screen()) {
            HStack {
                Text(title).font(.text(17, .semibold))
                Spacer()
                Text(text).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.dim)
            }
            .frame(minHeight: 54).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct PartsView: View {
    @Environment(Store.self) private var store
    var body: some View {
        Page {
            Card(padding: 4) {
                ForEach(Part.allCases) { part in
                    if part != Part.allCases.first { Line() }
                    Toggle(part.name, isOn: Binding(get: { store.shows(part) }, set: { store.show(part, $0) })).tint(Color.orange).frame(minHeight: 50)
                }
            }
            Text("Skrytá část jen zmizí z obrazovek. Zapsané údaje zůstanou a po zapnutí se zase objeví.").font(.text(14)).foregroundStyle(Color.dim).padding(.horizontal, 4)
        }
        .navigationTitle("Zobrazené části").navigationBarTitleDisplayMode(.inline)
    }
}

/// A list whose items open in an editor
private struct ItemList<Item: Identifiable, Sheet: View>: View {
    let title: String, empty: String
    let items: [Item]
    let new: () -> Item
    let line: (Item) -> (String, String)
    @ViewBuilder let editor: (Item) -> Sheet
    @State private var open: Item?

    var body: some View {
        Page {
            if items.isEmpty { Text(empty).foregroundStyle(Color.dim).padding(.horizontal, 4) } else {
                Rows(items: items) { item in
                    let (name, text) = line(item)
                    Button { open = item } label: {
                        VStack(alignment: .leading, spacing: 2) { Text(name).font(.text(17, .semibold)); if !text.isEmpty { Text(text).font(.text(14)).foregroundStyle(Color.dim) } }
                            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Přidat", systemImage: "plus") { open = new() } }
        .sheet(item: $open) { editor($0) }
    }
}

struct PlacesView: View {
    @Environment(Store.self) private var store
    var body: some View {
        ItemList(title: "Střelnice", empty: "Zatím žádná střelnice.", items: store.diary.ranges, new: { Place() }, line: { place in
            let visits = store.diary.visits(place.id)
            let share = store.shows(.costs) ? place.passPrice.map { ", \(Num.crowns($0 / Double(max(1, visits)))) za návštěvu" } ?? "" : ""
            return (place.name, Num.count(visits, "návštěva", "návštěvy", "návštěv") + share + (place.to.map { ", permanentka do \(Dates.short($0))" } ?? ""))
        }) { PlaceEditor(place: $0) }
    }
}

struct PlaceEditor: View {
    @Environment(Store.self) private var store
    let place: Place
    var saved: (Place) -> Void = { _ in }

    var body: some View {
        let isNew = store.diary.place(place.id) == nil, count = store.diary.sessions.filter { $0.placeID == place.id }.count
        Editor(title: isNew ? "Nová střelnice" : "Střelnice", item: place, canSave: { !$0.name.isEmpty }, save: { new in
            store.put(\.ranges, new)
            if new.to != nil { store.allowReminders() }
            saved(new)
        }, delete: isNew ? nil : { store.remove(\.ranges, place) }, warning: count == 0 ? "" : "Je v \(count) sezeních. Zůstanou v deníku, ale bez místa.") { $item in
            Section { TextRow("Název", $item.name); PickRow("Platím", $item.kind, Place.kinds); NumberRow("Cena vstupu", $item.visitPrice, unit: "Kč") }
            Section("Permanentka") {
                NumberRow("Cena", $item.passPrice, unit: "Kč"); DayRow("Platí od", $item.from); DayRow("Platí do", $item.to)
            } footer: { Text("Cena se rozpočítá na všechny návštěvy. Měsíc před koncem přijde připomínka.") }
            Section { NoteRow("Poznámka", $item.notes) }
        }
    }
}

extension Section where Parent == Text, Content: View, Footer == Text {
    init(_ title: String, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Text) {
        self.init(content: content, header: { Text(title) }, footer: footer)
    }
}

struct ShootersView: View {
    @Environment(Store.self) private var store
    var body: some View {
        ItemList(title: "Střelci", empty: "Ty jsi v deníku jako „já“. Sem přidej ty, kdo střílejí s tebou.", items: store.diary.shooters, new: { Shooter() },
                 line: { ($0.name, Num.rounds(store.diary.tally(shooter: $0.id).rounds)) }) { person in
            let isNew = store.diary.shooter(person.id) == nil
            Editor(title: isNew ? "Nový střelec" : "Střelec", item: person, canSave: { !$0.name.isEmpty }, save: { store.put(\.shooters, $0) },
                   delete: isNew ? nil : { store.delete(person) }, warning: "Jeho drilly se smažou také, jinak by se počítaly tobě. Náboje z nich se vrátí do skladu.") { $item in
                Section { TextRow("Jméno", $item.name); PickRow("Typ", $item.kind, ["host", "člen rodiny", "instruktor"]); NoteRow("Poznámka", $item.notes) }
            }
        }
    }
}

struct PapersView: View {
    @Environment(Store.self) private var store
    var body: some View {
        ItemList(title: "Doklady a platnosti", empty: "Přidej zbrojní oprávnění, lékařskou prohlídku nebo cokoliv, co má konec platnosti. Aplikace ti ho včas připomene.",
                 items: store.diary.papers.sorted { $0.until < $1.until }, new: { Paper(name: store.diary.papers.isEmpty ? "Zbrojní oprávnění" : "", until: Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()) },
                 line: { ($0.name, "do \(Dates.short($0.until)), připomene \(Num.count($0.days, "den", "dny", "dní")) předem") }) { paper in
            let isNew = !store.diary.papers.contains { $0.id == paper.id }
            Editor(title: isNew ? "Nový doklad" : "Doklad", item: paper, canSave: { !$0.name.isEmpty }, save: { store.put(\.papers, $0); store.allowReminders() },
                   delete: isNew ? nil : { store.remove(\.papers, paper) }) { $item in
                Section {
                    TextRow("Název", $item.name)
                    DatePicker("Platí do", selection: $item.until, displayedComponents: .date).foregroundStyle(Color.dim)
                    Picker("Připomenout", selection: $item.days) { ForEach([14, 30, 60, 90, 180], id: \.self) { Text(Num.count($0, "den", "dny", "dní") + " předem").tag($0) } }.foregroundStyle(Color.dim)
                    NoteRow("Poznámka", $item.notes)
                }
            }
        }
    }
}

// MARK: Files

private struct ExcelFile: Transferable {
    let diary: Diary
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .workbook) { Excel.write($0.diary) }.suggestedFileName("Strelecky_denik.xlsx")
    }
}

private struct BackupFile: Transferable {
    let diary: Diary, photos: [URL]
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .zip) { file in
            try Backup.write(file.diary, photos: file.photos.compactMap { url in (try? Data(contentsOf: url)).map { (url.lastPathComponent, $0) } })
        }
        .suggestedFileName("Soustrel_zaloha.zip")
    }
}

extension UTType { static let workbook = UTType("org.openxmlformats.spreadsheetml.sheet") ?? UTType(filenameExtension: "xlsx") ?? .data }

struct DataView: View {
    @Environment(Store.self) private var store
    /// Set when it was opened from the empty diary
    var close: (() -> Void)?
    @State private var picking: Kind?
    @State private var isPicking = false
    @State private var found: Found?
    @State private var isErasing = false
    @State private var isGoingBack = false
    @State private var message = ""
    enum Kind { case excel, backup }

    struct Found: Identifiable {
        let id = UUID()
        let diary: Diary
        var photos: [(name: String, data: Data)] = []
        var remarks: [String] = []
    }

    var body: some View {
        Page {
            Heading("Excel")
            Card(spacing: 10, padding: 14) {
                Button("Načíst deník z Excelu") { pick(.excel) }.buttonStyle(Second())
                ShareLink(item: ExcelFile(diary: store.diary), preview: SharePreview("Strelecky_denik.xlsx")) { Text("Exportovat do Excelu") }.buttonStyle(Second()).disabled(store.diary.isEmpty)
                Text("Soubor má stejné listy jako sešit Střelecký deník. Fotky a místa zásahů na terči se do Excelu nevejdou, na ty je záloha.").font(.text(14)).foregroundStyle(Color.dim)
            }
            Heading("Záloha")
            Card(spacing: 10, padding: 14) {
                ShareLink(item: BackupFile(diary: store.diary, photos: store.backupPhotos.map(store.url)), preview: SharePreview("Soustrel_zaloha.zip")) { Text("Uložit zálohu") }.buttonStyle(Second()).disabled(store.diary.isEmpty)
                Button("Obnovit ze zálohy") { pick(.backup) }.buttonStyle(Second())
                Text("V záloze je celý deník i s fotkami. Ulož si ji mimo toto zařízení, třeba do iCloud Drive.").font(.text(14)).foregroundStyle(Color.dim)
            }
            if store.canGoBack || !store.diary.isEmpty {
                Heading("Celý deník")
                Card(spacing: 10, padding: 14) {
                    if store.canGoBack { Button("Vrátit deník před poslední výměnou") { isGoingBack = true }.buttonStyle(Second()) }
                    if !store.diary.isEmpty { Button("Smazat celý deník") { isErasing = true }.buttonStyle(Second(color: .bad)) }
                }
            }
            if !message.isEmpty { Text(message).foregroundStyle(Color.good).padding(.horizontal, 4) }
        }
        .navigationTitle("Excel a záloha").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $isPicking, allowedContentTypes: picking == .backup ? [.zip] : [.workbook]) { result in read(result) }
        .sheet(item: $found) { found in FoundView(found: found) { replace(found) } }
        .confirmationDialog("Smazat celý deník?", isPresented: $isErasing, titleVisibility: .visible) {
            Button("Smazat všechno", role: .destructive) { attempt("Deník je prázdný.") { try store.replace(with: Diary()) } }
        } message: { Text("Smaže sezení, zbraně, střelivo i terče. Dokud nenačteš jiný deník, dá se to vrátit.\(everywhere)") }
        .confirmationDialog("Vrátit předchozí deník?", isPresented: $isGoingBack, titleVisibility: .visible) {
            Button("Vrátit") { attempt("Předchozí deník je zpátky.") { try store.goBack() } }
        } message: { Text("Nahradí to, co je v deníku teď. Stejným tlačítkem se vrátíš zase sem.\(everywhere)") }
    }

    private var everywhere: String { store.sync.isOn ? " Změna se přenese i do ostatních zařízení." : "" }

    private func pick(_ kind: Kind) { message = ""; picking = kind; isPicking = true }

    private func attempt(_ done: String, _ work: () throws -> Void) {
        do { try work(); message = done } catch { store.problem = error.localizedDescription }
    }

    private func read(_ result: Swift.Result<URL, Error>) {
        do {
            let url = try result.get(), isAllowed = url.startAccessingSecurityScopedResource()
            defer { if isAllowed { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            if picking == .backup {
                guard let backup = try? Backup.read(data) else { store.problem = "Tohle není záloha Soustřelu."; return }
                found = Found(diary: backup.diary, photos: backup.photos)
            } else {
                let excel = try Excel.read(data)
                found = Found(diary: excel.diary, remarks: excel.remarks)
            }
        } catch { store.problem = error.localizedDescription }
    }

    private func replace(_ found: Found) {
        attempt("Hotovo. V deníku je \(Num.count(found.diary.sessions.count, "sezení", "sezení", "sezení")).") { try store.replace(with: found.diary, photos: found.photos) }
        if let close, store.problem == nil { close() }
        if !found.diary.papers.isEmpty || found.diary.ranges.contains(where: { $0.to != nil }) { store.allowReminders() }
    }
}

/// What is in the file, before anything is replaced
struct FoundView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let found: DataView.Found
    let use: () -> Void

    var body: some View {
        let d = found.diary
        NavigationStack {
            Page {
                Card(padding: 2) {
                    Fact("Sezení", Num.text(d.sessions.count)); Line()
                    Fact("Drilly", Num.text(d.sessions.flatMap(\.drills).count)); Line()
                    Fact("Vystřeleno", Num.rounds(d.live.flatMap(\.drills).reduce(0) { $0 + $1.rounds })); Line()
                    Fact("Zbraně", Num.text(d.guns.count)); Line()
                    Fact("Střelivo skladem", "\(Num.text(d.ammo.reduce(0) { $0 + max(0, d.left($1)) })) ks"); Line()
                    Fact("Příslušenství", Num.text(d.gear.count)); Line()
                    Fact("Terče", Num.text(d.targets.count))
                    if !found.photos.isEmpty { Line(); Fact("Fotky", Num.text(found.photos.count)) }
                }
                if !found.remarks.isEmpty {
                    Heading("Nesedí, zkontroluj si")
                    Card(spacing: 10) {
                        ForEach(found.remarks, id: \.self) { Text($0).font(.text(15)) }
                        Text("Načte se to tak, jak je to v souboru. Opravit to můžeš v drillu.").font(.text(14)).foregroundStyle(Color.dim)
                    }
                }
                if !store.diary.isEmpty { Text("Nahradí to celý deník, který je teď v aplikaci\(store.sync.isOn ? ", i v ostatních zařízeních" : "").").foregroundStyle(Color.warn).padding(.horizontal, 4) }
            }
            .footer { Button(store.diary.isEmpty ? "Načíst do deníku" : "Nahradit deník") { use(); dismiss() }.buttonStyle(Main()) }
            .navigationTitle("V souboru je").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zrušit") { dismiss() } } }
        }
    }
}
