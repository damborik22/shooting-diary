import SwiftUI

/// Writing a drill down on the range
struct DrillView: View {
    @Environment(Store.self) private var store
    @AppStorage("zonesOnly") private var zonesOnly = false
    @State var aim = Aim()
    @State private var sheet: DrillSheet?
    @State private var question: Question?
    @State private var note = ""
    enum DrillSheet: String, Identifiable { case details, note, target, ammo, signal; var id: String { rawValue } }
    enum Question { case empty, missing }

    var body: some View {
        if let draft = store.draft, let session = store.session(draft.sessionID) {
            GeometryReader { space in content(draft.drill, session, isNew: draft.isNew, space.size) }
        } else { Color.ground }
    }

    private var drill: Binding<Drill> {
        Binding(get: { store.draft?.drill ?? Drill() }, set: { store.draft?.drill = $0 })
    }

    private func content(_ d: Drill, _ session: Session, isNew: Bool, _ space: CGSize) -> some View {
        let target = store.diary.target(d.targetID), number = (session.drills.firstIndex { $0.id == d.id } ?? session.drills.count) + 1
        let isWide = space.width >= 900 && space.width > space.height, side = min(460, space.width * 0.37)
        return Group {
            if isWide {
                // an iPad on its side: the target takes the whole height
                HStack(spacing: 0) {
                    entry(d, session, target, isLarge: true).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.leading, 20).padding(.vertical, 12)
                    Page(spacing: 12) {
                        fields(d, session, columns: 2)
                        modes(target)
                        result(d, target)
                    }
                    .footer {
                        VStack(spacing: 8) { again(d); done }
                    }
                    .frame(width: side)
                }
                .background(Color.ground)
            } else {
                Page(spacing: 10) {
                    fields(d, session, columns: 3)
                    modes(target)
                    entry(d, session, target, isLarge: false)
                        .frame(maxHeight: isTapping(target) ? min(space.width >= 600 ? 900 : 330, max(230, space.height - 450)) : nil).frame(maxWidth: .infinity)
                    result(d, target)
                }
                .footer { HStack(spacing: 8) { again(d); done.frame(width: 112) } }
            }
        }
        // always in the same place, over the fields that are set before shooting
        .overlay(alignment: isWide ? .topTrailing : .top) {
            if let target {
                Magnifier(aim: aim, target: target, shots: d.shots, size: isWide ? CGSize(width: side - 24, height: 260) : CGSize(width: min(space.width - 24, 560), height: 168))
                    .padding(.horizontal, 12).padding(.top, 2)
            }
        }
        .navigationTitle("Drill \(number)").navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar(isNew: isNew) }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .details: DrillDetails(drill: drill, session: session)
            case .note: DrillNote(text: drill.name)
            case .ammo:
                AmmoEditor(lot: Ammo(code: store.diary.nextAmmoCode, bought: Date(), caliber: store.diary.gun(store.diary.gun(of: d, in: session))?.caliber ?? "")) { store.draft?.drill.ammoID = $0.id }
            case .target: TargetPicker(selected: d.targetID) { store.draft?.drill.targetID = $0 }
            case .signal: SignalView { store.draft?.drill.seconds = $0 }
            }
        }
        .confirmationDialog(question == .empty ? "Drill nemá žádné zásahy" : "Zapsáno \(d.shots.count) z \(d.rounds) ran",
                            isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }), titleVisibility: .visible, presenting: question) { kind in
            answers(kind, d)
        }
        .sensoryFeedback(.impact, trigger: d.shots.count)
    }

    @ToolbarContentBuilder private func toolbar(isNew: Bool) -> some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if store.shows(.signal) { Button("Startovní signál", systemImage: "timer") { sheet = .signal } }
            PhotoButton { image in if let name = store.add(image) { store.draft?.drill.photos.append(name) } } label: { Label("Fotka terče", systemImage: "camera") }
            Menu {
                if store.shows(.jams) {
                    Section("Závada") {
                        ForEach(Jam.allCases, id: \.self) { kind in Button(kind.name) { store.draft?.drill.jams.append(kind) } }
                    }
                }
                Button("Všechny údaje", systemImage: "slider.horizontal.3") { sheet = .details }
                Button(isNew ? "Zahodit drill" : "Smazat drill", systemImage: "trash", role: .destructive) { discard() }
            } label: { Label("Další", systemImage: "ellipsis.circle") }
        }
    }

    // MARK: Parts

    private func isTapping(_ target: Target?) -> Bool { target?.canTap == true && !zonesOnly }

    @ViewBuilder private func modes(_ target: Target?) -> some View {
        if target?.canTap == true { Switch(options: [(false, "Klepat do terče"), (true, "Zadat zóny")], value: $zonesOnly) }
    }

    @ViewBuilder private func entry(_ d: Drill, _ session: Session, _ target: Target?, isLarge: Bool) -> some View {
        if let target, isTapping(target) {
            TargetBoard(aim: aim, target: target, shots: d.shots, holeMM: store.diary.gun(store.diary.gun(of: d, in: session))?.holeMM ?? 9) { add($0) }
        } else {
            zonePad(target, isLarge: isLarge)
        }
    }

    @ViewBuilder private func result(_ d: Drill, _ target: Target?) -> some View {
        Text(message(d, target)).font(.text(15)).foregroundStyle(Color.dim).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        HStack(spacing: 4) {
            slots(d)
            Spacer(minLength: 4)
            Text("\(d.points ?? 0)").font(.number(34)).contentTransition(.numericText())
            Text(Num.count(d.points ?? 0, "bod", "body", "bodů").split(separator: "\u{a0}").last ?? "").font(.text(15)).foregroundStyle(Color.dim)
        }
        .accessibilityElement(children: .combine)
        HStack(spacing: 8) {
            Button { undo() } label: { Label("Zpět o ránu", systemImage: "arrow.uturn.backward") }
                .buttonStyle(Second()).disabled(d.shots.isEmpty).opacity(d.shots.isEmpty ? 0.5 : 1)
            Button("Mimo terč") { add(Shot(zone: 0)) }.buttonStyle(Second(color: .bad))
        }
        noteRow(d)
        if !d.jams.isEmpty || !d.photos.isEmpty {
            Text([d.jams.isEmpty ? "" : "Závady: \(Jam.text(d.jams))", d.photos.isEmpty ? "" : Num.count(d.photos.count, "fotka", "fotky", "fotek")]
                .filter { !$0.isEmpty }.joined(separator: ". "))
                .font(.text(14)).foregroundStyle(Color.dim).frame(maxWidth: .infinity)
        }
    }

    private func again(_ d: Drill) -> some View {
        Button("Uložit a znovu") { finish(again: true) }.buttonStyle(Main()).disabled(d.shots.isEmpty && d.typedHits == nil)
    }

    private var done: some View { Button("Hotovo") { finish(again: false) }.buttonStyle(Second()) }

    // MARK: Fields

    private func fields(_ d: Drill, _ session: Session, columns: Int) -> some View {
        let distances = store.diary.distances, gun = store.diary.gun(of: d, in: session)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            Menu {
                ForEach(store.diary.guns.filter { $0.state != "prodaná" || $0.id == gun }) { item in Button(item.name) { choose(item.id, in: session) } }
            } label: { cell("Zbraň", store.diary.gun(gun).map { $0.model.isEmpty ? $0.name : $0.model } ?? "") }
            Menu {
                ForEach(distances, id: \.self) { text in Button(Drill.metres(text)) { store.draft?.drill.distance = text } }
                Button("Jiná…") { sheet = .details }
            } label: { cell("Vzdálenost", Drill.metres(d.distance)) }
            Menu {
                ForEach([1, 2, 3, 5, 6, 8, 10, 15, 20, 30, 50].filter { $0 >= d.shots.count }, id: \.self) { n in Button(Num.rounds(n)) { store.draft?.drill.rounds = n } }
                Button("Jiný počet…") { sheet = .details }
            } label: { cell("Ran", "\(d.rounds)") }
            if session.dry { cell("Střelivo", "na sucho") } else {
                Menu {
                    let fitting = store.diary.lots(for: gun)
                    Section(fitting.isEmpty ? "Pro \(store.diary.gun(gun)?.name ?? "zbraň") nic skladem" : store.diary.gun(gun)?.name ?? "") {
                        ForEach(fitting) { lot in lotButton(lot) { store.draft?.drill.ammoID = lot.id } }
                    }
                    // ammunition for another gun also changes the gun of this drill
                    ForEach(store.diary.otherLots(for: gun), id: \.lots.first?.id) { group in
                        Section(group.gun.map { "Pro \($0.name)" } ?? "Jiná ráže") {
                            ForEach(group.lots) { lot in
                                lotButton(lot) {
                                    if let other = group.gun { store.draft?.drill.gunID = other.id == session.gunID ? nil : other.id }
                                    store.draft?.drill.ammoID = lot.id
                                }
                            }
                        }
                    }
                    Button("Přidat nákup…", systemImage: "plus") { sheet = .ammo }
                    Button("Bez střeliva ze skladu") { store.draft?.drill.ammoID = nil }
                } label: { cell("Střelivo", store.diary.lot(d.ammoID)?.title ?? "") }
            }
            Button { sheet = .target } label: { cell("Terč", store.diary.target(d.targetID)?.name ?? "", isLink: true) }
            if store.shows(.shooters) { Menu {
                Button("já") { store.draft?.drill.shooterID = nil }
                ForEach(store.diary.shooters) { person in Button(person.name) { store.draft?.drill.shooterID = person.id } }
                Button("Další údaje…") { sheet = .details }
            } label: { cell("Střelec", store.diary.shooter(d.shooterID)?.name ?? "já") } } else {
                Button { sheet = .details } label: { cell("Další údaje", d.seconds.map { "\(Num.text($0)) s" } ?? "") }
            }
        }
        .buttonStyle(.plain)
    }

    private func lotButton(_ lot: Ammo, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text("\(lot.title), \(lot.code), \(Num.text(store.diary.left(lot))) ks") }
    }

    private func choose(_ gunID: UUID, in session: Session) {
        store.draft?.drill.gunID = gunID == session.gunID ? nil : gunID
        let lots = store.diary.lots(for: gunID)
        if !session.dry, !lots.contains(where: { $0.id == store.draft?.drill.ammoID }) { store.draft?.drill.ammoID = lots.first?.id }
    }

    /// The user's own words about this drill
    private func noteRow(_ d: Drill) -> some View {
        Button { sheet = .note } label: {
            HStack(spacing: 10) {
                Image(systemName: "pencil").foregroundStyle(Color.link)
                Text(d.name.isEmpty ? "Přidat poznámku" : d.name).foregroundStyle(d.name.isEmpty ? Color.link : Color.ink).lineLimit(3).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .font(.text(16)).padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 46)
            .background(Color.card, in: .rect(cornerRadius: 12)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("Poznámka: \(d.name)")
    }

    private func cell(_ name: String, _ value: String, isLink: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.text(13)).foregroundStyle(Color.dim)
            Text(value.isEmpty ? "vybrat" : value).font(.text(15, .semibold)).foregroundStyle(value.isEmpty || isLink ? Color.link : Color.ink)
        }
        .lineLimit(1).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
        .padding(.horizontal, 11).padding(.vertical, 6).background(Color.card, in: .rect(cornerRadius: 12)).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    // MARK: Shots

    private func zonePad(_ target: Target?, isLarge: Bool) -> some View {
        let zones = target?.zones ?? Array((1...10).reversed())
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(zones, id: \.self) { zone in
                Button { add(Shot(zone: zone)) } label: {
                    Text(zone == 11 ? "X" : "\(zone)").font(.number(28)).frame(maxWidth: .infinity, minHeight: isLarge ? 120 : zones.count > 9 ? 64 : 84)
                        .background(Color.card, in: .rect(cornerRadius: 14)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(zone == 11 ? "Vnitřní desítka, 11 bodů" : "Zóna \(zone)")
            }
        }
    }

    private func slots(_ d: Drill) -> some View {
        let count = min(7, max(d.rounds, 1)), first = max(0, d.shots.count - count)
        return ForEach(0..<count, id: \.self) { i in
            let shot = first + i < d.shots.count ? d.shots[first + i] : nil
            Text(shot.map(\.symbol) ?? "").font(.number(18)).foregroundStyle(shot?.zone == 0 ? Color.bad : Color.ink)
                .frame(width: 29, height: 36).background(shot == nil ? Color.clear : Color.raised, in: .rect(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.hairline))
        }
    }

    private func message(_ d: Drill, _ target: Target?) -> String {
        if !note.isEmpty { return note }
        if let target, let group = ShotGroup(d.shots, on: target) { return group.text }
        if d.shots.isEmpty, let hits = d.typedHits { return "Zapsáno \(hits) z \(d.rounds) zásahů bez zón" }
        guard target != nil else { return "Vyber terč, nebo klepni na zónu každé rány" }
        return target?.canTap == true && !zonesOnly ? "Podrž a posuň prst, kam šla rána" : "Klepni na zónu každé rány"
    }

    private func add(_ shot: Shot) {
        guard let d = store.draft?.drill else { return }
        guard d.shots.count < d.rounds else {
            note = "Všech \(Num.rounds(d.rounds)) je zapsaných. Pokud jich bylo víc, zvyš počet ran."
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            return
        }
        note = ""
        store.draft?.drill.shots.append(shot)
        UIAccessibility.post(notification: .announcement, argument: shot.zone == 0 ? "Mimo" : "\(shot.zone)")
    }

    private func undo() { note = ""; _ = store.draft?.drill.shots.popLast() }

    // MARK: Saving

    private func finish(again: Bool) {
        guard let d = store.draft?.drill else { return }
        if d.shots.isEmpty, d.typedHits == nil {
            if store.draft?.isFollowUp == true, store.draft?.hasContent == false { discard() } else { question = .empty }
            return
        }
        if !d.shots.isEmpty, d.shots.count < d.rounds { savesAgain = again; question = .missing; return }
        save(again: again)
    }

    @State private var savesAgain = false

    private func save(again: Bool) {
        let points = store.draft?.drill.points
        store.finishDraft(again: again)
        note = again ? "Uloženo\(points.map { ": \(Num.count($0, "bod", "body", "bodů"))" } ?? ""). Pokračuj dalším." : ""
    }

    private func discard() {
        guard let draft = store.draft else { return }
        if !draft.isNew, var session = store.session(draft.sessionID) {
            session.drills.removeAll { $0.id == draft.drill.id }
            store.put(\.sessions, session)
        }
        store.draft = nil
        if store.path.last == .drill { store.path.removeLast() }
    }

    @ViewBuilder private func answers(_ kind: Question, _ d: Drill) -> some View {
        switch kind {
        case .empty:
            Button("Všechny rány zasáhly") { store.draft?.drill.typedHits = d.rounds; save(again: false) }
            Button("Uložit jen počet ran") { save(again: false) }
            Button("Zahodit drill", role: .destructive) { discard() }
        case .missing:
            let missing = d.rounds - d.shots.count
            Button("Zbytek šel mimo terč") { store.draft?.drill.shots += [Shot](repeating: Shot(zone: 0), count: missing); save(again: savesAgain) }
            Button("Bylo jen \(Num.rounds(d.shots.count))") { store.draft?.drill.rounds = d.shots.count; save(again: savesAgain) }
        }
        Button("Pokračovat v zápisu", role: .cancel) {}
    }
}

/// Where the finger is on the target now
@MainActor @Observable final class Aim {
    struct Spot: Equatable { var shot: Shot, x: Double, y: Double, board: CGSize }
    var spot: Spot?
}

/// The target to tap. The shot is placed when the finger is lifted.
struct TargetBoard: View {
    let aim: Aim
    let target: Target
    let shots: [Shot]
    var holeMM = 9.0
    let place: (Shot) -> Void
    /// Goes back to nil by itself, also when the system takes the touch away
    @GestureState private var finger: CGPoint?

    var body: some View {
        TargetPicture(target: target, shots: shots)
            .overlay { Cross(aim: aim) }
            .overlay {
                GeometryReader { space in
                    Color.clear.contentShape(.rect)
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($finger) { value, state, _ in state = value.location }
                            .onEnded { value in if let shot = shot(at: value.location, space.size) { place(shot) } })
                        .onChange(of: finger) { _, finger in
                            aim.spot = finger.flatMap { point in
                                shot(at: point, space.size).map { Aim.Spot(shot: $0, x: point.x / space.size.width, y: point.y / space.size.height, board: space.size) }
                            }
                        }
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .accessibilityElement().accessibilityIdentifier("board").accessibilityLabel("Terč. Pro zápis bez dotyku terče použij Zadat zóny.")
    }

    private func shot(at point: CGPoint, _ size: CGSize) -> Shot? {
        let x = point.x / size.width, y = point.y / size.height
        // a finger that has left the picture takes the shot back
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        return Shot(zone: target.zone(x: x, y: y, holeMM: holeMM), x: x, y: y)
    }
}

/// The dot under the finger. The finger hides it, so two lines across the target show where it is.
private struct Cross: View {
    let aim: Aim

    var body: some View {
        if let spot = aim.spot {
            Canvas { context, size in
                let x = spot.x * size.width, y = spot.y * size.height
                var lines = Path()
                lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height))
                lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(lines, with: .color(.black.opacity(0.35)), lineWidth: 3)
                context.stroke(lines, with: .color(.orange), lineWidth: 1.5)
                let dot = CGRect(x: x - 6, y: y - 6, width: 12, height: 12)
                context.fill(Path(ellipseIn: dot.insetBy(dx: -2, dy: -2)), with: .color(.white))
                context.fill(Path(ellipseIn: dot), with: .color(Color(hex: 0xFF5A1F)))
            }
            .allowsHitTesting(false)
        }
    }
}

/// The part of the target under the finger, larger. It stays in one place while the finger moves.
struct Magnifier: View {
    let aim: Aim
    let target: Target
    let shots: [Shot]
    let size: CGSize
    private let zoom: CGFloat = 2.4

    var body: some View {
        if let spot = aim.spot {
            let width = spot.board.width * zoom, height = spot.board.height * zoom
            ZStack {
                Color.raised
                TargetPicture(target: target, shots: shots, dot: 13 * zoom, shows: false).frame(width: width, height: height)
                    .offset(x: (0.5 - spot.x) * width, y: (0.5 - spot.y) * height)
                Circle().fill(Color(hex: 0xFF5A1F).opacity(0.55)).overlay(Circle().strokeBorder(Color.white, lineWidth: 2)).frame(width: 24, height: 24)
                Circle().fill(Color.white).frame(width: 4, height: 4)
            }
            .frame(width: size.width, height: size.height).clipShape(.rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.orange, lineWidth: 3))
            .overlay(alignment: .topLeading) {
                Text(spot.shot.zone == 0 ? "mimo" : spot.shot.symbol).font(.number(32)).foregroundStyle(Color.onOrange)
                    .padding(.horizontal, 14).padding(.vertical, 2).background(Color.orange, in: .capsule).padding(10)
            }
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// A note in the user's own words. Earlier notes are there to be used again.
struct DrillNote: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    @FocusState private var isTyping: Bool

    var body: some View {
        let earlier = store.diary.drillNames.filter { $0 != text }.prefix(8)
        NavigationStack {
            Page {
                TextField("Poznámka", text: $text, prompt: Text("Třeba bez kolimátoru, slabá ruka…"), axis: .vertical).lineLimit(3...8).font(.text(17)).focused($isTyping)
                    .padding(16).background(Color.card, in: .rect(cornerRadius: 14))
                if !earlier.isEmpty {
                    Heading("Použít znovu")
                    Card(padding: 2) {
                        ForEach(Array(earlier), id: \.self) { note in
                            if note != earlier.first { Line() }
                            Button { text = note; dismiss() } label: { Text(note).lineLimit(2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(.rect) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Poznámka k drillu").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } } }
        }
        .onAppear { isTyping = true }
    }
}

struct DrillDetails: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var drill: Drill
    let session: Session

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        NoteRow("Poznámka", $drill.name)
                        TextRow("Vzdálenost (m)", $drill.distance)
                        Stepper(value: $drill.rounds, in: max(1, drill.shots.count)...500) { row("Ran", "\(drill.rounds)") }
                        NumberRow("Čas", $drill.seconds, unit: "s")
                        if drill.shots.isEmpty { NumberRow("Zásahů bez zón", $drill.typedHits) }
                    }
                    Section {
                        GunRow(guns: store.diary.guns, none: "podle sezení", id: $drill.gunID)
                        Picker("Střelec", selection: $drill.shooterID) {
                            Text("já").tag(UUID?.none)
                            ForEach(store.diary.shooters) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                        .foregroundStyle(Color.dim)
                    }
                    if store.shows(.jams) {
                        Section("Závady") {
                            ForEach(Jam.allCases, id: \.self) { kind in
                                Stepper(value: count(kind), in: 0...99) { row(kind.name, "\(count(kind).wrappedValue)") }
                            }
                        }
                    }
                    Section { NoteRow("Diagnostika", $drill.diagnosis); NoteRow("Další poznámky", $drill.notes) }
                    Section("Fotky") { PhotoStrip(photos: $drill.photos) }
                }
                .listRowBackground(Color.card)
            }
            .paper()
            .onChange(of: drill.typedHits) { _, hits in if let hits, hits > drill.rounds || hits < 0 { drill.typedHits = min(max(0, hits), drill.rounds) } }
            .navigationTitle("Údaje drillu").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Hotovo") { dismiss() } } }
        }
    }

    private func row(_ name: String, _ value: String) -> some View {
        HStack { Text(name).foregroundStyle(Color.dim); Spacer(); Text(value).font(.number(18)) }
    }

    private func count(_ kind: Jam) -> Binding<Int> {
        Binding(get: { drill.jams.filter { $0 == kind }.count },
                set: { drill.jams = drill.jams.filter { $0 != kind } + [Jam](repeating: kind, count: $0) })
    }
}

extension Shot { var symbol: String { zone == 11 ? "X" : zone == 0 ? "M" : "\(zone)" } }

extension Drill {
    static func metres(_ text: String) -> String { text.isEmpty ? "" : text.last?.isNumber == true ? "\(text)\u{a0}m" : text }
}

extension Ammo { var title: String { name.isEmpty ? code : name } }

extension Diary {
    private var drillsNewestFirst: [Drill] { sessions.sorted { $0.date > $1.date }.flatMap { $0.drills.reversed() } }

    /// Notes on drills, the last used first
    var drillNames: [String] {
        var seen = Set<String>()
        return drillsNewestFirst.map(\.name).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    var distances: [String] {
        Set(["5", "7", "10", "15", "20", "25", "50", "100"] + drillsNewestFirst.prefix(60).map(\.distance)).filter { !$0.isEmpty }
            .sorted { (Num.parse($0) ?? 1e9, $0) < (Num.parse($1) ?? 1e9, $1) }
    }
}
