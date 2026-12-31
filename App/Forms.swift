import SwiftUI

/// A sheet that edits a copy and gives it back only on "Uložit"
struct Editor<Item: Identifiable, Fields: View>: View {
    let title: String
    @State var item: Item
    var canSave: (Item) -> Bool = { _ in true }
    let save: (Item) -> Void
    /// Nil for a new item
    var delete: (() -> Void)?
    var warning = ""
    @ViewBuilder var fields: (Binding<Item>) -> Fields
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    fields($item)
                    if delete != nil { Section { Button("Smazat", role: .destructive) { asking = true } } }
                }
                .listRowBackground(Color.card)
            }
            .paper()
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zrušit") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Uložit") { save(item); dismiss() }.disabled(!canSave(item)) }
            }
            .confirmationDialog("Opravdu smazat?", isPresented: $asking, titleVisibility: .visible) {
                Button("Smazat", role: .destructive) { delete?(); dismiss() }
            } message: { Text(warning) }
        }
        .interactiveDismissDisabled()
    }
}

extension View {
    /// The app's colors behind a form
    func paper() -> some View {
        scrollContentBackground(.hidden).background(Color.ground).font(.text(16)).scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Hotovo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
    }
}

struct TextRow: View {
    let name: String
    @Binding var text: String
    init(_ name: String, _ text: Binding<String>) { self.name = name; _text = text }

    var body: some View {
        HStack {
            Text(name).foregroundStyle(Color.dim)
            TextField(name, text: $text, prompt: Text("doplnit")).multilineTextAlignment(.trailing).autocorrectionDisabled()
        }
    }
}

struct NoteRow: View {
    let name: String
    @Binding var text: String
    init(_ name: String, _ text: Binding<String>) { self.name = name; _text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.text(14)).foregroundStyle(Color.dim)
            TextField(name, text: $text, prompt: Text("doplnit"), axis: .vertical).lineLimit(1...8)
        }
    }
}

struct NumberRow: View {
    let name: String
    @Binding var value: Double?
    var unit = ""
    var isWhole = false
    @State private var text: String
    @FocusState private var isTyping: Bool

    init(_ name: String, _ value: Binding<Double?>, unit: String = "", isWhole: Bool = false) {
        self.name = name; _value = value; self.unit = unit; self.isWhole = isWhole
        _text = State(initialValue: Self.show(value.wrappedValue))
    }

    init(_ name: String, _ value: Binding<Int?>, unit: String = "") {
        self.init(name, Binding(get: { value.wrappedValue.map(Double.init) }, set: { value.wrappedValue = $0.map { Int($0) } }), unit: unit, isWhole: true)
    }

    private static func show(_ value: Double?) -> String { value.map { Num.plain($0).replacingOccurrences(of: ".", with: ",") } ?? "" }

    var body: some View {
        HStack {
            Text(name).foregroundStyle(Color.dim)
            TextField(name, text: $text, prompt: Text("doplnit")).multilineTextAlignment(.trailing).focused($isTyping)
                .keyboardType(isWhole ? .numberPad : .decimalPad)
                .foregroundStyle(text.isEmpty || value != nil ? Color.ink : Color.bad)
            if !unit.isEmpty { Text(unit).foregroundStyle(Color.dim) }
        }
        .onChange(of: text) { _, new in
            let number = Num.parse(new)
            value = isWhole ? number.flatMap { abs($0) < 1e9 ? $0.rounded() : nil } : number
        }
        .onChange(of: value) { _, new in if !isTyping { text = Self.show(new) } }
    }
}

/// The date and a calendar behind it. The system's own button cuts longer dates off.
struct DayButton: View {
    let name: String
    @Binding var date: Date
    @State private var isOpen = false

    var body: some View {
        Button { isOpen = true } label: {
            Text(Dates.short(date)).font(.text(16)).foregroundStyle(Color.ink).fixedSize()
                .padding(.horizontal, 12).frame(minHeight: 36).background(Color.raised, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(.plain).accessibilityLabel("\(name), \(Dates.short(date))")
        .popover(isPresented: $isOpen) {
            DatePicker(name, selection: $date, displayedComponents: .date).datePickerStyle(.graphical).labelsHidden().tint(Color.orange)
                .environment(\.locale, Dates.czech).frame(width: 320, height: 330).padding(12).presentationCompactAdaptation(.popover)
        }
        .onChange(of: date) { isOpen = false }
    }
}

/// A day that has to be filled in
struct DateRow: View {
    let name: String
    @Binding var date: Date
    init(_ name: String, _ date: Binding<Date>) { self.name = name; _date = date }
    var body: some View { HStack { Text(name).foregroundStyle(Color.dim); Spacer(); DayButton(name: name, date: $date) } }
}

/// A day that may be left out
struct DayRow: View {
    let name: String
    @Binding var date: Date?
    init(_ name: String, _ date: Binding<Date?>) { self.name = name; _date = date }

    var body: some View {
        HStack {
            Text(name).foregroundStyle(Color.dim)
            Spacer()
            if let day = date {
                DayButton(name: name, date: Binding(get: { day }, set: { date = $0 }))
                Button { date = nil } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.dim) }
                    .buttonStyle(.plain).accessibilityLabel("Smazat datum")
            } else {
                Button("doplnit") { date = Date() }
            }
        }
    }
}

struct PickRow: View {
    let name: String
    @Binding var text: String
    let options: [String]
    init(_ name: String, _ text: Binding<String>, _ options: [String]) { self.name = name; _text = text; self.options = options }

    var body: some View {
        Picker(name, selection: $text) {
            ForEach(options.contains(text) || text.isEmpty ? options : [text] + options, id: \.self) { Text($0).tag($0) }
            if text.isEmpty { Text("vybrat").tag("") }
        }
        .foregroundStyle(Color.dim)
    }
}

struct GunRow: View {
    let guns: [Gun]
    var none = "bez zbraně"
    @Binding var id: UUID?

    var body: some View {
        Picker("Zbraň", selection: $id) {
            Text(none).tag(UUID?.none)
            ForEach(guns) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        .foregroundStyle(Color.dim)
    }
}

/// Opens the list of calibers
struct CaliberRow: View {
    @Binding var text: String
    var isAmmo = false

    var body: some View {
        NavigationLink { CaliberPicker(text: $text, isAmmo: isAmmo) } label: {
            HStack { Text("Ráže").foregroundStyle(Color.dim); Spacer(); Text(text.isEmpty ? "vybrat" : text).foregroundStyle(text.isEmpty ? Color.link : Color.ink) }
        }
    }
}

struct CaliberPicker: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var text: String
    /// Ammunition is offered for the guns in the diary, the rest only after a tap or a search
    var isAmmo = false
    @State private var search = ""
    @State private var showsAll = false

    var body: some View {
        let typed = search.trimmingCharacters(in: .whitespaces)
        let mine = used.filter { typed.isEmpty || $0.localizedCaseInsensitiveContains(typed) || Caliber.known($0)?.matches(typed) == true }
        List {
            Group {
                if isShort {
                    ForEach(forGuns, id: \.gun.id) { gun, names in Section(gun.name) { ForEach(names, id: \.self) { row($0) } } }
                    Section { Button("Všechny ráže") { showsAll = true }.foregroundStyle(Color.link) }
                } else {
                    if !typed.isEmpty, !(used + Caliber.all.map(\.name)).contains(where: { $0.caseInsensitiveCompare(typed) == .orderedSame }) {
                        Section { row(typed, "použít, jak je napsáno") }
                    }
                    if !mine.isEmpty { Section("V mém deníku") { ForEach(mine, id: \.self) { row($0) } } }
                    ForEach(Caliber.Kind.allCases, id: \.self) { kind in
                        let found = Caliber.all.filter { $0.kind == kind && $0.matches(typed) && !used.contains($0.name) }
                        if !found.isEmpty { Section(kind.rawValue) { ForEach(found) { row($0.name, $0.others.filter { $0.contains(" ") }.prefix(2).joined(separator: ", ")) } } }
                    }
                }
            }
            .listRowBackground(Color.card)
        }
        .scrollContentBackground(.hidden).background(Color.ground).font(.text(16))
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Hledat nebo napsat jinou")
        .autocorrectionDisabled()
        .navigationTitle("Ráže").navigationBarTitleDisplayMode(.inline)
    }

    private var isShort: Bool { isAmmo && !showsAll && search.isEmpty && !forGuns.isEmpty }

    /// Two guns of one caliber are not listed twice
    private var forGuns: [(gun: Gun, names: [String])] {
        var seen = Set<String>()
        return store.diary.guns.filter { $0.state != "prodaná" }.map { gun in (gun, Caliber.choices(for: gun).filter { seen.insert($0).inserted }) }.filter { !$0.1.isEmpty }
    }

    /// Those of the guns first
    private var used: [String] {
        var seen = Set<String>()
        return (store.diary.guns.map(\.caliber) + store.diary.ammo.map(\.caliber)).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private func row(_ name: String, _ more: String = "") -> some View {
        let isChosen = name == text || !text.isEmpty && Caliber.known(text)?.name == name
        return Button { text = name; dismiss() } label: {
            HStack(spacing: 10) {
                Text(name).font(.text(17, .semibold)).foregroundStyle(Color.ink)
                Text(more).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1)
                Spacer()
                if isChosen { Image(systemName: "checkmark").foregroundStyle(Color.link) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
