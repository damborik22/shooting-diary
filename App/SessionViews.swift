import SwiftUI

/// The start of a session, and later its details
struct SessionEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var session: Session
    let isNew: Bool
    @State private var sheet: Adding?
    enum Adding: String, Identifiable { case place, gun, ammo, target; var id: String { rawValue } }

    var body: some View {
        NavigationStack {
            Page(spacing: 12) {
                DateRow(session.code, $session.date)
                .padding(.horizontal, 4)
                Heading("Místo")
                Flow {
                    ForEach(store.diary.ranges) { place in
                        Chip(title: place.name, isOn: session.placeID == place.id) { session.placeID = session.placeID == place.id ? nil : place.id }
                    }
                    Chip(title: store.diary.ranges.isEmpty ? "+ Přidat střelnici" : "+") { sheet = .place }.accessibilityLabel("Přidat střelnici")
                }
                Heading("Zbraň")
                Flow {
                    ForEach(store.diary.guns.filter { $0.state != "prodaná" || $0.id == session.gunID }) { gun in
                        Chip(title: gun.model.isEmpty ? gun.name : gun.model, isOn: session.gunID == gun.id) { choose(gun) }
                    }
                    Chip(title: store.diary.guns.isEmpty ? "+ Přidat zbraň" : "+") { sheet = .gun }.accessibilityLabel("Přidat zbraň")
                }
                if store.shows(.dry) {
                    Toggle("Nácvik na sucho, bez střeliva", isOn: $session.dry).tint(Color.orange).padding(.horizontal, 4)
                }
                if isNew { material }
                Heading("Cíl tréninku")
                TextField("Cíl tréninku", text: $session.goal, prompt: Text("Na čem dnes pracuješ?")).font(.text(17))
                    .padding(.horizontal, 16).frame(minHeight: 50).background(Color.card, in: .rect(cornerRadius: 14))
                if store.shows(.conditions) { conditions }
            }
            .footer { if isNew { Button("Začít střílet") { start() }.buttonStyle(Main()) } }
            .navigationTitle(isNew ? "Nové sezení" : "Údaje sezení").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zrušit") { dismiss() } }
                if !isNew { ToolbarItem(placement: .confirmationAction) { Button("Uložit") { store.put(\.sessions, session); dismiss() } } }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .place: PlaceEditor(place: Place()) { session.placeID = $0.id }
                case .gun: GunEditor(gun: Gun()) { choose($0) }
                case .ammo: AmmoEditor(lot: newLot) { session.ammoID = $0.id }
                case .target: TargetPicker(selected: session.targetID) { session.targetID = $0 }
                }
            }
        }
        .interactiveDismissDisabled(!isNew)
    }

    private var newLot: Ammo { Ammo(code: store.diary.nextAmmoCode, bought: Date(), caliber: store.diary.gun(session.gunID)?.caliber ?? "") }

    private func choose(_ gun: Gun) {
        session.gunID = gun.id
        let lots = store.diary.lots(for: gun.id)
        if !lots.contains(where: { $0.id == session.ammoID }) { session.ammoID = lots.first?.id }
    }

    @ViewBuilder private var material: some View {
        Heading(session.dry ? "Terč" : "Střelivo a terč")
        Card(padding: 0) {
            if !session.dry {
                let lot = store.diary.lot(session.ammoID)
                Menu {
                    ForEach(store.diary.lots(for: session.gunID)) { lot in
                        Button { session.ammoID = lot.id } label: { Text("\(lot.title), \(lot.code), \(Num.text(store.diary.left(lot))) ks") }
                    }
                    ForEach(store.diary.otherLots(for: session.gunID), id: \.lots.first?.id) { group in
                        Section(group.gun.map { "Pro \($0.name)" } ?? "Jiná ráže") {
                            ForEach(group.lots) { lot in Button { session.ammoID = lot.id } label: { Text("\(lot.title), \(lot.code), \(Num.text(store.diary.left(lot))) ks") } }
                        }
                    }
                    Button("Přidat nákup…", systemImage: "plus") { sheet = .ammo }
                    if lot != nil { Button("Bez střeliva ze skladu") { session.ammoID = nil } }
                } label: {
                    choice(lot?.title ?? "Střelivo", lot.map { [$0.code, $0.lot.isEmpty ? "" : "šarže \($0.lot)", "\(Num.text(store.diary.left($0))) ks skladem"].filter { !$0.isEmpty }.joined(separator: ", ") }
                        ?? "neodečte se ze skladu", isChosen: lot != nil) { EmptyView() }
                }
                Line()
            }
            let target = store.diary.target(session.targetID)
            Button { sheet = .target } label: {
                choice(target?.name ?? "Terč", target.map(\.subtitle) ?? "zatím nevybraný", isChosen: target != nil) {
                    if let target { TargetPicture(target: target).frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 8)) }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func choice<Picture: View>(_ title: String, _ text: String, isChosen: Bool, @ViewBuilder _ picture: () -> Picture) -> some View {
        HStack(spacing: 12) {
            picture()
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.text(17, .semibold)).lineLimit(1); Text(text).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1) }
            Spacer()
            Text(isChosen ? "Změnit" : "Vybrat").font(.text(15, .semibold)).foregroundStyle(Color.link)
        }
        .foregroundStyle(Color.ink).frame(minHeight: 64).contentShape(.rect)
    }

    @ViewBuilder private var conditions: some View {
        Heading("Podmínky") { Text("nepovinné").foregroundStyle(Color.dim) }
        Card(spacing: 10, padding: 12) {
            Switch(options: [(Bool?.none, "–"), (true, "Uvnitř"), (false, "Venku")], value: $session.indoor)
            NumberRow("Dráha", $session.lane, unit: "m")
            Line()
            TextRow("Světlo", $session.light)
            Line()
            NumberRow("Teplota", $session.temperature, unit: "°C")
            Line()
            TextRow("Vítr", $session.wind)
            Line()
            NumberRow("Délka sezení", $session.minutes, unit: "min")
            if store.shows(.costs) { Line(); NumberRow("Poplatek za vstup", $session.fee, unit: "Kč") }
        }
    }

    private func start() {
        if session.dry { session.ammoID = nil }
        store.keepDraft()
        store.put(\.sessions, session)
        store.path = [.session(session.id)]
        store.open(store.diary.nextDrill(in: session), in: session.id, isNew: true)
        dismiss()
    }
}

/// One day on the range
struct SessionView: View {
    @Environment(Store.self) private var store
    let id: UUID
    @State private var isEditing = false
    @State private var asking = false

    var body: some View { if let session = store.session(id) { content(session) } else { Color.ground } }

    private func content(_ s: Session) -> some View {
        let diary = store.diary, mine = diary.tally(s, mine: true), all = diary.tally(s, mine: false), guests = all.rounds - mine.rounds
        return Page(width: Columns.fullWidth) {
            Columns { Side {
                Text([s.code, s.dry ? "na sucho" : "", diary.place(s.placeID)?.name ?? "", Dates.long(s.date)].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.text(15)).foregroundStyle(Color.dim).padding(.horizontal, 4)
                if !s.drills.isEmpty {
                    Card(spacing: 8, padding: 14) {
                        HStack(spacing: 8) {
                            Figure(Num.text(mine.rounds), "ran")
                            if let average = mine.average {
                                Figure(Num.text(mine.points), "bodů")
                                Figure(Num.text(average, digits: 2, always: true), "na ránu")
                            } else if let rate = mine.hitRate { Figure("\(Int((rate * 100).rounded()))\u{a0}%", "zásahů") }
                            if store.shows(.costs) { Figure(Num.text(diary.cost(s), digits: 0), "Kč") }
                        }
                        if guests > 0 { Text("Tvoje výsledky. Ostatní vystřelili \(Num.rounds(guests)).").font(.text(14)).foregroundStyle(Color.dim) }
                    }
                }
                if s.drills.isEmpty {
                    Card(spacing: 8) { Text("Zatím žádný drill").font(.text(18, .bold)); Text("Zapiš první, na střelnici nebo doma zpětně.").foregroundStyle(Color.dim) }
                } else {
                    Heading("Drilly") { Text("zásahy a body").foregroundStyle(Color.dim) }
                    Rows(items: s.drills) { drill in
                        Button { store.open(drill, in: id, isNew: false) } label: { row(drill, s) }.buttonStyle(.plain)
                    }
                }
                HStack(spacing: 8) {
                    if let draft = store.draft, draft.sessionID == id, draft.hasContent {
                        Button("Dopsat rozepsaný drill") { store.path.append(.drill) }.buttonStyle(Second(color: .link, border: .orange))
                    } else if !s.drills.isEmpty {
                        Button("Znovu stejný") { store.open(store.diary.nextDrill(in: s), in: id, isNew: true) }.buttonStyle(Second(color: .link, border: .orange))
                    }
                    Button(s.drills.isEmpty ? "Přidat drill" : "Jiný drill") {
                        let last = s.drills.last
                        store.open(Drill(ammoID: last?.ammoID ?? s.ammoID, targetID: last?.targetID ?? s.targetID), in: id, isNew: true)
                    }
                    .buttonStyle(Second())
                }
            }; Side {
                if store.shows(.stock) && !s.dry { used(s) }
                review(s)
            } }
        }
        .footer { Button(s.isReviewed ? "Upravit hodnocení" : store.shows(.ratings) ? "Ukončit a zhodnotit" : "Ukončit a doplnit poznámky") { store.keepDraft(); store.path.append(.review(id)) }.buttonStyle(Main()) }
        .navigationTitle(s.goal.isEmpty ? "Sezení" : s.goal).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("Upravit údaje", systemImage: "pencil") { isEditing = true }
                Button("Smazat sezení", systemImage: "trash", role: .destructive) { asking = true }
            } label: { Label("Další", systemImage: "ellipsis.circle") }
        }
        .sheet(isPresented: $isEditing) { SessionEditor(session: s, isNew: false) }
        .confirmationDialog("Smazat sezení \(s.code)?", isPresented: $asking, titleVisibility: .visible) {
            Button("Smazat i s drilly", role: .destructive) { store.delete(s) }
        } message: { Text("Vystřelené náboje se vrátí do skladu.") }
    }

    private func row(_ d: Drill, _ s: Session) -> some View {
        let diary = store.diary, number = (s.drills.firstIndex { $0.id == d.id } ?? 0) + 1
        let gun = d.gunID.flatMap { diary.gun($0)?.model }
        let details = [diary.shooter(d.shooterID)?.name, Drill.metres(d.distance), gun, diary.lot(d.ammoID)?.title, d.seconds.map { "\(Num.text($0, digits: 2)) s" }, d.jams.isEmpty ? nil : Jam.text(d.jams)]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        return HStack(spacing: 10) {
            Text("\(number)").font(.number(18)).foregroundStyle(Color.dim).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.name.isEmpty ? "Drill" : d.name).font(.text(16, .semibold)).lineLimit(2)
                if !details.isEmpty { Text(details).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1) }
            }
            Spacer(minLength: 4)
            Text(d.summary).font(.number(15)).foregroundStyle(d.shots.count != d.rounds && !d.shots.isEmpty ? Color.warn : Color.dim).lineLimit(1).fixedSize()
            if let points = d.points { Text("\(points)").font(.number(22)).frame(minWidth: 30, alignment: .trailing) }
        }
        .frame(minHeight: 60).contentShape(.rect).accessibilityElement(children: .combine)
    }

    @ViewBuilder private func used(_ s: Session) -> some View {
        let lots = store.diary.ammo.filter { lot in s.drills.contains { $0.ammoID == lot.id } }
        if !lots.isEmpty {
            Heading("Odečteno ze skladu")
            Rows(items: lots) { lot in
                Fact(lot.title, "\(Num.text(s.drills.filter { $0.ammoID == lot.id }.reduce(0) { $0 + $1.rounds })) ks", store.diary.left(lot) < 0 ? .bad : .ink)
            }
        }
    }

    @ViewBuilder private func review(_ s: Session) -> some View {
        let notes = [("Závady", s.malfunctions), ("Fungovalo", s.worked), ("Zlepšit", s.improve), ("Příště", s.next), ("Poznámky", s.notes)].filter { !$0.1.isEmpty }
        if !notes.isEmpty || !s.photos.isEmpty {
            Heading("Poznámky")
            Card(spacing: 10) {
                ForEach(notes, id: \.0) { name, text in
                    VStack(alignment: .leading, spacing: 1) { Text(name).font(.text(14)).foregroundStyle(Color.dim); Text(text) }
                }
                if !s.photos.isEmpty { PhotoStrip(photos: store.binding(id).photos) }
            }
        }
    }
}

extension Session {
    var isReviewed: Bool { focus != nil || satisfaction != nil || !worked.isEmpty || !improve.isEmpty || !next.isEmpty }
}

extension Drill {
    /// "10 9 9 8", or "10× 6, 9× 4" for a longer drill, or the hits
    var summary: String {
        if shots.isEmpty { return hits.map { "\($0)/\(rounds)" } ?? Num.rounds(rounds) }
        let sorted = shots.sorted { $0.zone > $1.zone }
        if sorted.count <= 6 { return sorted.map(\.symbol).joined(separator: " ") }
        return "\(hits ?? 0)/\(rounds)"
    }
}

/// How it went, on the range or later at home. Everything is saved as it is typed.
struct ReviewView: View {
    @Environment(Store.self) private var store
    let id: UUID
    private static let mistakes = ["Spoušť", "Úchop", "Mířidla", "Postoj", "Strhávání", "Přebití"]
    private static let arrows: [Drift: Double] = [.upLeft: -45, .up: 0, .upRight: 45, .left: -90, .right: 90, .downLeft: -135, .down: 180, .downRight: 135]

    var body: some View {
        let s = store.binding(id), jams = store.session(id)?.drills.flatMap(\.jams) ?? []
        Page(spacing: 12, width: Columns.fullWidth) {
            Columns(spacing: 12) { Side(spacing: 12) {
                if store.shows(.ratings) {
                    Card(spacing: 6, padding: 8) {
                        rate("Soustředění", s.focus); rate("Fyzička", s.fitness); rate("Spokojenost", s.satisfaction)
                    }
                    Heading("Kam šly rány")
                    Card(padding: 12) {
                        HStack(alignment: .top, spacing: 16) {
                            LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 4), count: 3), spacing: 4) {
                                ForEach(Drift.allCases, id: \.self) { way in arrow(way, s.drift) }
                            }
                            .frame(width: 140)
                            Flow(gap: 4) { ForEach(mistakes(s.wrappedValue), id: \.self) { mistake($0, s.mistakes) } }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }; Side(spacing: 12) {
                Heading("Jak to šlo")
                Card(spacing: 12) {
                    NoteRow("Fungovalo", s.worked); Line()
                    NoteRow("Zlepšit", s.improve); Line()
                    NoteRow("Příště", s.next); Line()
                    NoteRow("Poznámky", s.notes)
                    if store.shows(.jams) {
                        Line()
                        if !jams.isEmpty { Text("Závady z drillů: \(Jam.text(jams))").font(.text(14)).foregroundStyle(Color.dim) }
                        NoteRow("Popis závad", s.malfunctions)
                    }
                }
                Heading("Fotky")
                PhotoStrip(photos: s.photos)
            } }
        }
        .footer { Button("Hotovo") { store.path = [] }.buttonStyle(Main()) }
        .navigationTitle("Hodnocení").navigationBarTitleDisplayMode(.inline)
    }

    /// The usual ones and those that came from the spreadsheet
    private func mistakes(_ s: Session) -> [String] { Self.mistakes + s.mistakes.filter { !Self.mistakes.contains($0) } }

    private func rate(_ name: String, _ value: Binding<Int?>) -> some View {
        HStack(spacing: 4) {
            Text(name).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            ForEach(1...5, id: \.self) { i in
                Button { value.wrappedValue = value.wrappedValue == i ? nil : i } label: { key(isOn: value.wrappedValue == i) { Text("\(i)").font(.number(18)) } }
                    .buttonStyle(.plain).accessibilityLabel("\(name) \(i)").accessibilityAddTraits(value.wrappedValue == i ? .isSelected : [])
            }
        }
    }

    private func key<Label: View>(isOn: Bool, @ViewBuilder _ label: () -> Label) -> some View {
        label().foregroundStyle(isOn ? Color.onOrange : Color.ink).frame(width: 44, height: 44).background(isOn ? Color.orange : Color.raised, in: .rect(cornerRadius: 12)).contentShape(.rect)
    }

    private func arrow(_ way: Drift, _ value: Binding<Drift?>) -> some View {
        Button { value.wrappedValue = value.wrappedValue == way ? nil : way } label: {
            key(isOn: value.wrappedValue == way) {
                if let turn = Self.arrows[way] { Image(systemName: "arrow.up").rotationEffect(.degrees(turn)) } else { Image(systemName: "circle") }
            }
        }
        .buttonStyle(.plain).accessibilityLabel(way.name).accessibilityAddTraits(value.wrappedValue == way ? .isSelected : [])
    }

    private func mistake(_ name: String, _ value: Binding<[String]>) -> some View {
        Chip(title: name, isOn: value.wrappedValue.contains(name)) {
            if value.wrappedValue.contains(name) { value.wrappedValue.removeAll { $0 == name } } else { value.wrappedValue.append(name) }
        }
    }
}
