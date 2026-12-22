import SwiftUI
import MillerSuite
import WidgetKit

// Blip for iOS / iPadOS — the honest subset (see DeviceStats) plus the things a phone
// does BETTER than a Mac here: Blip Bench on Apple's phone silicon, speed tests from
// wherever you're standing, and ping/traceroute from the network you're actually on.
// Widgets deep-link straight to their screen (blip://bench etc.).

@main
struct BlipMobileApp: App {
    @StateObject private var stats = DeviceStats()
    @StateObject private var bench = BenchEngine(thermal: NullThermalSource(),
                                                 defaults: MobileSharedStore.defaults)
    @StateObject private var speed = MobileSpeedTester()
    @StateObject private var router = TabRouter()
    @Environment(\.scenePhase) private var scenePhase

    enum Tab: String { case overview, bench, speed, network }

    @MainActor
    final class TabRouter: ObservableObject {
        // Screenshot tooling: `simctl launch <udid> <bundle> -blip.route bench` lands on a
        // tab. Resolved HERE (not App.init) — @StateObject state mutated during App.init is
        // discarded when SwiftUI installs the wrapper; the object's own init survives.
        @Published var tab: Tab =
            UserDefaults.standard.string(forKey: "blip.route").flatMap(Tab.init(rawValue:)) ?? .overview

        init() {
            #if DEBUG
            // UI tests drive the deep-link router without a URL round-trip through the system.
            if let raw = UITestMode.value("UITestOpenURL"), let url = URL(string: raw) {
                tab = BlipMobileApp.tab(for: url)
            }
            #endif
        }
    }

    /// Widget deep links: blip://bench, blip://speed, blip://network, blip://overview.
    static func tab(for url: URL) -> Tab {
        switch url.host ?? url.path.trimmingCharacters(in: .init(charactersIn: "/")) {
        case "bench": return .bench
        case "speed": return .speed
        case "network": return .network
        default: return .overview
        }
    }

    @State private var showPro = false

    init() {
        #if DEBUG
        // Must run before anything reads the shared store (seeding, the engines below).
        MobileUITestSupport.prepareIfActive()
        #endif
        DemoSeed.applyIfRequested()
        wireIntents()
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $router.tab) {
                OverviewScreen(stats: stats)
                    .tabItem { Label("Overview", systemImage: "gauge.with.dots.needle.50percent") }
                    .tag(Tab.overview)
                BenchScreen(engine: bench, stats: stats)
                    .tabItem { Label("Bench", systemImage: "gauge.with.needle") }
                    .tag(Tab.bench)
                SpeedScreen(tester: speed, stats: stats)
                    .tabItem { Label("Speed", systemImage: "speedometer") }
                    .tag(Tab.speed)
                NetworkToolsScreen()
                    .tabItem { Label("Network", systemImage: "point.3.connected.trianglepath.dotted") }
                    .tag(Tab.network)
            }
            .onChange(of: scenePhase) { _, phase in
                // Foregrounding is when widget facts go stale-adjacent (a bench may have
                // landed via Shortcuts, storage moved) — one cheap reload keeps them honest.
                if phase == .active { WidgetCenter.shared.reloadAllTimelines() }
            }
            .onOpenURL { url in
                router.tab = Self.tab(for: url)
            }
            .sheet(isPresented: $showPro) { ProSheet(onDone: { showPro = false }) }
            // A finished benchmark or speed test is what counts as use; a tab change after it is the calm moment.
            .suiteOffer(PlansOffer.center) { ProSheet(onDone: { PlansOffer.center.isPresented = false }) }
            .onChange(of: bench.lastResult?.id) { _, id in if id != nil { PlansOffer.finishedSomething() } }
            .onChange(of: speed.lastResult?.date) { _, date in if date != nil { PlansOffer.finishedSomething() } }
            .onChange(of: bench.isRunning || speed.isRunning) { _, running in if running { PlansOffer.startedSomething() } }
            .onChange(of: router.tab) { if !bench.isRunning, !speed.isRunning { PlansOffer.calmMoment() } }
            .onReceive(NotificationCenter.default.publisher(for: ProAccess.showSheetNotification)) { _ in showPro = true }
            .task { ProStore.shared.start() }
            .uiTestAnimationsOff()
        }
    }

    /// Point the intent seams at the SHARED live objects, so a Shortcuts-run benchmark lands
    /// in the same history the Bench tab shows, and a speed test animates in the Speed tab.
    private func wireIntents() {
        // @StateObject wrappers aren't installed yet inside App.init — capture the wrapped
        // values directly; they're the same instances SwiftUI will install.
        let bench = self.bench
        let speed = self.speed
        let stats = self.stats
        let router = self.router
        MobileIntentsEnvironment.benchRunner = { profile in
            await bench.runAwaiting(profile: profile)
        }
        MobileIntentsEnvironment.speedStarter = {
            guard !speed.isRunning else { return }
            speed.start(interface: stats.snapshot.interfaceType)
        }
        MobileIntentsEnvironment.snapshotProvider = {
            stats.sample()
            // CPU% needs a second host_processor_info sample to have a delta to report.
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            stats.sample()
            return SnapshotExport.markdown(for: stats.snapshot, speedHistory: speed.history)
        }
        MobileIntentsEnvironment.tabSwitcher = { name in
            if let t = Tab(rawValue: name) { router.tab = t }
        }
    }
}
