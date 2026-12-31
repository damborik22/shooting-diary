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
