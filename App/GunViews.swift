import SwiftUI

struct GunsView: View {
    @Environment(Store.self) private var store
    @State private var newGun: Gun?
    @State private var gear: Gear?

    var body: some View {
        let loose = store.diary.gear.filter { store.diary.gun($0.gunID) == nil }
        NavigationStack {
            Page(width: Columns.fullWidth) {
                Title("Zbraně") { Button("Přidat zbraň", systemImage: "plus") { newGun = Gun() } }
                if store.diary.guns.isEmpty {
                    Card(spacing: 10) {
                        Text("Zatím žádná zbraň").font(.text(20, .bold))
                        Text("Aplikace pak počítá nástřel, hlídá čištění a sčítá náklady.").foregroundStyle(Color.dim)
                        Button("Přidat zbraň") { newGun = Gun() }.buttonStyle(Main())
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 14, alignment: .top)], spacing: 14) {
                    ForEach(store.diary.guns) { gun in NavigationLink(value: gun.id) { card(gun) }.buttonStyle(.plain) }
                }
                if store.shows(.gear) {
                    Heading("Příslušenství bez zbraně") { Button("Přidat") { gear = Gear(code: store.diary.nextGearCode, bought: Date()) } }
                    if !loose.isEmpty { GearRows(items: loose) { gear = $0 } }
                }
            }
            .tabRoot("Zbraně")
            .navigationDestination(for: UUID.self) { GunView(id: $0) }
            .sheet(item: $newGun) { GunEditor(gun: $0) }
            .sheet(item: $gear) { GearEditor(gear: $0) }
        }
    }

    private func card(_ gun: Gun) -> some View {
        let sums = store.diary.sums(gun)
        return Card(spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(gun.name).font(.text(20, .bold))
                    Text([gun.caliber, gun.year.map { "od \($0)" } ?? "", gun.state == "aktivní" ? "" : gun.state].filter { !$0.isEmpty }.joined(separator: ", ")).font(.text(14)).foregroundStyle(Color.dim)
                }
                Spacer()
                Text(sums.state.name).font(.text(15, .semibold)).foregroundStyle(sums.state.color)
            }
            HStack(spacing: 8) {
                Figure(Num.text(sums.rounds), "ran celkem"); Figure(Num.text(sums.sinceCleaning), "od čištění")
                if store.shows(.costs) { Figure(Num.text(sums.total, digits: 0), "Kč celkem") }
            }
            if let interval = sums.interval, interval > 0 {
                Meter(part: Double(sums.sinceCleaning) / Double(interval), color: sums.state.color)
                Text(sums.sinceCleaning == interval ? "Je čas na čištění" : sums.state == .overdue ? "Čištění je o \(Num.rounds(sums.sinceCleaning - interval)) po termínu" : "Další čištění za \(Num.rounds(sums.left ?? 0))").font(.text(14)).foregroundStyle(Color.dim)
            }
        }
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
}

struct GunView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var editing: Gun?
    @State private var upkeep: Upkeep?
    @State private var gear: Gear?

    var body: some View { if let gun = store.diary.gun(id) { content(gun) } else { Color.ground.onAppear { dismiss() } } }

    private func content(_ gun: Gun) -> some View {
        let diary = store.diary, sums = diary.sums(gun), care = diary.upkeep.filter { $0.gunID == id }.sorted { $0.date > $1.date }
        let gear = diary.gear.filter { $0.gunID == id }.sorted { ($0.price ?? 0) > ($1.price ?? 0) }, mine = diary.tally(gun: id, mine: true), jams = diary.jams(gun: id)
        let isCleanToday = care.contains { Calendar.current.isDateInToday($0.date) && $0.kind == "čištění" }
        return Page(spacing: 12, width: Columns.fullWidth) {
            Columns(spacing: 12) { Side(spacing: 12) {
                Card(spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(Num.text(sums.sinceCleaning)).font(.number(44))
                        Text(sums.cleaned.map { "ran od čištění \(Dates.short($0))" } ?? "ran, zatím bez čištění").foregroundStyle(Color.dim)
                    }
                    if let interval = sums.interval, interval > 0 {
                        Meter(part: Double(sums.sinceCleaning) / Double(interval), color: sums.state.color)
                        HStack { Text("Brzy od \(Num.text(Int((Double(interval) * 0.8).rounded(.up))))"); Spacer(); Text("Po termínu od \(Num.text(interval))") }.font(.text(14)).foregroundStyle(Color.dim)
                    }
                    Button(isCleanToday ? "Dnes vyčištěno" : "Vyčištěno dnes") { store.put(\.upkeep, Upkeep(gunID: id)) }.buttonStyle(Main()).disabled(isCleanToday)
                }
                Heading("Střelba")
                Card(padding: 2) {
                    Fact("Ran celkem", Num.text(sums.rounds)); Line()
                    Fact("Moje rány", Num.text(mine.rounds))
                    if let average = mine.average { Line(); Fact("Můj průměr na ránu", Num.text(average, digits: 2, always: true)) }
                    if store.shows(.jams) { Line(); Fact("Závady", jams.isEmpty ? "žádné" : Jam.text(jams), jams.isEmpty ? .ink : .warn) }
                }
                Heading("Údržba") { Button("Přidat servis") { upkeep = Upkeep(gunID: id, kind: "servis") } }
                if !care.isEmpty { Rows(items: care) { item in Button { upkeep = item } label: { Fact(Dates.short(item.date), item.what.isEmpty ? item.kind : item.what) }.buttonStyle(.plain) } }
            }; Side(spacing: 12) {
                if store.shows(.costs) {
                    Heading("Náklady")
                    Card(padding: 2) {
                        Fact("Zbraň", Num.crowns(gun.price ?? 0)); Line()
                        Fact("Příslušenství", Num.crowns(sums.gear)); Line()
                        Fact("Údržba", Num.crowns(sums.upkeep)); Line()
                        Fact("Celkem", Num.crowns(sums.total))
                    }
                }
                if store.shows(.gear) {
                    Heading("Příslušenství") { Button("Přidat") { self.gear = Gear(code: diary.nextGearCode, bought: Date(), gunID: id) } }
                    if !gear.isEmpty { GearRows(items: gear) { self.gear = $0 } }
                }
                if !gun.serial.isEmpty || !gun.notes.isEmpty {
                    Heading("O zbrani")
                    Card(spacing: 8, padding: 10) {
                        if !gun.serial.isEmpty { Fact("Výrobní číslo", gun.serial) }
                        if !gun.notes.isEmpty { Text(gun.notes) }
                    }
                }
            } }
        }
        .navigationTitle(gun.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Upravit") { editing = gun } }
        .sheet(item: $editing) { GunEditor(gun: $0) }
        .sheet(item: $upkeep) { UpkeepEditor(upkeep: $0) }
        .sheet(item: self.$gear) { GearEditor(gear: $0) }
    }
}

private struct GearRows: View {
    @Environment(Store.self) private var store
    let items: [Gear]
    let open: (Gear) -> Void
    var body: some View {
        Rows(items: items) { item in
            Button { open(item) } label: { Fact(item.name.isEmpty ? item.kind : item.name, store.shows(.costs) ? item.price.map(Num.crowns) ?? "" : item.kind) }.buttonStyle(.plain)
        }
    }
}

struct GunEditor: View {
    @Environment(Store.self) private var store
    let gun: Gun
    var saved: (Gun) -> Void = { _ in }

    var body: some View {
        let isNew = store.diary.gun(gun.id) == nil, count = store.diary.sessions.filter { s in s.gunID == gun.id || s.drills.contains { $0.gunID == gun.id } }.count
        Editor(title: isNew ? "Nová zbraň" : "Upravit zbraň", item: gun, canSave: { !($0.maker + $0.model + $0.code).isEmpty }, save: { gun in
            var gun = gun
            if gun.code.isEmpty { gun.code = store.diary.freeGunCode(gun) }
            store.put(\.guns, gun)
            saved(gun)
        }, delete: isNew ? nil : { store.remove(\.guns, gun) }, warning: count == 0 ? "" : "Zbraň je v \(count) sezeních. Zůstanou v deníku, ale bez zbraně.") { $gun in
            Section { TextRow("Výrobce", $gun.maker); TextRow("Model", $gun.model); TextRow("Ráže", $gun.caliber); TextRow("Výrobní číslo", $gun.serial) }
            Section {
                NumberRow("Čistit po", $gun.cleaningInterval, unit: "ranách")
                NumberRow("Rány před deníkem", Binding(get: { gun.roundsBefore == 0 ? nil : gun.roundsBefore }, set: { gun.roundsBefore = max(0, $0 ?? 0) }))
            } footer: { Text("Podle intervalu aplikace upozorní na čištění.") }
            Section {
                NumberRow("Rok pořízení", $gun.year); NumberRow("Cena", $gun.price, unit: "Kč")
                PickRow("Stav", $gun.state, ["aktivní", "v servisu", "prodaná"]); TextRow("Zkratka", $gun.code)
            }
            Section { NoteRow("Poznámka", $gun.notes) }
        }
    }
}

extension Diary {
    /// P10 for a P-10 C, and P10-2 for the next one
    func freeGunCode(_ gun: Gun) -> String {
        let letters = (gun.model.isEmpty ? gun.maker : gun.model).uppercased().filter { $0.isLetter || $0.isNumber }
        let base = letters.isEmpty ? "Z" : String(letters.prefix(4))
        var code = base, n = 2
        while guns.contains(where: { $0.code == code }) { code = "\(base)-\(n)"; n += 1 }
        return code
    }
}

struct UpkeepEditor: View {
    @Environment(Store.self) private var store
    let upkeep: Upkeep

    var body: some View {
        let isNew = !store.diary.upkeep.contains { $0.id == upkeep.id }
        Editor(title: isNew ? "Nová údržba" : "Údržba", item: upkeep, save: { store.put(\.upkeep, $0) }, delete: isNew ? nil : { store.remove(\.upkeep, upkeep) },
               warning: "Počítadlo ran od čištění se vrátí k předchozí údržbě.") { $item in
            Section {
                GunRow(guns: store.diary.guns, id: $item.gunID)
                DatePicker("Datum", selection: $item.date, displayedComponents: .date).foregroundStyle(Color.dim)
                PickRow("Typ", $item.kind, Upkeep.kinds); TextRow("Co se dělalo", $item.what)
            } footer: { Text("Každá údržba vynuluje počítadlo ran od čištění.") }
            Section { TextRow("Díly", $item.parts); NumberRow("Cena", $item.price, unit: "Kč"); TextRow("Provedl", $item.who); NoteRow("Poznámka", $item.notes) }
        }
    }
}

struct GearEditor: View {
    @Environment(Store.self) private var store
    let gear: Gear

    var body: some View {
        let isNew = !store.diary.gear.contains { $0.id == gear.id }
        Editor(title: isNew ? "Nové příslušenství" : "Příslušenství", item: gear, canSave: { !$0.name.isEmpty }, save: { store.put(\.gear, $0) },
               delete: isNew ? nil : { store.remove(\.gear, gear) }) { $item in
            Section { TextRow("Výrobce", $item.maker); TextRow("Model", $item.model); PickRow("Typ", $item.kind, Gear.kinds); GunRow(guns: store.diary.guns, id: $item.gunID) }
            Section { NumberRow("Cena", $item.price, unit: "Kč"); DayRow("Koupeno", $item.bought); TextRow("Obchod", $item.shop); TextRow("Stav", $item.state) }
            Section { NoteRow("Poznámka", $item.notes) }
        }
    }
}
