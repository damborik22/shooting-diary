import SwiftUI

struct StockView: View {
    @Environment(Store.self) private var store
    @State private var open: Ammo?
    @State private var showsUsed = false

    var body: some View {
        let diary = store.diary, lots = diary.ammo.sorted { ($0.bought ?? .distantPast) > ($1.bought ?? .distantPast) }
        let left = lots.filter { diary.left($0) > 0 }, used = lots.filter { diary.left($0) <= 0 }
        NavigationStack {
            Page {
                Title("Sklad") { Button("Přidat nákup", systemImage: "plus") { add() } }
                if diary.ammo.isEmpty {
                    Card(spacing: 10) {
                        Text("Sklad je prázdný").font(.text(20, .bold))
                        Text("Přidej nákup a každý drill si z něj náboje sám odečte.").foregroundStyle(Color.dim)
                        Button("Přidat nákup") { add() }.buttonStyle(Main())
                    }
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(diary.stock.prefix(3), id: \.caliber) { item in Figure(Num.text(item.count), "ks \(item.caliber)", size: 34) }
                    }
                    .padding(.horizontal, 4)
                }
                if !left.isEmpty { Rows(items: left) { lot in Button { open = lot } label: { row(lot) }.buttonStyle(.plain) } }
                if !used.isEmpty {
                    Heading("Vystřílené") { Button(showsUsed ? "Skrýt" : "Zobrazit \(used.count)") { showsUsed.toggle() } }
                    if showsUsed {
                        Rows(items: used) { lot in
                            Button { open = lot } label: {
                                Fact("\(lot.code) \(lot.name)", diary.left(lot) < 0 ? "o \(Num.text(-diary.left(lot))) víc, než bylo koupeno" : "\(Num.text(lot.count)) ks", diary.left(lot) < 0 ? .bad : .ink)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .tabRoot("Sklad")
            .sheet(item: $open) { AmmoEditor(lot: $0) }
        }
    }

    /// A new purchase starts as a copy of the last one
    private func add() {
        var lot = store.diary.ammo.max { ($0.bought ?? .distantPast) < ($1.bought ?? .distantPast) } ?? Ammo()
        lot.id = UUID()
        lot.code = store.diary.nextAmmoCode
        lot.bought = Date()
        lot.lot = ""; lot.count = 0; lot.price = nil; lot.notes = ""
        open = lot
    }

    private func row(_ lot: Ammo) -> some View {
        let left = store.diary.left(lot), jams = store.diary.jams(lot: lot.id)
        let details = [lot.code, lot.lot.isEmpty ? "" : "šarže \(lot.lot)", store.shows(.costs) && lot.price != nil ? "\(Num.text(lot.pricePerRound, digits: 2, always: true)) Kč/ks" : ""]
            .filter { !$0.isEmpty }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lot.title).font(.text(17, .semibold)).lineLimit(1)
                    Text(details).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1)
                    if store.shows(.jams), !jams.isEmpty { Text("Závady: \(Jam.text(jams))").font(.text(14)).foregroundStyle(Color.warn) }
                }
                Spacer()
                Text(Num.text(left)).font(.number(22))
                Text("/ \(Num.text(lot.count))").font(.text(14)).foregroundStyle(Color.dim)
            }
            Meter(part: Double(left) / Double(max(1, lot.count)))
        }
        .padding(.vertical, 12).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

struct AmmoEditor: View {
    @Environment(Store.self) private var store
    let lot: Ammo
    var saved: (Ammo) -> Void = { _ in }
    @State private var limit: Int?
    @State private var isLoaded = false

    var body: some View {
        let isNew = store.diary.lot(lot.id) == nil, used = store.diary.used(lot)
        Editor(title: isNew ? "Nový nákup" : "Střelivo", item: lot, canSave: { !($0.maker + $0.code).isEmpty && $0.count > 0 }, save: { new in
            store.put(\.ammo, new)
            setLimit(for: new)
            saved(new)
        }, delete: isNew ? nil : {
            store.remove(\.ammo, lot)
            if !store.diary.ammo.contains(where: { $0.kind == lot.kind }) { store.diary.limits[lot.kind] = nil }
        }, warning: used == 0 ? "" : "Je z něj vystřeleno \(Num.rounds(used)). Drilly zůstanou, ale bez střeliva.") { $item in
            Section {
                TextRow("Výrobce a název", $item.maker); CaliberRow(text: $item.caliber, isAmmo: true); NumberRow("Hmotnost střely", $item.grains, unit: "gr"); TextRow("Typ střely", $item.bullet)
            }
            Section {
                NumberRow("Koupeno", Binding(get: { item.count == 0 ? nil : item.count }, set: { item.count = max(0, $0 ?? 0) }), unit: "ks")
                NumberRow("Cena celkem", $item.price, unit: "Kč")
                if item.pricePerRound > 0 { Fact("Cena za kus", "\(Num.text(item.pricePerRound, digits: 2, always: true)) Kč") }
                DayRow("Datum nákupu", $item.bought); TextRow("Šarže", $item.lot); TextRow("Označení", $item.code)
            }
            Section {
                NumberRow("Upozornit pod", $limit, unit: "ks")
            } footer: { Text("Prázdné pole znamená bez upozornění. Počítají se všechny nákupy stejného střeliva dohromady.") }
            Section { NoteRow("Poznámka", $item.notes) }
        }
        .onAppear { if !isLoaded { limit = store.diary.limits[lot.kind]; isLoaded = true } }
    }

    private func setLimit(for new: Ammo) {
        // another name makes another kind; the old one may have no lots left
        if new.kind != lot.kind, !store.diary.ammo.contains(where: { $0.kind == lot.kind }) { store.diary.limits[lot.kind] = nil }
        store.diary.limits[new.kind] = limit.flatMap { $0 > 0 ? $0 : nil }
    }
}
