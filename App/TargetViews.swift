import SwiftUI

extension Target {
    var subtitle: String {
        guard let top = zones.first(where: { $0 < 11 }), let low = zones.last else { return kind }
        return [kind, "\(low) až \(top)\(hasInnerTen ? " a X" : "")"].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// My targets, ready-made ones, and new ones from a photo
struct TargetPicker: View {
    @Environment(\.dismiss) private var dismiss
    var selected: UUID?
    let choose: (UUID?) -> Void

    var body: some View {
        NavigationStack {
            TargetGallery(selected: selected) { choose($0.id); dismiss() }
                .navigationTitle("Vybrat terč").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Zavřít") { dismiss() } }
                    if selected != nil { ToolbarItem(placement: .topBarTrailing) { Button("Bez terče") { choose(nil); dismiss() } } }
                }
        }
    }
}

struct TargetGallery: View {
    @Environment(Store.self) private var store
    var selected: UUID?
    /// Nil opens the target instead, to change it
    var choose: ((Target) -> Void)?
    @State private var editing: Target?
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var columns: [GridItem] {
        sizeClass == .regular ? [GridItem(.adaptive(minimum: 170), spacing: 8, alignment: .top)] : Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .top), count: 3)
    }

    var body: some View {
        let mine = store.diary.targets, known = Set(mine.map { $0.kind + "|" + $0.picture.rawValue })
        let others = Target.catalogue.filter { !known.contains($0.kind + "|" + $0.picture.rawValue) }
        Page(width: Columns.fullWidth) {
            Heading("Moje terče")
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(mine) { target in
                    Button { if let choose { choose(target) } else { editing = target } } label: { tile(target, isOn: target.id == selected) }
                        .contextMenu { Button("Upravit", systemImage: "pencil") { editing = target } }
                }
                PhotoButton { image in
                    guard let name = store.add(image) else { return }
                    editing = Target(code: store.diary.nextTargetCode, picture: .photo, photo: name, aspect: image.size.height / max(1, image.size.width), radius: 0.4)
                } label: { adder("camera", "Přidat z fotky") }
                Button { editing = Target(code: store.diary.nextTargetCode) } label: { adder("plus", "Bez obrázku") }
            }
            if !others.isEmpty {
                Heading("Hotové terče") { Text("klepnutím přidáš").foregroundStyle(Color.dim) }
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(others) { target in
                        Button {
                            var copy = target
                            copy.id = UUID()
                            copy.code = store.diary.nextTargetCode
                            store.put(\.targets, copy)
                            choose?(copy)
                        } label: { tile(target, isOn: false) }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .sheet(item: $editing) { target in TargetEditor(target: target) { choose?($0) } }
    }

    private func tile(_ target: Target, isOn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Color.clear.aspectRatio(1, contentMode: .fit).overlay { TargetPicture(target: target) }.clipShape(.rect(cornerRadius: 10)).padding(.bottom, 5)
            Text(target.name).font(.text(14, .semibold)).lineLimit(2, reservesSpace: true)
            Text(target.subtitle).font(.text(13)).foregroundStyle(Color.dim).lineLimit(1)
        }
        .padding(8).background(Color.card, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(isOn ? Color.orange : Color.clear, lineWidth: 2)).contentShape(.rect)
        .accessibilityElement(children: .combine).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func adder(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 8) { Image(systemName: icon).font(.system(size: 26)); Text(title).font(.text(14, .semibold)).multilineTextAlignment(.center) }
            .foregroundStyle(Color.link).frame(maxWidth: .infinity, minHeight: 150)
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.hairline)).contentShape(.rect)
    }
}

struct TargetEditor: View {
    @Environment(Store.self) private var store
    let target: Target
    var saved: (Target) -> Void = { _ in }

    var body: some View {
        let isNew = store.diary.target(target.id) == nil, count = store.diary.sessions.flatMap(\.drills).filter { $0.targetID == target.id }.count
        Editor(title: isNew ? "Nový terč" : "Upravit terč", item: target, canSave: { !$0.name.isEmpty }, save: { store.put(\.targets, $0); saved($0) },
               delete: isNew ? nil : { store.remove(\.targets, target) }, warning: count == 0 ? "" : "Terč je u \(count) drillů. Body jim zůstanou, obrázek ne.") { $item in
            if item.picture == .photo {
                Section {
                    RingFitter(target: $item).listRowInsets(EdgeInsets())
                } footer: { Text("Posuň oranžové body na střed a na okraj největšího kruhu.") }
            } else if item.picture == .none {
                Section {
                    PhotoButton { image in
                        guard let name = store.add(image) else { return }
                        item.picture = .photo; item.photo = name; item.radius = 0.4
                        item.aspect = image.size.height / max(1, image.size.width)
                    } label: { Label("Přidat fotku terče", systemImage: "camera").foregroundStyle(Color.link) }
                } footer: { Text("S fotkou můžeš klepat přímo do terče.") }
            }
            Section { TextRow("Název", $item.name); TextRow("Typ", $item.kind) }
            Section {
                NumberRow(item.picture == .prone ? "Šířka figury" : "Průměr největšího kruhu", width($item), unit: "mm")
            } footer: { Text("Podle rozměru aplikace počítá milimetry a zásahy, které se dotkly čáry.") }
            if item.picture == .photo || item.picture == .none {
                Section("Zóny") {
                    Stepper("Nejvyšší kruh: \(item.topZone)", value: $item.topZone, in: item.lowZone...10)
                    Stepper("Nejnižší kruh: \(item.lowZone)", value: $item.lowZone, in: 1...item.topZone)
                    Toggle("Vnitřní desítka (X)", isOn: $item.hasInnerTen).tint(Color.orange)
                    Stepper(item.restZone.map { "Zbytek terče: \($0)" } ?? "Zbytek terče: mimo", value: Binding(get: { item.restZone ?? 0 }, set: { item.restZone = $0 == 0 ? nil : $0 }), in: 0...max(1, item.lowZone - 1))
                    if item.picture == .photo {
                        Toggle("Nejmenší kruh má jinou šířku", isOn: Binding(get: { item.bull != nil }, set: { item.bull = $0 ? item.radius / Double(item.topZone - item.lowZone + 1) : nil })).tint(Color.orange)
                    }
                }
            }
            Section { NoteRow("Poznámka", $item.notes) }
        }
    }

    /// The picture is wider than the ring that is easy to measure
    private func width(_ item: Binding<Target>) -> Binding<Double?> {
        Binding(get: { item.wrappedValue.widthMM.map { ($0 * item.wrappedValue.radius * 2).rounded() } },
                set: { new in item.wrappedValue.widthMM = new.flatMap { $0 > 0 ? $0 / (item.wrappedValue.radius * 2) : nil } })
    }
}

/// Handles to drag on the photo of a target
private struct RingFitter: View {
    @Binding var target: Target
    /// The measured ring stays as wide as it was while its handle moves
    @State private var ringMM: Double?

    var body: some View {
        TargetPicture(target: target)
            .overlay {
                GeometryReader { space in
                    let w = space.size.width, h = space.size.height, x = target.centerX * w, y = target.centerY * h
                    ForEach(target.rings, id: \.zone) { ring in
                        Circle().stroke(Color.orange.opacity(ring.zone == target.lowZone ? 1 : 0.6), lineWidth: ring.zone == target.lowZone ? 3 : 1)
                            .frame(width: ring.radius * w * 2, height: ring.radius * w * 2).position(x: x, y: y)
                    }
                    .allowsHitTesting(false)
                    handle("Střed", x, y) { point in
                        target.centerX = min(1, max(0, point.x / w))
                        target.centerY = min(1, max(0, point.y / h))
                    }
                    // inside the picture even when the ring is not
                    handle("Okraj největšího kruhu", min(w - 14, x + target.radius * w), y) { point in resize(max(0.05, min(1, distance(point, x, y) / w))) }
                    if let bull = target.bull {
                        handle("Okraj nejmenšího kruhu", x, max(14, y - bull * w)) { point in target.bull = max(0.01, min(target.radius * 0.9, distance(point, x, y) / w)) }
                    }
                }
            }
            .coordinateSpace(name: "photo")
            .clipped()
    }

    private func resize(_ radius: Double) {
        let ring = ringMM ?? target.widthMM.map { $0 * target.radius * 2 }
        target.radius = radius
        if let ring { target.widthMM = ring / (radius * 2) }
        if let bull = target.bull { target.bull = min(bull, radius * 0.9) }
    }

    private func distance(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Double { ((point.x - x) * (point.x - x) + (point.y - y) * (point.y - y)).squareRoot() }

    private func handle(_ name: String, _ x: CGFloat, _ y: CGFloat, move: @escaping (CGPoint) -> Void) -> some View {
        Circle().fill(Color.orange).overlay(Circle().strokeBorder(Color.white, lineWidth: 3)).frame(width: 26, height: 26)
            .shadow(radius: 2).frame(width: 48, height: 48).contentShape(.circle).position(x: x, y: y)
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("photo")).onChanged { move($0.location) })
            .accessibilityLabel(name)
    }
}
