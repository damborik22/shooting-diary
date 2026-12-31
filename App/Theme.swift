import SwiftUI

extension Color {
    static let ground = Color(light: 0xF1F2ED, dark: 0x121412)
    static let card = Color(light: 0xFFFFFF, dark: 0x1E211E)
    static let raised = Color(light: 0xE4E7DE, dark: 0x2A2E29)
    static let hairline = Color(light: 0xCDD1C6, dark: 0x353A34)
    static let ink = Color(light: 0x171916, dark: 0xF1F2EC)
    static let dim = Color(light: 0x565C52, dark: 0xA9AEA3)
    /// Orange for surfaces; text on it is `onOrange`
    static let orange = Color(light: 0xFF8A2B, dark: 0xFF8A2B)
    static let onOrange = Color(light: 0x1A0E03, dark: 0x1A0E03)
    /// Orange for text
    static let link = Color(light: 0xA84300, dark: 0xFFA052)
    static let good = Color(light: 0x1F6B3A, dark: 0x8BD3A0)
    static let warn = Color(light: 0x7A5200, dark: 0xFFC94D)
    static let bad = Color(light: 0xB3261E, dark: 0xFF8475)

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
    }
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

extension Font {
    enum Heavy: String { case medium = "Barlow-Medium", semibold = "Barlow-SemiBold", bold = "Barlow-Bold" }
    static func text(_ size: CGFloat, _ weight: Heavy = .medium) -> Font { .custom(weight.rawValue, size: size, relativeTo: size > 20 ? .title2 : .body) }
    static func number(_ size: CGFloat) -> Font { .custom("BarlowSemiCondensed-SemiBold", size: size, relativeTo: size > 20 ? .title2 : .body) }
}

/// The app's own typeface in the bars drawn by the system
@MainActor func styleBars() {
    func font(_ name: String, _ size: CGFloat) -> UIFont { UIFont(name: name, size: size) ?? .boldSystemFont(ofSize: size) }
    let ground = UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? 0x121412 : 0xF1F2ED) }
    let bar = UINavigationBarAppearance()
    bar.configureWithOpaqueBackground()
    bar.backgroundColor = ground
    bar.shadowColor = .clear
    bar.titleTextAttributes = [.font: font("Barlow-Bold", 19)]
    bar.largeTitleTextAttributes = [.font: font("Barlow-Bold", 33)]
    UINavigationBar.appearance().standardAppearance = bar
    UINavigationBar.appearance().scrollEdgeAppearance = bar
    UINavigationBar.appearance().compactAppearance = bar
}

/// The top of a tab: its name and its button. The system's bar is hidden there.
struct Title<Trailing: View>: View {
    let text: String
    @ViewBuilder var trailing: Trailing
    init(_ text: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) { self.text = text; self.trailing = trailing() }

    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.text(33, .bold)).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing.buttonStyle(Round())
        }
        .frame(minHeight: 48).padding(.leading, 4)
    }
}

struct Round: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(.system(size: 19, weight: .medium)).foregroundStyle(Color.link)
            .frame(width: 44, height: 44).background(Color.card, in: .circle).opacity(configuration.isPressed ? 0.6 : 1).contentShape(.circle)
    }
}

extension View {
    /// For the first screen of a tab
    func tabRoot(_ name: String) -> some View {
        navigationTitle(name).toolbar(.hidden, for: .navigationBar).underClock()
    }

    /// Cards slide under the clock, not over it
    func underClock() -> some View {
        overlay(alignment: .top) { Color.ground.frame(height: 0).background(Color.ground.ignoresSafeArea(edges: .top)) }
    }
}

/// A screen of cards that scrolls
struct Page<Content: View>: View {
    var spacing: CGFloat = 14
    /// More for a screen with `Columns`
    var width: CGFloat = 700
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 24)
                .frame(maxWidth: width).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.ground)
        .font(.text(16)).foregroundStyle(Color.ink)
    }
}

/// Two parts side by side on an iPad, one below the other where there is less room or one of them is empty
struct Columns: Layout {
    var spacing: CGFloat = 14
    /// Puts the second part on the left
    var isFlipped = false
    static let fullWidth: CGFloat = 1100
    private let gap: CGFloat = 20

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 350
        return CGSize(width: width, height: place(subviews, width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + spot.minX, y: bounds.minY + spot.minY), proposal: ProposedViewSize(spot.size))
        }
    }

    private func place(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        func height(_ view: LayoutSubview, _ width: CGFloat) -> CGFloat { view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let half = (width - gap) / 2
        if width >= 690, subviews.count == 2, subviews.allSatisfy({ height($0, half) > 0 }) {
            return subviews.indices.map { i in CGRect(x: (i == 0) == isFlipped ? half + gap : 0, y: 0, width: half, height: height(subviews[i], half)) }
        }
        let single = min(width, 668)
        var y: CGFloat = 0
        return subviews.map { view in
            let spot = CGRect(x: (width - single) / 2, y: y, width: single, height: height(view, single))
            if spot.height > 0 { y = spot.maxY + spacing }
            return spot
        }
    }
}

/// One part of `Columns`
struct Side<Content: View>: View {
    var spacing: CGFloat = 14
    @ViewBuilder var content: Content
    var body: some View { VStack(alignment: .leading, spacing: spacing) { content } }
}

struct Card<Content: View>: View {
    var spacing: CGFloat = 0
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(.horizontal, 16).padding(.vertical, padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: .rect(cornerRadius: 16))
    }
}

/// Rows with hairlines between them
struct Rows<Item: Identifiable, Content: View>: View {
    let items: [Item]
    @ViewBuilder var row: (Item) -> Content

    var body: some View {
        Card(padding: 2) {
            ForEach(items) { item in
                if item.id != items.first?.id { Line() }
                row(item)
            }
        }
    }
}

struct Line: View { var body: some View { Color.hairline.frame(height: 1) } }

struct Heading<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) { self.title = title; self.trailing = trailing() }

    var body: some View {
        HStack {
            Text(title).font(.text(15, .semibold)).foregroundStyle(Color.dim).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing.font(.text(15, .semibold)).foregroundStyle(Color.link)
        }
        .padding(.horizontal, 4)
    }
}

/// Name on the left, value on the right
struct Fact: View {
    let name: String, value: String
    var color = Color.ink
    init(_ name: String, _ value: String, _ color: Color = .ink) { self.name = name; self.value = value; self.color = color }

    var body: some View {
        HStack(spacing: 12) {
            Text(name).foregroundStyle(Color.dim)
            Spacer()
            Text(value).font(.text(16, .semibold)).foregroundStyle(color).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}

/// A big number with its unit below
struct Figure: View {
    let value: String, unit: String
    var size: CGFloat = 28
    var color = Color.ink
    init(_ value: String, _ unit: String, size: CGFloat = 28, _ color: Color = .ink) { self.value = value; self.unit = unit; self.size = size; self.color = color }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.number(size)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.text(14)).foregroundStyle(Color.dim).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct Meter: View {
    let part: Double
    var color = Color.orange
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { space in
            RoundedRectangle(cornerRadius: height / 2).fill(Color.raised)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: height / 2).fill(color).frame(width: space.size.width * min(1, max(0, part)))
                }
        }
        .frame(height: height).accessibilityHidden(true)
    }
}

struct Main: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.text(18, .semibold)).foregroundStyle(isEnabled ? Color.onOrange : Color.dim)
            .frame(maxWidth: .infinity, minHeight: 54).padding(.horizontal, 12)
            .background(isEnabled ? Color.orange : Color.raised, in: .rect(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.7 : 1).contentShape(.rect)
    }
}

struct Second: ButtonStyle {
    var color = Color.ink
    var border = Color.hairline
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.text(16, .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 46).padding(.horizontal, 8)
            .background(Color.card, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(border))
            .opacity(configuration.isPressed ? 0.6 : 1).contentShape(.rect)
    }
}

struct Chip: View {
    let title: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.text(15, isOn ? .semibold : .medium)).foregroundStyle(isOn ? Color.onOrange : Color.ink)
                .padding(.horizontal, 13).frame(minWidth: 44, minHeight: 44)
                .background(isOn ? Color.orange : Color.card, in: .rect(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isOn ? Color.orange : Color.hairline))
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Lays chips out in lines
struct Flow: Layout {
    var gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity, places = place(subviews, width)
        return CGSize(width: width.isFinite ? width : places.map(\.maxX).max() ?? 0, height: places.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(subviews, bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + spot.minX, y: bounds.minY + spot.minY), proposal: ProposedViewSize(spot.size))
        }
    }

    private func place(_ subviews: Subviews, _ width: CGFloat) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { x = 0; y += line + gap; line = 0 }
            defer { x += size.width + gap; line = max(line, size.height) }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

struct Switch<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var value: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.0) { option in
                let isOn = option.0 == value
                Button { value = option.0 } label: {
                    Text(option.1).font(.text(15, .semibold)).foregroundStyle(isOn ? Color.ink : Color.dim)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? Color.raised : Color.clear, in: .rect(cornerRadius: 10)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(4).background(Color.card, in: .rect(cornerRadius: 14))
    }
}

/// The button that stays at the bottom of a screen
extension View {
    func footer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let content = content()
        return safeAreaInset(edge: .bottom, spacing: 0) {
            content.padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: 700).frame(maxWidth: .infinity).background(Color.ground)
        }
    }
}

enum Dates {
    static let czech = Locale(identifier: "cs_CZ")
    static func short(_ date: Date?) -> String { date.map { format("d. M. yyyy", $0) } ?? "" }
    static func long(_ date: Date) -> String { format("EEEE d. M. yyyy", date) }
    static func day(_ date: Date) -> String { format("d.", date) }
    static func weekday(_ date: Date) -> String { format("EEEEEE", date) }
    static func month(_ date: Date) -> String { let text = format("LLLL yyyy", date); return text.prefix(1).uppercased() + text.dropFirst() }

    private static func format(_ pattern: String, _ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = czech
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
