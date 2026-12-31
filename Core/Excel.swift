import Foundation

/// Reads and writes the diary as the workbook "Střelecký deník"
enum Excel {
    struct Result {
        var diary: Diary
        /// What did not add up, for the user to look at
        var remarks: [String]
    }

    enum Problem: LocalizedError {
        case notADiary, unreadable
        var errorDescription: String? {
            switch self {
            case .notADiary: "V souboru nejsou listy střeleckého deníku (Střelba, Drilly, Zbraně…)."
            case .unreadable: "Soubor se nepodařilo přečíst. Je to sešit Excelu (.xlsx)?"
            }
        }
    }

    // MARK: Reading

    /// A row with its cells by the name of the column
    private struct Row {
        let number: Int, cells: [String: Sheet.Cell]
        subscript(_ name: String) -> Sheet.Cell {
            let key = Excel.key(name)
            // "Chyby (anticipation/…)" is found as "Chyby"
            return cells[key] ?? cells.filter { $0.key.hasPrefix(key + " (") }.min { $0.key < $1.key }?.value ?? .empty
        }
        /// "-" means nothing in the spreadsheet
        func text(_ name: String) -> String { let text = self[name].string; return ["-", "–"].contains(text) ? "" : text }
    }

    private static func key(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private static func rows(_ sheets: [Sheet], _ name: String) -> [Row] {
        guard let sheet = sheets.first(where: { key($0.name) == key(name) }), let head = sheet.rows.first else { return [] }
        return sheet.rows.enumerated().dropFirst().compactMap { index, cells in
            var named: [String: Sheet.Cell] = [:]
            for (title, cell) in zip(head, cells) where cell != .empty && title != .empty && named[key(title.string)] == nil {
                named[key(title.string)] = cell
            }
            // the second row of Střelba only explains the columns
            return named.isEmpty || named.values.contains { $0.string.hasPrefix("←") } ? nil : Row(number: index + 1, cells: named)
        }
    }

    static func read(_ data: Data) throws -> Result {
        let sheets: [Sheet]
        do { sheets = try Workbook.read(data) } catch { throw Problem.unreadable }
        let names = Set(sheets.map { key($0.name) })
        guard !names.isDisjoint(with: ["střelba", "drilly", "zbraně", "střelivo"]) else { throw Problem.notADiary }

        var diary = Diary(), remarks: [String] = []

        for row in rows(sheets, "Zbraně") where !row.text("zbraň_id").isEmpty {
            diary.guns.append(Gun(code: row.text("zbraň_id"), maker: row.text("Výrobce"), model: row.text("Model"), caliber: row.text("Ráže"),
                                  serial: row.text("Sériové č."), year: row["Rok pořízení"].int, price: row["Cena Kč"].double,
                                  roundsBefore: row["Nástřel počáteční"].int ?? 0, cleaningInterval: row["Interval čištění (ks)"].int,
                                  state: row.text("Stav").isEmpty ? "aktivní" : row.text("Stav"), notes: row.text("Poznámka")))
        }
        func gun(_ code: String, _ sheet: String, _ row: Row) -> UUID? {
            guard !code.isEmpty else { return nil }
            if let gun = diary.guns.first(where: { $0.code == code }) { return gun.id }
            remarks.append("\(sheet), řádek \(row.number): zbraň \(code) není v listu Zbraně, přidal jsem ji.")
            diary.guns.append(Gun(code: code))
            return diary.guns.last?.id
        }

        var lots: [String: UUID] = [:]
        for row in rows(sheets, "Střelivo") where !row.text("ammo_id").isEmpty {
            let lot = Ammo(code: row.text("ammo_id"), bought: row["Datum nákupu"].day, maker: row.text("Výrobce"), bullet: row.text("Typ střely"),
                           caliber: row.text("Ráže"), grains: row["gr"].double, lot: row.text("Lot/šarže"), count: row["Ks zakoupeno"].int ?? 0,
                           price: row["Cena celkem Kč"].double, notes: row.text("Poznámky"))
            diary.ammo.append(lot)
            if let limit = row["Upozornit pod (ks)"].int, limit > 0 { diary.limits[lot.kind] = limit }
            // the drills name a lot by its description; "-" as a lot is part of it
            var asWritten = lot
            asWritten.lot = row["Lot/šarže"].string
            for name in [asWritten.excelName, row["Popis (auto)"].string] where !name.isEmpty && lots[name] == nil { lots[name] = lot.id }
        }

        for row in rows(sheets, "Střelnice") where !row.text("Název").isEmpty {
            diary.ranges.append(Place(name: row.text("Název"), kind: row.text("Typ poplatku").isEmpty ? "per-visit" : row.text("Typ poplatku"),
                                      passPrice: row["Cena permanentky Kč"].double, visitPrice: row["Standardní per-visit Kč"].double,
                                      from: row["Platnost od"].day, to: row["Platnost do"].day, notes: row.text("Poznámka")))
        }
        for row in rows(sheets, "Střelci") where !row.text("Jméno").isEmpty && !isMe(row.text("Jméno")) {
            diary.shooters.append(Shooter(name: row.text("Jméno"), kind: row.text("Typ"), notes: row.text("Poznámka")))
        }
        for row in rows(sheets, "Doklady") where !row.text("Název").isEmpty {
            guard let until = row["Platnost do"].day else { continue }
            diary.papers.append(Paper(name: row.text("Název"), until: until, days: row["Připomenout dní předem"].int ?? 60, notes: row.text("Poznámka")))
        }
        for row in rows(sheets, "Terče") where !row.text("target_id").isEmpty { diary.targets.append(target(row)) }

        for row in rows(sheets, "Údržba") where !row.text("zbraň_id").isEmpty {
            guard let date = row["Datum"].day else { remarks.append("Údržba, řádek \(row.number): chybí datum, vynechal jsem ho."); continue }
            diary.upkeep.append(Upkeep(gunID: gun(row.text("zbraň_id"), "Údržba", row), date: date, kind: row.text("Typ").isEmpty ? "čištění" : row.text("Typ"),
                                       what: row.text("Popis úkonu"), parts: row.text("Spotřebované díly"), price: row["Cena Kč"].double,
                                       who: row.text("Provedl"), notes: row.text("Poznámka")))
        }
        for row in rows(sheets, "Příslušenství") where !(row.text("Model") + row.text("Výrobce") + row.text("prislusenstvi_id")).isEmpty {
            diary.gear.append(Gear(code: row.text("prislusenstvi_id"), bought: row["Datum nákupu"].day, kind: row.text("Typ").isEmpty ? "jiné" : row.text("Typ"),
                                   maker: row.text("Výrobce"), model: row.text("Model"), gunID: gun(row.text("Pro zbraň"), "Příslušenství", row),
                                   price: row["Cena Kč"].double, shop: row.text("Místo nákupu"), state: row.text("Stav"), notes: row.text("Poznámka")))
        }

        for row in rows(sheets, "Střelba") where !row.text("session_id").isEmpty {
            guard let date = row["Datum"].day else { remarks.append("Střelba, řádek \(row.number): chybí datum, sezení jsem vynechal."); continue }
            var session = Session(code: row.text("session_id"), date: date, gunID: gun(row.text("Zbraň"), "Střelba", row), goal: row.text("Cíl tréninku"))
            let place = row.text("Místo")
            if !place.isEmpty {
                if !diary.ranges.contains(where: { $0.name == place }) { diary.ranges.append(Place(name: place)) }
                session.placeID = diary.ranges.first { $0.name == place }?.id
            }
            session.minutes = row["Doba (min)"].int
            session.lane = row["Dráha (m)"].int
            session.temperature = row["Teplota °C"].double
            session.wind = row.text("Vítr")
            session.light = row.text("Světlo")
            session.fee = row["Poplatek Kč"].double.flatMap { $0 == 0 ? nil : $0 }
            session.focus = rating(row["Focus 1–5"]); session.fitness = rating(row["Fyzička 1–5"]); session.satisfaction = rating(row["Spokojenost 1–5"])
            session.mistakes = row.text("Chyby").isEmpty ? [] : [row.text("Chyby")]
            session.drift = Drift(excel: row.text("Dominantní odhoz"))
            session.malfunctions = row.text("Závady")
            session.dry = key(row.text("Na sucho")) == "ano"
            session.worked = row.text("Fungovalo"); session.improve = row.text("Zlepšit"); session.next = row.text("Příště"); session.notes = row.text("Poznámky")
            diary.sessions.append(session)
        }

        let zones = [11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0]
        for row in rows(sheets, "Drilly") where !row.text("session_id").isEmpty {
            let code = row.text("session_id"), place = "Drill \(code)/\(row.text("Drill #"))"
            guard let at = diary.sessions.firstIndex(where: { $0.code == code }) else {
                remarks.append("\(place): sezení \(code) neexistuje, drill jsem vynechal."); continue
            }
            var drill = Drill(name: row.text("Drill / cvičení"), distance: row["Vzd m"].string, rounds: row["Ran"].int ?? 0, typedHits: row["Hity"].int,
                              seconds: row["Čas s"].double, diagnosis: row.text("Diagnostika konkrétně"), notes: row.text("Poznámky"))
            let gunID = gun(row.text("Zbraň"), "Drilly", row)
            drill.gunID = gunID == diary.sessions[at].gunID ? nil : gunID
            let lot = row["Střelivo"].string
            if !["", "-"].contains(lot) {
                drill.ammoID = lots[lot]
                if drill.ammoID == nil { remarks.append("\(place): střelivo „\(lot)“ není ve skladu, neodečte se.") }
            }
            let name = row.text("Střelec")
            if !isMe(name) {
                if !diary.shooters.contains(where: { $0.name == name }) { diary.shooters.append(Shooter(name: name)) }
                drill.shooterID = diary.shooters.first { $0.name == name }?.id
            }
            drill.jams = row.text("Závady").split(separator: ",").compactMap { Jam(rawValue: $0.trimmingCharacters(in: .whitespaces)) }
            let target = row.text("Terč")
            if !target.isEmpty {
                if !diary.targets.contains(where: { $0.code == target }) { diary.targets.append(Target(code: target, name: target)) }
                drill.targetID = diary.targets.first { $0.code == target }?.id
            }
            for zone in zones { drill.shots += [Shot](repeating: Shot(zone: zone), count: min(500, max(0, row["Z\(zone)"].int ?? 0))) }
            let count = drill.shots.count
            if count > 0, count != drill.rounds { remarks.append("\(place): \(drill.rounds) ran, ale \(count) zapsaných zón.") }
            if count == drill.rounds, let typed = drill.typedHits, let hits = drill.hits, typed != hits {
                remarks.append("\(place): zapsáno \(typed) zásahů, podle zón jich je \(hits).")
            }
            diary.sessions[at].drills.append(drill)
        }
        for i in diary.sessions.indices {
            diary.sessions[i].ammoID = diary.sessions[i].drills.last?.ammoID
            diary.sessions[i].targetID = diary.sessions[i].drills.last?.targetID
        }
        return Result(diary: diary, remarks: remarks)
    }

    private static func isMe(_ name: String) -> Bool { ["", "já", "ja"].contains(name.lowercased()) }
    private static func rating(_ cell: Sheet.Cell) -> Int? { cell.int.flatMap { (1...5).contains($0) ? $0 : nil } }

    private static func target(_ row: Row) -> Target {
        let name = row.text("Název"), kind = row.text("Typ"), plain = key(name)
        var target = Target()
        // well-known targets get their picture
        if plain.contains("ležící figura") { target = Target.catalogue[0] } else if plain.contains("50/20") { target = Target.catalogue[plain.contains("neg") ? 3 : 2] }
        target.id = UUID()
        target.code = row.text("target_id"); target.name = name; target.kind = kind
        target.use = row.text("Použití"); target.notes = row.text("Poznámka")
        if target.picture == .none { target.hasInnerTen = kind.contains("11") || row["Max zóna"].int == 11 }
        return target
    }

    // MARK: Writing

    static func write(_ diary: Diary) -> Data {
        func text(_ value: String) -> Sheet.Cell { value.isEmpty ? .empty : .text(value) }
        func number(_ value: Double?) -> Sheet.Cell { value.map { .number($0) } ?? .empty }
        func whole(_ value: Int?) -> Sheet.Cell { value.map { .number(Double($0)) } ?? .empty }
        func day(_ value: Date?) -> Sheet.Cell { value.map { .date($0) } ?? .empty }
        func sheet(_ name: String, _ head: [String], _ rows: [[Sheet.Cell]]) -> Sheet { Sheet(name: name, rows: [head.map { .text($0) }] + rows) }
        /// Two lots may have the same description, which must stay a key here
        var lotNames: [UUID: String] = [:], taken = Set<String>()
        for lot in diary.ammo {
            var name = lot.excelName, n = 2
            while !taken.insert(name).inserted { name = "\(lot.excelName) (\(n))"; n += 1 }
            lotNames[lot.id] = name
        }
        let targetCodes = Dictionary(diary.targets.map { ($0.id, $0.code.isEmpty ? $0.name : $0.code) }, uniquingKeysWith: { a, _ in a })
        func gunCode(_ id: UUID?) -> String { diary.gun(id)?.code ?? "" }
        let zones = [11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0]
        let sessions = diary.sessions.sorted { ($0.date, $0.code) < ($1.date, $1.code) }

        let shooting = sessions.map { s -> [Sheet.Cell] in
            let all = diary.tally(s, mine: false), mine = diary.tally(s, mine: true)
            let used = diary.ammo.filter { lot in s.drills.contains { $0.ammoID == lot.id } }
            var row: [Sheet.Cell] = [text(s.code), day(s.date), text(diary.place(s.placeID)?.name ?? ""), text(gunCode(s.gunID)), text(s.goal)]
            row += [whole(s.minutes), whole(s.lane), number(s.temperature), text(s.wind), text(s.light)]
            row += [text(used.compactMap { lotNames[$0.id] }.joined(separator: "\n")), text(used.map(\.lot).filter { !$0.isEmpty }.joined(separator: "\n"))]
            row += [whole(all.rounds), number(s.fee), number(diary.passShare(s)), number(all.ammoCost), number(diary.cost(s))]
            row += [whole(all.rounds), whole(mine.rounds), whole(all.rounds - mine.rounds), whole(mine.hits), number(mine.hitRate)]
            row += [whole(s.focus), whole(s.fitness), whole(s.satisfaction), text(s.mistakes.joined(separator: ", ")), text(s.drift?.excel ?? "")]
            row += [text(s.malfunctions), text(s.worked), text(s.improve), text(s.next), text(s.notes), text(s.dry ? "ano" : "")]
            return row
        }
        let drills = sessions.flatMap { s in
            s.drills.enumerated().map { i, d -> [Sheet.Cell] in
                var row: [Sheet.Cell] = [text(s.code), whole(i + 1), text(d.name), Num.parse(d.distance).map { .number($0) } ?? text(d.distance)]
                row += [whole(d.rounds), whole(d.hits), number(d.hits.flatMap { d.rounds > 0 ? Double($0) / Double(d.rounds) : nil })]
                row += [number(d.seconds), whole(d.points), text(gunCode(diary.gun(of: d, in: s))), text(diary.shooter(d.shooterID)?.name ?? "já")]
                row += [text(d.diagnosis), text(d.notes), text(d.targetID.flatMap { targetCodes[$0] } ?? "")]
                row += zones.map { zone in whole(d.shots.filter { $0.zone == zone }.count).nonzero }
                row += [whole(d.points), number(diary.tally([d]).ammoCost), text(d.ammoID.flatMap { lotNames[$0] } ?? "")]
                row += [text(d.jams.map(\.rawValue).joined(separator: ", "))]
                return row
            }
        }
        let guns = diary.guns.map { g -> [Sheet.Cell] in
            let sums = diary.sums(g)
            let state = switch sums.state { case .overdue: "PO TERMÍNU"; case .soon: "BRZY"; case .clean: "OK"; case nil: "" }
            var row: [Sheet.Cell] = [text(g.code), text(g.maker), text(g.model), text(g.caliber), text(g.serial), whole(g.year), number(g.price)]
            row += [whole(g.roundsBefore), whole(sums.rounds - g.roundsBefore), whole(sums.rounds), whole(g.cleaningInterval), day(sums.cleaned)]
            row += [whole(sums.sinceCleaning), text(state), number(sums.gear), number(sums.upkeep), number(sums.total), text(g.state), text(g.notes)]
            return row
        }
        return Workbook.write([
            sheet("Střelba", ["session_id", "Datum", "Místo", "Zbraň", "Cíl tréninku", "Doba (min)", "Dráha (m)", "Teplota °C", "Vítr", "Světlo", "Střelivo",
                              "Lot/šarže", "Ks vystřeleno", "Poplatek Kč", "Permanentka share Kč", "Cena střeliva Kč", "Náklady celkem Kč", "Total ran",
                              "Moje ran", "Hosté ran", "Total hity (moje)", "Hit % (moje)", "Focus 1–5", "Fyzička 1–5", "Spokojenost 1–5", "Chyby",
                              "Dominantní odhoz", "Závady", "Fungovalo", "Zlepšit", "Příště", "Poznámky", "Na sucho"], shooting),
            sheet("Drilly", ["session_id", "Drill #", "Drill / cvičení", "Vzd m", "Ran", "Hity", "Hit %", "Čas s", "Score", "Zbraň", "Střelec",
                             "Diagnostika konkrétně", "Poznámky", "Terč"] + zones.map { "Z\($0)" } + ["Score zóny", "Cena drillu Kč", "Střelivo", "Závady"], drills),
            sheet("Zbraně", ["zbraň_id", "Výrobce", "Model", "Ráže", "Sériové č.", "Rok pořízení", "Cena Kč", "Nástřel počáteční", "Nástřel z deníku",
                             "Nástřel celkem", "Interval čištění (ks)", "Datum poslední údržby", "Nástřel od posl. údržby", "Status údržby",
                             "Investice do příslušenství Kč", "Investice do údržby Kč", "TCO zbraně Kč", "Stav", "Poznámka"], guns),
            sheet("Střelivo", ["ammo_id", "Datum nákupu", "Výrobce", "Typ střely", "Ráže", "gr", "Lot/šarže", "Ks zakoupeno", "Cena celkem Kč",
                               "Cena za ks Kč", "Spotřebováno", "Skladem", "Popis (auto)", "Poznámky", "Upozornit pod (ks)"], diary.ammo.map { a in
                [text(a.code), day(a.bought), text(a.maker), text(a.bullet), text(a.caliber), number(a.grains), text(a.lot), whole(a.count), number(a.price),
                 number(a.pricePerRound), whole(diary.used(a)), whole(diary.left(a)), text(lotNames[a.id] ?? ""), text(a.notes), whole(diary.limits[a.kind])]
            }),
            sheet("Údržba", ["zbraň_id", "Datum", "Typ", "Popis úkonu", "Spotřebované díly", "Cena Kč", "Provedl", "Poznámka"], diary.upkeep.map { u in
                [text(gunCode(u.gunID)), day(u.date), text(u.kind), text(u.what), text(u.parts), number(u.price), text(u.who), text(u.notes)]
            }),
            sheet("Příslušenství", ["prislusenstvi_id", "Datum nákupu", "Typ", "Výrobce", "Model", "Pro zbraň", "Cena Kč", "Místo nákupu", "Stav",
                                    "Poznámka"], diary.gear.map { g in
                [text(g.code), day(g.bought), text(g.kind), text(g.maker), text(g.model), text(gunCode(g.gunID)), number(g.price), text(g.shop), text(g.state), text(g.notes)]
            }),
            sheet("Střelci", ["Jméno", "Typ", "Poznámka"], [[.text("já"), .text("majitel"), .empty]] + diary.shooters.map { [text($0.name), text($0.kind), text($0.notes)] }),
            sheet("Terče", ["target_id", "Název", "Typ", "Max zóna", "Použití", "Poznámka"], diary.targets.map { t in
                [text(targetCodes[t.id] ?? ""), text(t.name), text(t.kind), whole(t.zones.first), text(t.use), text(t.notes)]
            }),
            sheet("Doklady", ["Název", "Platnost do", "Připomenout dní předem", "Poznámka"], diary.papers.map { [text($0.name), day($0.until), whole($0.days), text($0.notes)] }),
            sheet("Střelnice", ["Název", "Typ poplatku", "Cena permanentky Kč", "Standardní per-visit Kč", "Platnost od", "Platnost do", "Počet návštěv",
                                "Cena za návštěvu Kč", "Poznámka"], diary.ranges.map { p in
                [text(p.name), text(p.kind), number(p.passPrice), number(p.visitPrice), day(p.from), day(p.to), whole(diary.visits(p.id)),
                 number(p.passPrice.map { $0 / Double(max(1, diary.visits(p.id))) }), text(p.notes)]
            }),
        ])
    }
}

private extension Sheet.Cell {
    /// No zero where the spreadsheet leaves a zone empty
    var nonzero: Sheet.Cell { self == .number(0) ? .empty : self }
}
