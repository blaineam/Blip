import XCTest
import SwiftUI
@testable import BlipMobile

/// Blip Pro on iPhone/iPad (docs/PRO.md): free is the basic monitor, everything else is Pro,
/// and people who bought Blip while it was paid have Pro. StoreKit facts are faked, so purchase, restore and the cached answer are
/// exercised without the App Store. Gates read `MobilePro.defaults`, which tests point at an
/// isolated suite through `ProTestEnv`.
private actor FakeFacts: ProStoreFacts {
    var purchased: Bool
    let price: String? = "PRICE"
    let buyWorks = true
    init(purchased: Bool = false) { self.purchased = purchased }
    func hasVerifiedPurchase() async -> Bool { purchased }
    func displayPrice() async -> String? { price }
    func purchase() async throws -> SuitePurchaseOutcome {
        if buyWorks { purchased = true }
        return buyWorks ? .purchased : .cancelled
    }
    func sync() async {}
    func set(purchased value: Bool) { purchased = value }
}

private struct FakeOriginal: ProOriginalPurchaseFacts {
    let date: Date
    func originalPurchase() async -> OriginalPurchase? { OriginalPurchase(date: date, isProduction: true) }
}

/// Answers "nothing" the first time, and only when told to; "bought" every time after.
private actor SlowThenOwned: ProProvider {
    private(set) var calls = 0
    private var waiting: CheckedContinuation<Void, Never>?

    func grant() async -> ProSource? {
        calls += 1
        guard calls == 1 else { return .store }
        await withCheckedContinuation { waiting = $0 }
        return nil
    }

    func releaseFirst() { waiting?.resume() }
}

private actor FakeSuite: ProSuiteFacts {
    var covered: Bool
    init(covered: Bool) { self.covered = covered }
    func covers() async -> Bool { covered }
    func set(_ value: Bool) { covered = value }
}

/// Points the app's gates at an isolated defaults suite, locked or unlocked, for one test.
@MainActor
enum ProTestEnv {
    static func unlock(_ test: XCTestCase) { use(test, pro: true) }
    static func lock(_ test: XCTestCase) { use(test, pro: false) }

    private static func use(_ test: XCTestCase, pro: Bool) {
        let id = "com.blainemiller.BlipMobileTests.pro-env.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: id)!
        d.removePersistentDomain(forName: id)
        ProCache.write(pro ? .store : nil, defaults: d)
        MobilePro.defaults = d
        test.addTeardownBlock { @MainActor in
            MobilePro.defaults = .standard
            UserDefaults(suiteName: id)?.removePersistentDomain(forName: id)
        }
    }
}

@MainActor
final class MobileProTests: XCTestCase {
    private func defaults(_ name: String) -> UserDefaults {
        let id = "com.blainemiller.BlipMobileTests.pro-\(name)"
        let d = UserDefaults(suiteName: id)!
        d.removePersistentDomain(forName: id)
        return d
    }

    private func host<V: View>(_ view: V) -> Hosted {
        let h = Hosted(view)
        addTeardownBlock { @MainActor in h.close() }
        return h
    }

    // MARK: The store

    /// A slow refresh that finishes after a newer one must not relock what the newer one found.
    func testAnOlderRefreshNeverOverwritesANewerOne() async {
        let store = ProStore(defaults: defaults("stale"), facts: FakeFacts())
        let provider = SlowThenOwned()
        store.register(provider)
        let older = Task { await store.refresh() }
        while await provider.calls == 0 { await Task.yield() }
        await store.refresh()
        XCTAssertEqual(store.source, .store)
        await provider.releaseFirst()
        await older.value
        XCTAssertEqual(store.source, .store)
    }

    func testNewInstallWithoutPurchaseIsLocked() async {
        let store = ProStore(defaults: defaults("new"), facts: FakeFacts())
        await store.refresh()
        XCTAssertNil(store.source)
        for feature in ProFeature.allCases { XCTAssertFalse(store.allows(feature), "\(feature)") }
        XCTAssertEqual(store.price, "PRICE")
    }

    func testPurchaseUnlocksEverythingAndIsCached() async {
        let d = defaults("buy")
        let store = ProStore(defaults: d, facts: FakeFacts())
        await store.buy()
        XCTAssertEqual(store.source, .store)
        for feature in ProFeature.allCases { XCTAssertTrue(store.allows(feature), "\(feature)") }
        XCTAssertEqual(ProCache.source(d), .store, "offline launches start unlocked")
        XCTAssertTrue(ProCache.allows(.automation, defaults: d))
    }

    func testRealPurchaseAndSuiteCoexistAndOneLapsingKeepsPro() async {
        let d = defaults("suite-coexist")
        let facts = FakeFacts(purchased: true)
        let suite = FakeSuite(covered: true)
        let store = ProStore(defaults: d, facts: facts, suite: suite)
        await store.refresh()
        XCTAssertEqual(store.source, .store, "both grant: the purchase is the stronger label")

        await suite.set(false)   // the Suite lapses: the purchase still unlocks
        await store.refresh()
        XCTAssertEqual(store.source, .store)
        for feature in ProFeature.allCases { XCTAssertTrue(store.allows(feature), "\(feature)") }

        await suite.set(true)
        await facts.set(purchased: false)   // refunded: the Suite still unlocks
        await store.refresh()
        XCTAssertEqual(store.source, .suite)
        XCTAssertEqual(ProCache.source(d), .suite)
        for feature in ProFeature.allCases { XCTAssertTrue(store.allows(feature), "\(feature)") }

        await suite.set(false)   // both gone
        await store.refresh()
        XCTAssertNil(store.source)
    }

    func testSuiteAloneUnlocksWithoutAnyPurchase() async {
        let store = ProStore(defaults: defaults("suite-only"), facts: FakeFacts(), suite: FakeSuite(covered: true))
        await store.refresh()
        XCTAssertEqual(store.source, .suite)
        XCTAssertTrue(store.isPro)
    }

    func testAnEarlierPurchaseIsFoundOnRefresh() async {
        let d = defaults("owned")
        let store = ProStore(defaults: d, facts: FakeFacts(purchased: true))
        await store.refresh()
        XCTAssertEqual(store.source, .store)
        XCTAssertEqual(ProCache.source(d), .store)
    }

    func testRestoreWithNothingToRestoreSaysSo() async {
        let d = defaults("restore")
        let store = ProStore(defaults: d, facts: FakeFacts())
        await store.restore()
        XCTAssertFalse(store.isPro)
        XCTAssertNotNil(store.message)
        XCTAssertNil(ProCache.source(d))
    }

    func testSomeoneWhoBoughtThePaidAppHasPro() async {
        let d = defaults("earlier")
        let store = ProStore(defaults: d, facts: FakeFacts(),
                             original: FakeOriginal(date: EarlierBuyer.freeSince.addingTimeInterval(-1)))
        await store.refresh()
        XCTAssertEqual(store.source, .earlierBuyer)
        for feature in ProFeature.allCases { XCTAssertTrue(store.allows(feature), "\(feature)") }
        XCTAssertEqual(ProCache.source(d), .earlierBuyer)
    }

    func testAFreeInstallIsLocked() async {
        let store = ProStore(defaults: defaults("free"), facts: FakeFacts(),
                             original: FakeOriginal(date: EarlierBuyer.freeSince))
        await store.refresh()
        XCTAssertFalse(store.isPro)
    }

    // MARK: Demo mode

    func testDemoModeShowsTheFullApp() {
        ProTestEnv.lock(self)
        for feature in ProFeature.allCases { XCTAssertFalse(MobilePro.allows(feature), "locked: \(feature)") }
        let keys = DefaultsGuard(standard: ["blip.demoSeed"])
        defer { keys.restore() }
        UserDefaults.standard.set(true, forKey: "blip.demoSeed")
        for feature in ProFeature.allCases { XCTAssertTrue(MobilePro.allows(feature), "demo: \(feature)") }
    }

    // MARK: Free speed allowance (2 a day per kind)

    func testSpeedTabRunsTwiceThenRefusesAndTellsYou() {
        ProTestEnv.lock(self)
        let keys = DefaultsGuard(standard: ["mobile.speed.source", "mobile.speed.server"], shared: ["speed.history", "widget.speed"])
        defer { keys.restore() }
        UserDefaults.standard.removeObject(forKey: "mobile.speed.server")
        // A self-hosted source with no server fails at once: no network, no web view.
        let tester = MobileSpeedTester()
        tester.source = .custom

        tester.toggleCounted(interface: "Wi-Fi")
        XCTAssertFalse(tester.freeRunsSpent)
        tester.toggleCounted(interface: "Wi-Fi")
        XCTAssertFalse(tester.freeRunsSpent)
        XCTAssertEqual(SpeedAllowance.used(.internet, defaults: MobilePro.defaults), 2)

        tester.toggleCounted(interface: "Wi-Fi")
        XCTAssertTrue(tester.freeRunsSpent, "the third free run is refused")
        XCTAssertEqual(SpeedAllowance.used(.internet, defaults: MobilePro.defaults), 2, "a refused run is not counted")
        XCTAssertEqual(SpeedAllowance.used(.disk, defaults: MobilePro.defaults), 0, "disk is metered separately")
    }

    func testProRunsAreNotMetered() {
        ProTestEnv.unlock(self)
        let keys = DefaultsGuard(standard: ["mobile.speed.source", "mobile.speed.server"], shared: ["speed.history", "widget.speed"])
        defer { keys.restore() }
        UserDefaults.standard.removeObject(forKey: "mobile.speed.server")
        let tester = MobileSpeedTester()
        tester.source = .custom
        for _ in 0..<5 { tester.toggleCounted(interface: "Wi-Fi") }
        XCTAssertFalse(tester.freeRunsSpent)
        XCTAssertEqual(SpeedAllowance.used(.internet, defaults: MobilePro.defaults), 0)
    }

    func testSpeedScreenShowsTheSpentMessageWithAnUnlockButton() {
        ProTestEnv.lock(self)
        let keys = DefaultsGuard(standard: ["mobile.speed.source", "mobile.speed.server"], shared: ["speed.history", "widget.speed"])
        defer { keys.restore() }
        UserDefaults.standard.removeObject(forKey: "mobile.speed.server")
        MobileSharedStore.defaults.removeObject(forKey: "speed.history")
        for _ in 0..<SpeedAllowance.freePerDay { SpeedAllowance.consume(.internet, isPro: false, defaults: MobilePro.defaults) }
        let tester = MobileSpeedTester()
        tester.source = .custom
        let stats = DeviceStats()
        let h = host(SpeedScreen(tester: tester, stats: stats))
        XCTAssertFalse(h.shows("speed.spent"))
        XCTAssertTrue(h.activate("speed.run"))
        h.settle()
        XCTAssertTrue(tester.freeRunsSpent)
        XCTAssertFalse(tester.isRunning)
        XCTAssertTrue(h.shows("speed.spent"))
        XCTAssertTrue(h.shows("speed.spent.unlock"))
        XCTAssertTrue(h.shows("You have used today's 2 free speed tests"))
    }

    func testDiskTestIsMeteredSeparatelyAndDoesNotStartWhenSpent() {
        ProTestEnv.lock(self)
        for _ in 0..<SpeedAllowance.freePerDay { SpeedAllowance.consume(.disk, isPro: false, defaults: MobilePro.defaults) }
        let bench = MobileDiskBench()
        bench.runInternalCounted()
        XCTAssertTrue(bench.freeRunsSpent)
        XCTAssertEqual(bench.phase, .idle)
        XCTAssertEqual(SpeedAllowance.used(.internet, defaults: MobilePro.defaults), 0)
    }

    // MARK: Shortcuts (automation)

    private func assertRequiresPro<T>(_ name: String, _ call: () async throws -> T,
                                      file: StaticString = #filePath, line: UInt = #line) async {
        do {
            _ = try await call()
            XCTFail("\(name) ran without Blip Pro", file: file, line: line)
        } catch is MobileProRequiredError {
        } catch {
            XCTFail("\(name) threw \(error)", file: file, line: line)
        }
    }

    func testEveryIntentIsLockedWithoutPro() async {
        ProTestEnv.lock(self)
        let oldBench = MobileIntentsEnvironment.benchRunner
        let oldSpeed = MobileIntentsEnvironment.speedStarter
        let oldSnap = MobileIntentsEnvironment.snapshotProvider
        defer {
            MobileIntentsEnvironment.benchRunner = oldBench
            MobileIntentsEnvironment.speedStarter = oldSpeed
            MobileIntentsEnvironment.snapshotProvider = oldSnap
        }
        var ran = 0
        MobileIntentsEnvironment.benchRunner = { _ in ran += 1; return nil }
        MobileIntentsEnvironment.speedStarter = { ran += 1 }
        MobileIntentsEnvironment.snapshotProvider = { ran += 1; return "# Snapshot" }
        await assertRequiresPro("Run Benchmark") { try await RunBenchmarkIntent().perform() }
        await assertRequiresPro("Run Speed Test") { try await RunSpeedTestIntent().perform() }
        await assertRequiresPro("Get Device Snapshot") { try await GetDeviceSnapshotIntent().perform() }
        XCTAssertEqual(ran, 0, "a locked intent does no work")
    }

    func testIntentsRunOnceUnlocked() async throws {
        ProTestEnv.unlock(self)
        let oldSpeed = MobileIntentsEnvironment.speedStarter
        let oldSnap = MobileIntentsEnvironment.snapshotProvider
        let oldTab = MobileIntentsEnvironment.tabSwitcher
        defer {
            MobileIntentsEnvironment.speedStarter = oldSpeed
            MobileIntentsEnvironment.snapshotProvider = oldSnap
            MobileIntentsEnvironment.tabSwitcher = oldTab
        }
        var started = 0
        MobileIntentsEnvironment.speedStarter = { started += 1 }
        MobileIntentsEnvironment.snapshotProvider = { "# Snapshot" }
        MobileIntentsEnvironment.tabSwitcher = { _ in }
        _ = try await RunSpeedTestIntent().perform()
        _ = try await GetDeviceSnapshotIntent().perform()
        XCTAssertEqual(started, 1)
    }

    // MARK: Screens

    func testFreeSpeedTabLocksTheCableTestAndTheShareCard() throws {
        ProTestEnv.lock(self)
        let keys = DefaultsGuard(standard: ["mobile.speed.source", "mobile.speed.server"], shared: ["speed.history", "widget.speed"])
        defer { keys.restore() }
        let result = MobileSpeedResult(downMbps: 300, upMbps: 40, pingMs: 20, date: .now, interface: "Wi-Fi", source: "OpenSpeedTest")
        MobileSharedStore.defaults.set(try JSONEncoder().encode([result]), forKey: "speed.history")
        let h = host(SpeedScreen(tester: MobileSpeedTester(), stats: DeviceStats()))
        XCTAssertTrue(h.shows("speed.lineQuality.locked"))
        XCTAssertFalse(h.shows("Test a wired run"), "the unlocked entry's subtitle is not shown")
        XCTAssertTrue(h.shows("speed.result.share.locked"))
    }

    func testUnlockedSpeedTabShowsTheCableTest() {
        ProTestEnv.unlock(self)
        let h = host(SpeedScreen(tester: MobileSpeedTester(), stats: DeviceStats()))
        XCTAssertTrue(h.shows("speed.lineQuality"))
        XCTAssertFalse(h.shows("speed.lineQuality.locked"))
    }

    func testFreeNetworkTabKeepsPingAndLocksTraceroute() {
        ProTestEnv.lock(self)
        let keys = DefaultsGuard(standard: ["blip.demoNetworkMode"])
        defer { keys.restore() }
        UserDefaults.standard.set("trace", forKey: "blip.demoNetworkMode")
        let h = host(NetworkToolsScreen())
        XCTAssertTrue(h.shows("net.trace.locked"))
        XCTAssertTrue(h.shows("net.trace.proHint"))
        XCTAssertFalse(h.shows("net.trace.start"))
        XCTAssertFalse(h.shows("net.trace.map"))
        UserDefaults.standard.set("ping", forKey: "blip.demoNetworkMode")
        let ping = host(NetworkToolsScreen())
        XCTAssertTrue(ping.shows("net.ping.start"), "ping stays free")
    }

    func testFreeSettingsLocksTheGeoIPDatabase() {
        ProTestEnv.lock(self)
        let h = host(NavigationStack { SettingsScreen() })
        XCTAssertTrue(h.shows("settings.geoip.locked"))
        XCTAssertFalse(h.shows("settings.geoip.download"))
        XCTAssertTrue(h.shows("settings.pro"))
    }

    func testFreeStorageDiskTestKeepsInternalAndLocksExternalVolumes() {
        ProTestEnv.lock(self)
        let h = host(List { MobileDiskBenchSection(bench: MobileDiskBench()) })
        XCTAssertTrue(h.shows("storage.disk.runInternal"))
        XCTAssertTrue(h.shows("storage.disk.pickFolder.locked"))
    }
}
