import SwiftUI

struct StatsView: View {
    @Environment(Store.self) private var store
    @State private var mine = true

    var body: some View {
        let diary = store.diary, shown = mine || !store.shows(.shooters)
        let total = diary.tally(diary.live.flatMap(\.drills).filter { !shown || $0.shooterID == nil }), averages = diary.averages(mine: shown)
        NavigationStack {
            Page(width: Columns.fullWidth) {
                Title("Statistiky")
                if diary.sessions.isEmpty {
                    Card(spacing: 8) { Text("Zatím není co počítat").font(.text(20, .bold)); Text("Statistiky se objeví po prvním sezení.").foregroundStyle(Color.dim) }
                }
                if store.shows(.shooters), !diary.shooters.isEmpty { Switch(options: [(true, "Já"), (false, "Všichni")], value: $mine) }
                Columns { Side {
                    HStack(spacing: 8) {
                        Figure(Num.text(diary.sessions.count), Num.count(diary.sessions.count, "sezení", "sezení", "sezení").split(separator: "\u{a0}").last.map(String.init) ?? "")
                        Figure(Num.text(total.rounds), shown ? "mých ran" : "ran")
                        Figure(total.average.map { Num.text($0, digits: 2, always: true) } ?? "–", "na ránu")
                    }
                    .padding(.horizontal, 4)
                    if diary.sessions.flatMap(\.drills).flatMap(\.shots).contains(where: { $0.x != nil }) {
                        NavigationLink { ShotsView() } label: {
                            HStack { Image(systemName: "target"); Text("Všechny rány na jednom terči").font(.text(16, .semibold)); Spacer(); Image(systemName: "chevron.right").foregroundStyle(Color.dim) }
                                .padding(16).background(Color.card, in: .rect(cornerRadius: 16)).contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                    if !averages.isEmpty {
                        Heading("Body na ránu podle vzdálenosti")
                        Card(spacing: 8, padding: 12) { ForEach(averages, id: \.distance) { bar(Drill.metres($0.distance), $0.tally) } }
                    }
                    guns
                }; Side {
                    if store.shows(.shooters), !diary.shooters.isEmpty { shooters }
                    if store.shows(.costs) { spending }
                    if store.shows(.ratings) { ratings }
                } }
            }
            .tabRoot("Statistiky")
        }
    }

    private func bar(_ name: String, _ tally: Tally) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.number(17)).lineLimit(1).minimumScaleFactor(0.6).frame(width: 52, alignment: .leading)
            Meter(part: (tally.average ?? 0) / 10, height: 22)
            Text(Num.text(tally.average ?? 0, digits: 2, always: true)).font(.number(18)).frame(width: 42, alignment: .trailing)
            Text(Num.rounds(tally.scored)).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.7).frame(width: 60, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func line(_ name: String, _ tally: Tally, _ extra: String = "") -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.text(16, .semibold))
                Text([Num.rounds(tally.rounds), tally.hitRate.map { "\(Int(($0 * 100).rounded()))\u{a0}% zásahů" } ?? "", extra].filter { !$0.isEmpty }.joined(separator: ", ")).font(.text(14)).foregroundStyle(Color.dim)
            }
            Spacer()
            if let average = tally.average { Text(Num.text(average, digits: 2, always: true)).font(.number(20)) }
        }
        .frame(minHeight: 56).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var guns: some View {
        let shown = mine || !store.shows(.shooters)
        if !store.diary.guns.isEmpty {
            Heading("Podle zbraně") { Text("na ránu").foregroundStyle(Color.dim) }
            Rows(items: store.diary.guns) { gun in
                let jams = store.diary.jams(gun: gun.id).count
                line(gun.name, store.diary.tally(gun: gun.id, mine: shown), store.shows(.jams) && jams > 0 ? Num.count(jams, "závada", "závady", "závad") : "")
            }
        }
    }

    private var shooters: some View {
        VStack(alignment: .leading, spacing: 14) {
            Heading("Podle střelce") { Text("na ránu").foregroundStyle(Color.dim) }
            Card(padding: 2) {
                line("Já", store.diary.tally(shooter: nil), cost(nil))
                ForEach(store.diary.shooters) { person in Line(); line(person.name, store.diary.tally(shooter: person.id), cost(person.id)) }
            }
        }
    }

    private func cost(_ id: UUID?) -> String { store.shows(.costs) ? Num.crowns(store.diary.tally(shooter: id).ammoCost) : "" }

    @ViewBuilder private var spending: some View {
        let sum = store.diary.spending, live = store.diary.live.filter { !$0.drills.isEmpty }
        let items = [("Zbraně", sum.guns), ("Příslušenství", sum.gear), ("Střelivo", sum.ammo), ("Údržba", sum.upkeep), ("Permanentky a poplatky", sum.ranges)].filter { $0.1 > 0 }
        if sum.total > 0 {
            Heading("Utraceno od začátku") { Text(Num.crowns(sum.total)).font(.number(18)).foregroundStyle(Color.ink) }
            Card(spacing: 14, padding: 14) {
                ForEach(items, id: \.0) { name, value in
                    VStack(spacing: 6) {
                        HStack { Text(name); Spacer(); Text(Num.crowns(value)).font(.number(17)) }
                        Meter(part: value / (items.map(\.1).max() ?? 1), color: .dim)
                    }
                    .accessibilityElement(children: .combine)
                }
                if !live.isEmpty {
                    Text("Jedno sezení stojí v průměru \(Num.crowns(live.map(store.diary.cost).reduce(0, +) / Double(live.count))).").font(.text(14)).foregroundStyle(Color.dim)
                }
            }
        }
    }

    @ViewBuilder private var ratings: some View {
        let all = [("Soustředění", store.diary.rating(\.focus)), ("Fyzička", store.diary.rating(\.fitness)), ("Spokojenost", store.diary.rating(\.satisfaction))]
        if all.contains(where: { $0.1 != nil }) {
            Heading("Průměr hodnocení") { Text("z 5").foregroundStyle(Color.dim) }
            Card(padding: 12) { HStack(spacing: 8) { ForEach(all, id: \.0) { name, value in Figure(value.map { Num.text($0, digits: 1, always: true) } ?? "–", name, size: 24) } } }
        }
    }
}

/// Every shot from many drills on one picture
struct ShotsView: View {
    @Environment(Store.self) private var store
    @State private var targetID: UUID?
    @State private var gunID: UUID?
    @State private var days = 0

    var body: some View {
        let targets = store.diary.targets.filter { target in target.canTap && !store.diary.shots(on: target.id).isEmpty }
        let target = targets.first { $0.id == targetID } ?? targets.max { store.diary.shots(on: $0.id).count < store.diary.shots(on: $1.id).count }
        Page(width: Columns.fullWidth) {
            Columns(isFlipped: true) { Side {
                Switch(options: [(0, "Vše"), (365, "Rok"), (90, "3 měsíce"), (30, "Měsíc")], value: $days)
                if let target {
                    if targets.count > 1 { Flow { ForEach(targets) { item in Chip(title: item.name, isOn: item.id == target.id) { targetID = item.id } } } }
                    if store.diary.guns.count > 1 {
                        Flow {
                            Chip(title: "Všechny zbraně", isOn: gunID == nil) { gunID = nil }
                            ForEach(store.diary.guns) { gun in Chip(title: gun.model.isEmpty ? gun.name : gun.model, isOn: gunID == gun.id) { gunID = gun.id } }
                        }
                    }
                }
            }; Side {
                if let target {
                    let shots = store.diary.shots(on: target.id, gun: gunID, since: days == 0 ? nil : Date(timeIntervalSinceNow: -Double(days) * 86400))
                    TargetPicture(target: target, shots: shots, dot: shots.count > 100 ? 6 : 9, shows: false).clipShape(.rect(cornerRadius: 16))
                    Card(padding: 2) {
                        Fact("Rány na terči", Num.text(shots.count))
                        if let group = ShotGroup(shots, on: target) {
                            Line(); Fact("Střed", group.text.replacingOccurrences(of: "Střed skupiny: ", with: ""))
                            Line(); Fact("Nejčastěji", group.drift == .center ? "na střed" : "táhneš \(group.drift.name)", group.drift == .center ? .good : .warn)
                        }
                    }
                    Text("Počítají se jen tvoje rány, které jsi zapsal klepnutím do terče.").font(.text(14)).foregroundStyle(Color.dim)
                }
            } }
        }
        .navigationTitle("Všechny rány").navigationBarTitleDisplayMode(.inline)
    }
}
