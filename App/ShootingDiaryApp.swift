import LocalAuthentication
import SwiftUI

@main
struct ShootingDiaryApp: App {
    @State private var store = Store()
    @State private var curtain = Curtain()
    @AppStorage("look") private var look = Look.system
    @AppStorage("lock") private var isLockOn = false
    @Environment(\.scenePhase) private var phase

    init() { styleBars() }

    var body: some Scene {
        WindowGroup {
            // the unit tests bring their own screens
            if NSClassFromString("XCTestCase") == nil {
                RootView().environment(store).preferredColorScheme(look.scheme)
                    .onChange(of: phase, initial: true) {
                        curtain.update(isLockOn: isLockOn, phase: phase, look: look)
                        store.sync.follow(phase)
                    }
            }
        }
    }
}

enum Look: String, CaseIterable {
    case system, dark, light
    var name: String { switch self { case .system: "Podle systému"; case .dark: "Tmavý"; case .light: "Světlý" } }
    var scheme: ColorScheme? { switch self { case .system: nil; case .dark: .dark; case .light: .light } }
}

struct RootView: View {
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var store = store
        TabView(selection: $store.tab) {
            HomeView().tabItem { Label("Deník", systemImage: "book.closed") }.tag(Tab.diary)
            GunsView().tabItem { Label("Zbraně", systemImage: "scope") }.tag(Tab.guns)
            if store.shows(.stock) { StockView().tabItem { Label("Sklad", systemImage: "shippingbox") }.tag(Tab.stock) }
            if store.shows(.stats) { StatsView().tabItem { Label("Statistiky", systemImage: "chart.bar") }.tag(Tab.stats) }
            MoreView().tabItem { Label("Více", systemImage: "ellipsis") }.tag(Tab.more)
        }
        .tint(Color.link)
        .environment(\.locale, Dates.czech)
        .alert("Pozor", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.problem ?? "") }
    }
}

/// Covers the diary until the owner unlocks it, and in the app switcher. It has a window of its own, above any sheet.
@MainActor @Observable
final class Curtain {
    private(set) var isOpen = false
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var window: UIWindow?

    func update(isLockOn: Bool, phase: ScenePhase, look: Look) {
        if phase == .background { isOpen = false }
        guard isLockOn else { isOpen = true; window?.isHidden = true; window = nil; return }
        if isOpen && phase == .active { window?.isHidden = true; window = nil; return }
        if window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let new = UIWindow(windowScene: scene)
            new.windowLevel = .alert + 1
            new.rootViewController = UIHostingController(rootView: CurtainView(curtain: self))
            window = new
        }
        window?.overrideUserInterfaceStyle = look == .system ? .unspecified : look == .dark ? .dark : .light
        window?.isHidden = false
        if phase == .active { unlock() }
    }

    func unlock() {
        guard !isAsking, !isOpen else { return }
        isAsking = true
        Task {
            isOpen = await Lock.ask("Odemkni svůj deník")
            isAsking = false
            if isOpen { window?.isHidden = true; window = nil }
        }
    }
}

private struct CurtainView: View {
    let curtain: Curtain
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.system(size: 40)).foregroundStyle(Color.dim)
            if !curtain.isOpen { Button("Odemknout") { curtain.unlock() }.buttonStyle(Main()).frame(width: 220) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.ground)
    }
}

enum Lock {
    /// What this device has
    static let name: String = {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType { case .faceID: return "Zámek Face ID"; case .touchID: return "Zámek Touch ID"; default: return "Zámek kódem" }
    }()

    /// Face ID or Touch ID, or the passcode
    static func ask(_ reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
