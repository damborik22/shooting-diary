import SwiftUI

struct HomeView: View {
    @Environment(Store.self) private var store
    @State private var isStarting = false
    @State private var isImporting = false
    @State private var search = ""
    @State private var isSearching = false
    @FocusState private var isTyping: Bool

    var body: some View {
        @Bindable var store = store
        GeometryReader { space in
            let isWide = space.size.width >= 900
            if isWide {
                HStack(spacing: 0) {
                    // a drill needs the whole width
                    if !store.path.contains(.drill) {
                        Page { top; sessions(isWide: true) }.underClock().frame(width: min(400, space.size.width * 0.37))
                        Color.hairline.frame(width: 1).ignoresSafeArea()
                    }
                    NavigationStack(path: $store.path) {
                        Page { Title("Přehled"); overview }.tabRoot("Přehled").navigationDestination(for: Route.self) { screen($0, isWide: true) }
                    }
                }
                .background(Color.ground)
            } else {
                NavigationStack(path: $store.path) {
                    Page {
                        top
                        if store.diary.isEmpty { welcome }
                        if search.isEmpty { notices; tiles }
                        sessions(isWide: false)
                    }
                    .tabRoot("Deník").navigationDestination(for: Route.self) { screen($0, isWide: false) }
                }
            }
        }
        .sheet(isPresented: $isStarting) { SessionEditor(session: store.diary.newSession(), isNew: true) }
        .sheet(isPresented: $isImporting) {
            NavigationStack { DataView(close: { isImporting = false }).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { isImporting = false } } } }
        }
    }

    private func screen(_ route: Route, isWide: Bool) -> some View {
        Group { switch route {
        case .session(let id): SessionView(id: id).id(id)
        case .drill: DrillView()
        case .review(let id): ReviewView(id: id).id(id)
        } }
        // more room, and no tab to touch by mistake
        .toolbar(isWide && route != .drill ? .automatic : .hidden, for: .tabBar)
    }

    // MARK: Top

    @ViewBuilder private var top: some View {
        Title("Deník") {
            if store.diary.sessions.count > 3 {
                Button(isSearching ? "Zrušit hledání" : "Hledat", systemImage: isSearching ? "xmark" : "magnifyingglass") { isSearching.toggle(); search = ""; isTyping = isSearching }
            }
        }
        if isSearching {
            TextField("Hledat", text: $search, prompt: Text("Místo, zbraň, cíl nebo datum")).focused($isTyping).autocorrectionDisabled().font(.text(17))
                .padding(.horizontal, 16).frame(minHeight: 50).background(Color.card, in: .rect(cornerRadius: 14))
        }
        Button { isStarting = true } label: { Label("Nové sezení", systemImage: "plus") }.buttonStyle(Main())
    }

    /// Beside the list of sessions until one is opened
    @ViewBuilder private var overview: some View {
        if store.diary.isEmpty { welcome }
        notices
        tiles
        if !store.diary.sessions.isEmpty { Text("Vyber sezení vlevo a otevře se tady.").foregroundStyle(Color.dim).padding(.horizontal, 4) }
    }

    private var welcome: some View {
        Card(spacing: 10) {
            Text("Deník je zatím prázdný").font(.text(20, .bold))
            Text("Začni prvním sezením, nebo si načti svůj deník z Excelu. Zbraň, střelivo i terč přidáš cestou.").foregroundStyle(Color.dim)
            Button("Načíst z Excelu") { isImporting = true }.buttonStyle(Second())
        }
    }

    @ViewBuilder private var notices: some View {
        if let draft = store.draft, draft.hasContent, let session = store.session(draft.sessionID) {
            Button { store.path = [.session(session.id), .drill] } label: {
                notice("pencil", "Rozepsaný drill", "\(session.code), \(Num.count(draft.drill.shots.count, "zapsaná rána", "zapsané rány", "zapsaných ran"))", .link)
            }
            .buttonStyle(.plain)
        }
        if store.shows(.papers) {
            ForEach(store.diary.expiring(), id: \.paper.id) { paper, left in
                notice("calendar.badge.exclamationmark", paper.name,
                       left < 0 ? "Platnost skončila \(Dates.short(paper.until))" : left == 0 ? "Platí už jen dnes" : "Platí do \(Dates.short(paper.until)), ještě \(Num.count(left, "den", "dny", "dní"))",
                       left < 0 ? .bad : .warn)
            }
        }
        if store.shows(.stock) {
            ForEach(store.diary.lowStock, id: \.name) { kind in
                notice("shippingbox", kind.name, "Zbývá \(Num.text(kind.left)) ks, hlídáš \(Num.text(kind.limit)) ks", .warn)
            }
        }
    }

    private func notice(_ icon: String, _ title: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(color).frame(width: 26)
            VStack(alignment: .leading, spacing: 1) { Text(title).font(.text(16, .semibold)); Text(text).font(.text(14)).foregroundStyle(color) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 11).background(Color.card, in: .rect(cornerRadius: 16)).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    /// The gun used last
    private var gun: Gun? {
        let active = store.diary.guns.filter { $0.state != "prodaná" }
        let last = store.diary.sessions.filter { $0.gunID != nil }.max { $0.date < $1.date }?.gunID
        return active.first { $0.id == last } ?? active.first
    }

    @ViewBuilder private var tiles: some View {
        if let gun {
            let sums = store.diary.sums(gun), stock = store.diary.stock.first { $0.caliber == gun.caliber } ?? store.diary.stock.first { Caliber.fits($0.caliber, gun.caliber) } ?? store.diary.stock.first
            HStack(spacing: 10) {
                Button { store.tab = .guns } label: {
                    tile("\(gun.model.isEmpty ? gun.name : gun.model) od čištění", Num.text(sums.sinceCleaning), sums.interval.map { "z \(Num.text($0)) ran" } ?? "ran") {
                        if let interval = sums.interval, interval > 0 { Meter(part: Double(sums.sinceCleaning) / Double(interval), color: sums.state.color) }
                    }
                }
                if store.shows(.stock), let stock {
                    Button { store.tab = .stock } label: {
                        let lots = store.diary.ammo.filter { $0.caliber == stock.caliber && store.diary.left($0) > 0 }.count
                        tile("\(stock.caliber) skladem", Num.text(stock.count), "ks") { Text(Num.count(lots, "šarže", "šarže", "šarží")).font(.text(14)).foregroundStyle(Color.dim) }
                    }
                }
            }
            .buttonStyle(.plain).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tile<Bottom: View>(_ title: String, _ value: String, _ unit: String, @ViewBuilder _ bottom: () -> Bottom) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .firstTextBaseline, spacing: 6) { Text(value).font(.number(26)); Text(unit).font(.text(14)).foregroundStyle(Color.dim) }.lineLimit(1)
            Spacer(minLength: 0)
            bottom()
        }
        .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.card, in: .rect(cornerRadius: 16)).contentShape(.rect).accessibilityElement(children: .combine)
    }

    // MARK: Sessions

    private var months: [(name: String, sessions: [Session])] {
        let words = search.lowercased().split(separator: " ")
        let found = store.diary.sessions.filter { s in
            let text = [s.code, s.goal, store.diary.place(s.placeID)?.name ?? "", store.diary.gun(s.gunID)?.name ?? "", Dates.short(s.date), s.notes]
                .joined(separator: " ").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Dates.czech)
            return words.allSatisfy { text.contains($0.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Dates.czech)) }
        }
        .sorted { ($0.date, $0.code) > ($1.date, $1.code) }
        var months: [(name: String, sessions: [Session])] = []
        for session in found {
            let name = Dates.month(session.date)
            if months.last?.name == name { months[months.count - 1].sessions.append(session) } else { months.append((name, [session])) }
        }
        return months
    }

    @ViewBuilder private func sessions(isWide: Bool) -> some View {
        let months = months
        ForEach(months, id: \.name) { month in
            Heading(month.name)
            Rows(items: month.sessions) { session in
                Button { store.path = [.session(session.id)] } label: {
                    row(session).background { if isWide, isOpen(session) { RoundedRectangle(cornerRadius: 12).fill(Color.raised).padding(.horizontal, -8).padding(.vertical, 2) } }
                }
                .buttonStyle(.plain).accessibilityAddTraits(isWide && isOpen(session) ? .isSelected : [])
            }
        }
        if months.isEmpty, !search.isEmpty { Text("Nic takového v deníku není.").foregroundStyle(Color.dim).frame(maxWidth: .infinity).padding(.top, 20) }
    }

    private func isOpen(_ session: Session) -> Bool { store.path.first == .session(session.id) }

    private func row(_ session: Session) -> some View {
        let mine = store.diary.tally(session, mine: true), all = store.diary.tally(session, mine: false), place = store.diary.place(session.placeID)?.name
        let gun = store.diary.gun(session.gunID).map { $0.model.isEmpty ? $0.name : $0.model }
        let title = session.goal.isEmpty ? place ?? session.code : session.goal
        let details = [session.goal.isEmpty ? nil : place, session.dry ? "na sucho" : nil, gun, all.rounds > 0 ? Num.rounds(all.rounds) : nil].compactMap { $0 }.joined(separator: ", ")
        return HStack(spacing: 12) {
            VStack(spacing: 0) { Text(Dates.day(session.date)).font(.number(24)); Text(Dates.weekday(session.date)).font(.text(13)).foregroundStyle(Color.dim) }.frame(width: 40)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.text(17, .semibold)).lineLimit(1); if !details.isEmpty { Text(details).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1) } }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                if session.drills.isEmpty {
                    Text("Doplnit").font(.text(16, .semibold)).foregroundStyle(Color.warn); Text("chybí drilly").font(.text(13)).foregroundStyle(Color.dim)
                } else if let average = mine.average {
                    Text(Num.text(average, digits: 2, always: true)).font(.number(20)); Text("na ránu").font(.text(13)).foregroundStyle(Color.dim)
                } else if let rate = mine.hitRate {
                    Text("\(Int((rate * 100).rounded()))\u{a0}%").font(.number(20)); Text("zásahů").font(.text(13)).foregroundStyle(Color.dim)
                }
            }
            .fixedSize()
        }
        .frame(minHeight: 66).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

extension GunState? {
    var color: Color { switch self { case .overdue: .bad; case .soon: .warn; default: .good } }
    var name: String { switch self { case .overdue: "Po termínu"; case .soon: "Brzy čistit"; case .clean: "Čistá"; case nil: "" } }
}
