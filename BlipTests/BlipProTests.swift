import XCTest
import CryptoKit
import os
@testable import Blip

/// Blip Pro on the Mac: the feature table, how entitlement sources combine, the free daily
/// speed-test allowance, the "you are using something that is now Pro" decision and its
/// turn-off, and that every gate (the models, the intents) agrees with the cached entitlement.
/// No StoreKit, no network, and nothing here touches the user's preferences: every store is a
/// scratch suite. Earlier buyers (people who paid for Blip
/// before it was free) are covered below with faked app transactions.
@MainActor
final class BlipProTests: XCTestCase {

    // MARK: - Helpers

    private var suites: [String] = []

    override func tearDown() async throws {
        for s in suites { UserDefaults(suiteName: s)?.removePersistentDomain(forName: s) }
        suites = []
    }

    private func scratch(_ name: String = "pro") -> UserDefaults {
        let suite = "com.blainemiller.BlipTests.\(name).\(UUID().uuidString)"
        suites.append(suite)
        return UserDefaults(suiteName: suite)!
    }

    private func proDefaults() -> UserDefaults {
        let d = scratch()
        ProCache.write(.store, defaults: d)
        return d
    }

    private var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func day(_ d: Int, hour: Int = 12) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: d, hour: hour))!
    }

    // MARK: - The feature table

    func testTheFeatureTableIsTheOwnerPolicy() {
        XCTAssertEqual(Set(ProFeature.allCases.map(\.rawValue)),
                       ["speedTests", "scheduledTests", "cableSpeedTest", "traceroute", "keepAwake", "driveHealth",
                        "externalDisks", "customColors", "historyExport", "automation", "processControl"])
        for f in ProFeature.allCases { XCTAssertTrue(f.isPaid, "\(f) is Pro: free is the basic monitor only") }
    }

    func testEveryFeatureNeedsASourceAndAnySourceUnlocksIt() {
        for f in ProFeature.allCases {
            XCTAssertFalse(ProEntitlement.allows(f, source: nil), "\(f)")
            for s in [ProSource.store, .earlierBuyer, .suite] { XCTAssertTrue(ProEntitlement.allows(f, source: s), "\(f) \(s)") }
        }
    }

    // MARK: - Earlier buyers

    private struct Original: ProOriginalPurchaseFacts {
        let purchase: OriginalPurchase?
        func originalPurchase() async -> OriginalPurchase? { purchase }
    }

    private func original(_ offset: TimeInterval, production: Bool = true) -> OriginalPurchase {
        OriginalPurchase(date: EarlierBuyer.freeSince.addingTimeInterval(offset), isProduction: production)
    }

    private func grant(_ purchase: OriginalPurchase?, _ d: UserDefaults) async -> ProSource? {
        await EarlierBuyerProvider(facts: Original(purchase: purchase), defaults: DefaultsBox(d)).grant()
    }

    func testBlipBecameFreeOnAugust22() {
        XCTAssertEqual(EarlierBuyer.freeSince, utc.date(from: DateComponents(year: 2026, month: 8, day: 22)))
    }

    func testAnEarlierPayerGetsEverything() async {
        let d = scratch()
        let source = await grant(original(-1), d)
        XCTAssertEqual(source, .earlierBuyer)
        for f in ProFeature.allCases { XCTAssertTrue(ProEntitlement.allows(f, source: source), "\(f)") }
    }

    func testANewFreeUserDoesNot() async {
        for offset in [0, 86_400.0] {
            let source = await grant(original(offset), scratch())
            XCTAssertNil(source, "\(offset)")
        }
    }

    func testTestFlightAndSandboxNeverQualify() async {
        let source = await grant(original(-86_400, production: false), scratch())
        XCTAssertNil(source)
    }

    func testAVerifiedAnswerIsRememberedWhenTheStoreIsSilent() async {
        let d = scratch()
        let unknown = await grant(nil, d)
        XCTAssertNil(unknown, "no answer and nothing remembered: locked")

        _ = await grant(original(-1), d)
        let offline = await grant(nil, d)
        XCTAssertEqual(offline, .earlierBuyer)

        _ = await grant(original(1, production: false), d)
        let afterSandbox = await grant(nil, d)
        XCTAssertEqual(afterSandbox, .earlierBuyer, "a TestFlight run does not erase it")

        _ = await grant(original(1), d)
        let afterFree = await grant(nil, d)
        XCTAssertNil(afterFree, "a verified free account (another Apple Account) clears it")
    }

    func testEarlierBuyerSourceMergesAndIsCached() {
        XCTAssertEqual(ProEntitlement.priority, [.store, .earlierBuyer, .license, .suite])
        XCTAssertEqual(ProEntitlement.merge([.suite, .earlierBuyer]), .earlierBuyer)
        let d = scratch()
        ProCache.write(.earlierBuyer, defaults: d)
        XCTAssertEqual(ProCache.source(d), .earlierBuyer)
    }

    func testSourcesMergeByPriority() {
        XCTAssertNil(ProEntitlement.merge([]))
        XCTAssertNil(ProEntitlement.merge([nil, nil]))
        XCTAssertEqual(ProEntitlement.merge([nil, .suite]), .suite)
        XCTAssertEqual(ProEntitlement.merge([.suite, .store]), .store)
    }

    func testProviderUnionThroughTheStore() async {
        let d = scratch()
        let store = ProStore(defaults: d)
        store.register(StaticProvider(source: nil))
        store.register(StaticProvider(source: .suite))
        await store.refresh()
        XCTAssertTrue(store.isPro)
        XCTAssertEqual(store.source, .suite)
        XCTAssertEqual(ProCache.source(d), .suite, "the answer is cached for Shortcuts and offline starts")
        XCTAssertTrue(ProCache.allows(.automation, defaults: d))
        XCTAssertTrue(ProStore(defaults: d).isPro, "an offline relaunch starts unlocked")
    }

    // MARK: - Miller Suite (free for Suite and Ultimate subscribers)

    /// A grant that tests flip, so a purchase or a Suite entitlement can lapse mid-test.
    private final class Switch: ProSuiteFacts, @unchecked Sendable {
        private let state: OSAllocatedUnfairLock<Bool>
        init(_ on: Bool) { state = OSAllocatedUnfairLock(initialState: on) }
        func set(_ value: Bool) { state.withLock { $0 = value } }
        func covers() async -> Bool { state.withLock { $0 } }
    }

    private struct OwnPurchase: ProProvider {
        let flag: Switch
        func grant() async -> ProSource? { await flag.covers() ? .store : nil }
    }

    func testComingForwardFindsAPlanBoughtElsewhereAtMostOnceAMinute() async {
        let store = ProStore(defaults: scratch())
        let member = Switch(false)
        store.register(SuiteProvider(facts: member))
        let start = Date(timeIntervalSince1970: 1_000_000)
        await store.refreshOnReturn(now: start)
        XCTAssertFalse(store.isPro)

        member.set(true) // bought in another app, or on another device
        await store.refreshOnReturn(now: start.addingTimeInterval(ProStore.returnInterval - 1))
        XCTAssertFalse(store.isPro, "too soon to look again")
        await store.refreshOnReturn(now: start.addingTimeInterval(ProStore.returnInterval))
        XCTAssertEqual(store.source, .suite)

        member.set(false)
        await store.refreshOnReturn(now: start) // the clock was set back
        XCTAssertFalse(store.isPro)
    }

    func testSuiteProviderGrantsOnlyWhileCovered() async {
        let flag = Switch(true)
        let provider = SuiteProvider(facts: flag)
        let granted = await provider.grant()
        XCTAssertEqual(granted, .suite)
        flag.set(false)
        let lapsed = await provider.grant()
        XCTAssertNil(lapsed)
    }

    func testOwnPurchaseAndSuiteEachUnlockAndNeitherRevokesTheOther() async {
        let own = Switch(true), suite = Switch(true)
        let store = ProStore(defaults: scratch())
        store.register(OwnPurchase(flag: own))
        store.register(SuiteProvider(facts: suite))
        await store.refresh()
        XCTAssertEqual(store.source, .store, "both grant: the purchase is the stronger label")
        for f in ProFeature.allCases { XCTAssertTrue(store.allows(f), "\(f)") }

        suite.set(false)   // the Suite lapses: the purchase still holds Pro
        await store.refresh()
        XCTAssertEqual(store.source, .store)
        XCTAssertTrue(store.isPro)

        suite.set(true)
        own.set(false)     // the purchase is refunded: the Suite still holds Pro
        await store.refresh()
        XCTAssertEqual(store.source, .suite)
        XCTAssertTrue(store.isPro)
        for f in ProFeature.allCases { XCTAssertTrue(store.allows(f), "\(f)") }

        suite.set(false)   // both gone: only now is it locked
        await store.refresh()
        XCTAssertNil(store.source)
        XCTAssertFalse(store.isPro)
    }

    // MARK: - License key (Mac direct and Homebrew: Suite and Ultimate subscribers)

    private enum Mint {
        static let key = Curve25519.Signing.PrivateKey()
        static var verifier: ProLicenceVerifier { ProLicenceVerifier(publicKeys: [b64(key.publicKey.rawRepresentation)]) }

        static func b64(_ d: Data) -> String {
            d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }

        static func token(id: String = "lic_1", app: String = "blip-desktop", features: [String] = ["pro"], exp: Int64, prefix: String = "BLP1", signer: Curve25519.Signing.PrivateKey = key) -> String {
            let claims: [String: Any] = ["v": 1, "id": id, "p": app, "f": features, "a": "acct_1", "iat": 1, "exp": exp, "h": "j***@example.com"]
            let body = b64(try! JSONSerialization.data(withJSONObject: claims, options: [.sortedKeys]))
            let signed = "\(prefix).\(body)"
            return signed + "." + b64(try! signer.signature(for: Data(signed.utf8)))
        }

        static func revocations(iat: Int64, ids: [String], signer: Curve25519.Signing.PrivateKey = key) -> String {
            let body = b64(try! JSONSerialization.data(withJSONObject: ["iat": iat, "ids": ids], options: [.sortedKeys]))
            return "BLPR1.\(body)." + b64(try! signer.signature(for: Data("BLPR1.\(body)".utf8)))
        }
    }

    private let now: Int64 = 1_800_000_000

    func testLicenceVerifierAcceptsOnlyAGoodKeyForThisApp() {
        let v = Mint.verifier
        XCTAssertTrue(v.verify(Mint.token(exp: now + 1000), now: now).unlocked)
        XCTAssertTrue(v.verify(Mint.token(features: ["all"], exp: 0), now: now).unlocked, "a never-expiring key")
        XCTAssertFalse(v.verify(Mint.token(app: "blip-android", exp: now + 1000), now: now).unlocked, "another app's key")
        XCTAssertFalse(v.verify(Mint.token(features: ["studio"], exp: now + 1000), now: now).unlocked, "a key that is not Blip Pro")
        XCTAssertFalse(v.verify(Mint.token(exp: now + 1000, prefix: "ESL1"), now: now).unlocked, "another product's prefix")
        XCTAssertFalse(v.verify(Mint.token(exp: now + 1000, signer: Curve25519.Signing.PrivateKey()), now: now).unlocked, "a key signed by someone else")
        XCTAssertFalse(v.verify("not a key", now: now).unlocked)
        var tampered = Array(Mint.token(exp: now + 1000)); tampered[tampered.count - 3] = tampered[tampered.count - 3] == "A" ? "B" : "A"
        XCTAssertFalse(v.verify(String(tampered), now: now).unlocked)
        XCTAssertFalse(v.verify(Mint.token(id: "lic_r", exp: now + 1000), now: now, revoked: ["lic_r"]).unlocked, "revoked")
    }

    func testLicenceGraceThenExpiry() {
        let v = Mint.verifier
        let t = Mint.token(exp: now - 3600)
        if case .grace = v.verify(t, now: now) {} else { XCTFail("an hour past exp is the offline grace") }
        XCTAssertFalse(v.verify(t, now: now + 8 * 24 * 3600).unlocked, "past the 7-day grace")
    }

    func testRevocationListsOnlyEverGetNewerAndMustBeSigned() {
        let store = ProLicenceStore(defaults: scratch())
        let keys = [Mint.b64(Mint.key.publicKey.rawRepresentation)]
        XCTAssertTrue(store.acceptRevocations(Mint.revocations(iat: 10, ids: ["a"]), publicKeys: keys))
        XCTAssertFalse(store.acceptRevocations(Mint.revocations(iat: 10, ids: ["b"]), publicKeys: keys), "not newer")
        XCTAssertFalse(store.acceptRevocations(Mint.revocations(iat: 5, ids: []), publicKeys: keys), "older cannot un-revoke")
        XCTAssertFalse(store.acceptRevocations(Mint.revocations(iat: 99, ids: ["z"], signer: Curve25519.Signing.PrivateKey()), publicKeys: keys), "forged")
        XCTAssertEqual(store.revoked.ids, ["a"])
        XCTAssertTrue(store.acceptRevocations(Mint.revocations(iat: 11, ids: ["a", "c"]), publicKeys: keys))
        XCTAssertEqual(store.revoked.ids, ["a", "c"])
    }

    /// Counts what is asked of the service.
    private actor CountingNet: ProLicenceNetwork {
        let fresh: String
        private(set) var calls = 0
        init(fresh: String) { self.fresh = fresh }
        func refresh(token: String) async -> String? { calls += 1; return fresh }
        func revocations() async -> String? { calls += 1; return nil }
    }

    func testSyncRefreshesPastTheGraceForAsLongAsTheServiceDoes() async {
        let day: Int64 = 24 * 3600
        let fresh = Mint.token(id: "lic_new", exp: now + 14 * day)
        for days: Int64 in [1, 8, 29] {
            let store = ProLicenceStore(defaults: scratch())
            store.token = Mint.token(exp: now - days * day)
            let renewed = await ProLicenceSync.run(store: store, network: FakeNet(fresh: fresh), verifier: Mint.verifier, now: now)
            XCTAssertTrue(renewed, "\(days) days past its date")
            XCTAssertEqual(store.token, fresh)
        }
    }

    func testSyncAsksNothingWithoutALicenceItCouldRefresh() async {
        let store = ProLicenceStore(defaults: scratch())
        let net = CountingNet(fresh: Mint.token(exp: now + 1000))
        for token in [nil, "junk", Mint.token(exp: now - 31 * 24 * 3600)] {
            store.token = token
            let renewed = await ProLicenceSync.run(store: store, network: net, verifier: Mint.verifier, now: now)
            XCTAssertFalse(renewed)
        }
        let calls = await net.calls
        XCTAssertEqual(calls, 0)
    }

    private struct FakeNet: ProLicenceNetwork {
        var fresh: String?
        var list: String?
        func refresh(token: String) async -> String? { fresh }
        func revocations() async -> String? { list }
    }

    func testSyncRefreshesNearExpiryAndNeverRemovesOnFailure() async {
        let store = ProLicenceStore(defaults: scratch())
        let old = Mint.token(id: "lic_old", exp: now + 3 * 24 * 3600)
        let fresh = Mint.token(id: "lic_new", exp: now + 14 * 24 * 3600)
        store.token = old
        let failed = await ProLicenceSync.run(store: store, network: FakeNet(), verifier: Mint.verifier, now: now)
        XCTAssertFalse(failed)
        XCTAssertEqual(store.token, old, "a failed refresh keeps the key")
        let bad = await ProLicenceSync.run(store: store, network: FakeNet(fresh: "garbage"), verifier: Mint.verifier, now: now)
        XCTAssertFalse(bad)
        XCTAssertEqual(store.token, old, "an unverifiable replacement is ignored")
        let ok = await ProLicenceSync.run(store: store, network: FakeNet(fresh: fresh), verifier: Mint.verifier, now: now)
        XCTAssertTrue(ok)
        XCTAssertEqual(store.token, fresh)
        // A key with weeks left is not refreshed.
        let far = Mint.token(id: "lic_far", exp: now + 60 * 24 * 3600)
        store.token = far
        let skipped = await ProLicenceSync.run(store: store, network: FakeNet(fresh: fresh), verifier: Mint.verifier, now: now)
        XCTAssertFalse(skipped)
        XCTAssertEqual(store.token, far)
    }

    func testLicenceProviderFollowsTheStoredKey() async {
        let store = ProLicenceStore(defaults: scratch())
        let provider = LicenceProvider(store: store, verifier: Mint.verifier, now: { 1_800_000_000 })
        var granted = await provider.grant()
        XCTAssertNil(granted)
        store.token = Mint.token(exp: now + 1000)
        granted = await provider.grant()
        XCTAssertEqual(granted, .license)
        store.token = Mint.token(id: "lic_x", exp: now + 1000)
        _ = store.acceptRevocations(Mint.revocations(iat: 1, ids: ["lic_x"]), publicKeys: [Mint.b64(Mint.key.publicKey.rawRepresentation)])
        granted = await provider.grant()
        XCTAssertNil(granted, "a revoked key stops granting")
    }

    func testLicenceOwnPurchaseAndSuiteCoexistAndNothingRevokesTheOthers() async {
        let own = Switch(true), suite = Switch(true)
        let lic = ProLicenceStore(defaults: scratch())
        let store = ProStore(defaults: scratch())
        store.register(OwnPurchase(flag: own))
        store.register(LicenceProvider(store: lic, verifier: Mint.verifier, now: { 1_800_000_000 }))
        store.register(SuiteProvider(facts: suite))
        lic.token = Mint.token(exp: now + 100_000)
        await store.refresh()
        XCTAssertEqual(store.source, .store)
        own.set(false)
        await store.refresh()
        XCTAssertEqual(store.source, .license, "the purchase is gone: the key still unlocks")
        suite.set(false)
        await store.refresh()
        XCTAssertEqual(store.source, .license)
        lic.token = nil
        suite.set(true)
        await store.refresh()
        XCTAssertEqual(store.source, .suite, "the key is gone: the Suite still unlocks")
        suite.set(false)
        await store.refresh()
        XCTAssertNil(store.source)
    }

    #if os(macOS) && !APPSTORE
    func testTheDirectBuildKeepsAValidKeyAndRefusesAGarbageOne() async {
        let d = scratch()
        let store = ProStore(defaults: d)
        XCTAssertTrue(store.isFreeOnlyBuild)
        await store.activateLicence("BLP1.garbage.garbage")
        XCTAssertNil(store.licenceStore.token, "a key that does not verify is never kept")
        XCTAssertNotNil(store.message)
        XCTAssertFalse(store.isPro)
    }
    #endif

    func testCacheRoundTrip() {
        let d = scratch()
        for f in ProFeature.allCases { XCTAssertFalse(ProCache.allows(f, defaults: d)) }
        ProCache.write(.suite, defaults: d)
        XCTAssertEqual(ProCache.source(d), .suite)
        for f in ProFeature.allCases { XCTAssertTrue(ProCache.allows(f, defaults: d)) }
        ProCache.write(nil, defaults: d)
        XCTAssertNil(ProCache.source(d))
    }

    // MARK: - Builds

    func testTheDirectDownloadIsFreeOnlyAndTheAppStoreBuildIsNot() {
        #if os(macOS) && !APPSTORE
        XCTAssertTrue(ProBuild.isFreeOnlyBuild)
        #else
        XCTAssertFalse(ProBuild.isFreeOnlyBuild)
        #endif
    }

    #if !APPSTORE
    func testTheDirectBuildHasNoProviderSoNothingEverUnlocks() async {
        let d = scratch()
        let store = ProStore(defaults: d)
        await store.refresh()
        XCTAssertFalse(store.isPro)
        XCTAssertFalse(store.canBuyInApp)
        XCTAssertTrue(store.isFreeOnlyBuild)
        XCTAssertFalse(ProCache.allows(.keepAwake, defaults: d))
    }
    #endif

    // MARK: - The free daily speed-test allowance

    func testTwoFreeRunsADayPerKind() {
        let d = scratch()
        let now = day(10)
        XCTAssertEqual(SpeedAllowance.freePerDay, 2)
        XCTAssertTrue(SpeedAllowance.consume(.internet, isPro: false, defaults: d, now: now, calendar: utc))
        XCTAssertTrue(SpeedAllowance.consume(.internet, isPro: false, defaults: d, now: now, calendar: utc))
        XCTAssertFalse(SpeedAllowance.consume(.internet, isPro: false, defaults: d, now: now, calendar: utc), "the third is refused")
        XCTAssertEqual(SpeedAllowance.used(.internet, defaults: d, now: now, calendar: utc), 2, "a refused run records nothing")
        XCTAssertEqual(SpeedAllowance.remaining(.internet, isPro: false, defaults: d, now: now, calendar: utc), 0)
        XCTAssertFalse(SpeedAllowance.canRun(.internet, isPro: false, defaults: d, now: now, calendar: utc))
    }

    func testKindsAreCountedSeparately() {
        let d = scratch()
        let now = day(10)
        for _ in 0..<2 { XCTAssertTrue(SpeedAllowance.consume(.internet, isPro: false, defaults: d, now: now, calendar: utc)) }
        XCTAssertTrue(SpeedAllowance.canRun(.disk, isPro: false, defaults: d, now: now, calendar: utc))
        XCTAssertEqual(SpeedAllowance.remaining(.disk, isPro: false, defaults: d, now: now, calendar: utc), 2)
        XCTAssertTrue(SpeedAllowance.consume(.disk, isPro: false, defaults: d, now: now, calendar: utc))
        XCTAssertEqual(SpeedAllowance.remaining(.disk, isPro: false, defaults: d, now: now, calendar: utc), 1)
    }

    func testTheAllowanceResetsOnTheNextLocalDay() {
        let d = scratch()
        for _ in 0..<2 { SpeedAllowance.consume(.internet, isPro: false, defaults: d, now: day(10, hour: 23), calendar: utc) }
        XCTAssertFalse(SpeedAllowance.canRun(.internet, isPro: false, defaults: d, now: day(10, hour: 23), calendar: utc))
        XCTAssertTrue(SpeedAllowance.canRun(.internet, isPro: false, defaults: d, now: day(11, hour: 0), calendar: utc))
        XCTAssertEqual(SpeedAllowance.used(.internet, defaults: d, now: day(11, hour: 0), calendar: utc), 0)
    }

    func testProIsUnmeteredAndNeverWritesACounter() {
        let d = scratch()
        for _ in 0..<10 { XCTAssertTrue(SpeedAllowance.consume(.disk, isPro: true, defaults: d, now: day(10), calendar: utc)) }
        XCTAssertNil(SpeedAllowance.remaining(.disk, isPro: true, defaults: d, now: day(10), calendar: utc), "nil = unlimited")
        XCTAssertEqual(SpeedAllowance.used(.disk, defaults: d, now: day(10), calendar: utc), 0)
    }

    // MARK: - The migration decision

    func testTheMigrationSheetAsksOnlyWhenFreeUsingSomethingLockedAndNotYetHandled() {
        typealias M = ProMigration
        XCTAssertTrue(M.shouldPrompt(isPro: false, inUse: [.scheduledTests], handled: false))
        XCTAssertFalse(M.shouldPrompt(isPro: true, inUse: [.scheduledTests], handled: false), "Pro never asks")
        XCTAssertFalse(M.shouldPrompt(isPro: false, inUse: [], handled: false), "nothing in use, nothing to say")
        XCTAssertFalse(M.shouldPrompt(isPro: false, inUse: [.customColors], handled: true), "handled once stays handled")
        XCTAssertEqual(M.dismissedKey, "blip.pro.migrationHandled")
    }

    // MARK: - Mac migration: detect and turn off (scratch preferences)

    func testNothingConfiguredMeansNothingToTellThem() {
        let m = ProMigrationMac(defaults: scratch())
        XCTAssertEqual(m.inUse(), [])
        XCTAssertNil(m.promptFeatures(isPro: false))
    }

    func testDetectsEachProFeatureThatIsConfigured() {
        let d = scratch()
        let m = ProMigrationMac(defaults: d)

        d.set(true, forKey: "netSpeedAutoRun")
        XCTAssertEqual(m.inUse(), [.scheduledTests])
        d.set(false, forKey: "netSpeedAutoRun")
        d.set(true, forKey: "diskSpeedAutoRun")
        XCTAssertEqual(m.inUse(), [.scheduledTests])
        d.set(false, forKey: "diskSpeedAutoRun")

        d.set("MENU_BAR", forKey: "accentColorOverride")
        XCTAssertEqual(m.inUse(), [.customColors], "monochrome counts")
        d.set("3A7BD5", forKey: "accentColorOverride")
        XCTAssertEqual(m.inUse(), [.customColors], "a custom colour counts")
        d.set("", forKey: "accentColorOverride")
        XCTAssertEqual(m.inUse(), [], "category colours are free")

        d.set(Data([1, 2, 3]), forKey: "diskSpeedTestBookmark")
        XCTAssertEqual(m.inUse(), [.externalDisks])
        d.removeObject(forKey: "diskSpeedTestBookmark")

        d.set(true, forKey: KeepAwake.Keys.lidClosed)
        XCTAssertEqual(m.inUse(), [.keepAwake])
        d.set(false, forKey: KeepAwake.Keys.lidClosed)
        d.set(true, forKey: KeepAwake.Keys.jiggle)
        XCTAssertEqual(m.inUse(), [.keepAwake])
        d.set(false, forKey: KeepAwake.Keys.jiggle)
        XCTAssertEqual(m.inUse(keepAwakeActive: true), [.keepAwake], "a running Keep Awake counts")
        XCTAssertEqual(m.inUse(), [])
    }

    func testAnInstalledLocationDatabaseIsNotAUsage() {
        let d = scratch()
        d.set(true, forKey: "geoipAutoUpdate")
        d.set(true, forKey: "traceMapShown")
        XCTAssertEqual(ProMigrationMac(defaults: d).inUse(), [])
    }

    func testPromptListsEverythingInUseAndStopsOnceHandledOrPro() {
        let d = scratch()
        let m = ProMigrationMac(defaults: d)
        d.set(true, forKey: "diskSpeedAutoRun")
        d.set("MENU_BAR", forKey: "accentColorOverride")
        XCTAssertEqual(m.promptFeatures(isPro: false), [.scheduledTests, .customColors])
        XCTAssertNil(m.promptFeatures(isPro: true))
        m.markHandled()
        XCTAssertNil(m.promptFeatures(isPro: false))
        XCTAssertTrue(m.isHandled)
    }

    func testTurnOffSwitchesOffExactlyTheListedFeaturesAndMarksItHandled() {
        let d = scratch()
        let m = ProMigrationMac(defaults: d)
        d.set(true, forKey: "netSpeedAutoRun")
        d.set(true, forKey: "diskSpeedAutoRun")
        d.set("3A7BD5", forKey: "accentColorOverride")
        d.set(Data([9]), forKey: "diskSpeedTestBookmark")
        d.set(true, forKey: KeepAwake.Keys.lidClosed)
        d.set(true, forKey: KeepAwake.Keys.jiggle)
        d.set(false, forKey: KeepAwake.Keys.keepDisplayOn)   // an ordinary preference: left alone

        let used = m.inUse()
        XCTAssertEqual(Set(used), [.scheduledTests, .customColors, .externalDisks, .keepAwake])
        m.turnOff(used)

        XCTAssertFalse(d.bool(forKey: "netSpeedAutoRun"))
        XCTAssertFalse(d.bool(forKey: "diskSpeedAutoRun"))
        XCTAssertEqual(d.string(forKey: "accentColorOverride"), "", "back to category colours")
        XCTAssertNil(d.data(forKey: "diskSpeedTestBookmark"))
        XCTAssertFalse(d.bool(forKey: KeepAwake.Keys.lidClosed))
        XCTAssertFalse(d.bool(forKey: KeepAwake.Keys.jiggle))
        XCTAssertEqual(d.object(forKey: KeepAwake.Keys.keepDisplayOn) as? Bool, false)
        XCTAssertTrue(d.bool(forKey: ProMigration.dismissedKey))
        XCTAssertEqual(m.inUse(), [])
        XCTAssertNil(m.promptFeatures(isPro: false), "the sheet does not return")
    }

    func testTurnOffTouchesOnlyWhatWasListed() {
        let d = scratch()
        let m = ProMigrationMac(defaults: d)
        d.set(true, forKey: "netSpeedAutoRun")
        d.set("MENU_BAR", forKey: "accentColorOverride")
        m.turnOff([.customColors])
        XCTAssertEqual(d.string(forKey: "accentColorOverride"), "")
        XCTAssertTrue(d.bool(forKey: "netSpeedAutoRun"), "not listed, not touched")
    }

    func testUnlockLeavesTheSheetPendingUntilTheyChoose() {
        let d = scratch()
        let m = ProMigrationMac(defaults: d)
        d.set(true, forKey: "netSpeedAutoRun")
        // "Unlock Blip Pro" only opens the Pro tab or the App Store: nothing is written.
        XCTAssertFalse(m.isHandled)
        XCTAssertNotNil(m.promptFeatures(isPro: false), "it returns next launch")
    }

    // MARK: - The model gate

    func testTheGateReadsTheCachedEntitlementAndMetersTheFreeRuns() {
        let gate = ProGate.backed(by: scratch())
        XCTAssertFalse(gate.allows(.keepAwake))
        XCTAssertTrue(gate.canRun(.internet))
        XCTAssertTrue(gate.consume(.internet))
        XCTAssertTrue(gate.consume(.internet))
        XCTAssertFalse(gate.consume(.internet), "today's 2 free runs are spent")
        XCTAssertFalse(gate.canRun(.internet))
        XCTAssertTrue(gate.canRun(.disk), "disk is counted separately")

        let pro = ProGate.backed(by: proDefaults())
        XCTAssertTrue(pro.allows(.keepAwake))
        for _ in 0..<5 { XCTAssertTrue(pro.consume(.internet)) }
        XCTAssertTrue(ProGate.unlocked.allows(.automation))
    }

    // MARK: Keep Awake

    func testKeepAwakeDoesNotStartWhileLockedAndSaysWhy() {
        let k = KeepAwake()
        k.defaults = scratch()
        k.assertions = MockPowerAssertions()
        k.extrasBackend = nil
        k.gate = .backed(by: scratch())
        k.start(.oneHour)
        XCTAssertFalse(k.isActive)
        XCTAssertNotNil(k.notice)
        k.toggle()
        XCTAssertFalse(k.isActive, "the row's switch is gated the same way")
    }

    func testKeepAwakeStartsWithProAndIsReleasedWhenProIsLost() {
        let assertions = MockPowerAssertions()
        let k = KeepAwake()
        k.defaults = scratch()
        k.assertions = assertions
        k.extrasBackend = nil
        let entitlement = proDefaults()
        k.gate = .backed(by: entitlement)
        k.start(.indefinitely)
        XCTAssertTrue(k.isActive)
        XCTAssertEqual(assertions.held.count, 1)

        k.enforceEntitlement()
        XCTAssertTrue(k.isActive, "still entitled")

        ProCache.write(nil, defaults: entitlement)
        k.enforceEntitlement()
        XCTAssertFalse(k.isActive, "released when it is running without the entitlement")
        XCTAssertTrue(assertions.held.isEmpty)
    }

    // MARK: Speed testers

    func testTheInternetSpeedTestStopsAfterTwoFreeRunsAndSaysSo() {
        let t = SpeedTester()
        t.gate = .backed(by: scratch())
        t.server = .openSpeedTest(baseURL: "http://127.0.0.1:9")
        for _ in 0..<2 {
            t.start()
            XCTAssertTrue(t.isRunning)
            t.cancel()
        }
        t.start()
        XCTAssertFalse(t.isRunning, "the third run of the day does not start")
        guard case .failed(let message) = t.phase else { return XCTFail("phase: \(t.phase)") }
        XCTAssertTrue(message.contains("2 free speed tests"), message)
    }

    func testRunOnceReportsASpentAllowanceAsAFailure() async {
        let d = scratch()
        for _ in 0..<2 { SpeedAllowance.consume(.internet, isPro: false, defaults: d) }
        let t = SpeedTester()
        t.gate = .backed(by: d)
        do {
            _ = try await t.runOnce(server: .openSpeedTest(baseURL: "http://127.0.0.1:9"), timeout: 5)
            XCTFail("expected the spent allowance to refuse the run")
        } catch let e as SpeedTestRunFailure {
            XCTAssertTrue(e.message.contains("2 free speed tests"), e.message)
        } catch {
            XCTFail("\(error)")
        }
    }

    func testScheduledInternetTestsAreProOnly() {
        let t = SpeedTester()
        t.gate = .backed(by: scratch())
        t.autoRun = true
        XCTAssertFalse(t.autoRun)
        t.resumeAutoRun(every: 5)
        XCTAssertFalse(t.autoRun, "the launch resume is gated too")

        let pro = SpeedTester()
        pro.gate = .backed(by: proDefaults())
        pro.server = .openSpeedTestPublic       // never an immediate run against the public widget
        pro.resumeAutoRun(every: 5)
        XCTAssertTrue(pro.autoRun)
        pro.autoRun = false
    }

    func testTheDiskSpeedTestStopsAfterTwoFreeRuns() {
        let d = scratch()
        for _ in 0..<2 { SpeedAllowance.consume(.disk, isPro: false, defaults: d) }
        let t = DiskSpeedTester(gate: .backed(by: d))
        t.start()
        XCTAssertFalse(t.isRunning)
        XCTAssertEqual(t.lastError, ProGate.allowanceSpentMessage)
    }

    func testScheduledDiskTestsAreProOnly() {
        let t = DiskSpeedTester(gate: .backed(by: scratch()))
        t.autoRun = true
        XCTAssertFalse(t.autoRun)
        t.resumeAutoRun(every: 5)
        XCTAssertFalse(t.autoRun)
    }

    func testExternalVolumesAreProOnlyForTheDiskTest() {
        let t = DiskSpeedTester(gate: .backed(by: scratch()))
        t.runOn(mountPoint: "/Volumes/Anything", label: "Anything")
        XCTAssertFalse(t.isRunning)
        XCTAssertEqual(t.locationLabel, "Boot volume")
        XCTAssertNotNil(t.lastError)
        t.chooseLocation()   // gated before any open panel appears
        XCTAssertEqual(t.locationLabel, "Boot volume")
    }

    // MARK: Disk, traceroute, processes

    func testFreeShowsTheBootVolumeAndNoDriveHealth() {
        var disk = DiskStats()
        disk.volumes = [VolumeInfo(name: "Macintosh HD", mountPoint: "/", totalBytes: 10, freeBytes: 5),
                        VolumeInfo(name: "Scratch", mountPoint: "/Volumes/Scratch", totalBytes: 10, freeBytes: 5)]
        disk.smartStatus = "Verified"
        disk.drives = [Fixtures.drive(name: "APPLE SSD", percentageUsed: 8, tempC: 41, healthy: true)]

        var free = disk
        SystemMonitor.applyFreeLimits(to: &free, allows: { _ in false })
        XCTAssertEqual(free.volumes.map(\.mountPoint), ["/"])
        XCTAssertTrue(free.drives.isEmpty)
        XCTAssertEqual(free.smartStatus, "")

        var pro = disk
        SystemMonitor.applyFreeLimits(to: &pro, allows: { _ in true })
        XCTAssertEqual(pro.volumes.count, 2)
        XCTAssertEqual(pro.drives.count, 1)
        XCTAssertEqual(pro.smartStatus, "Verified")
    }

    func testRecommendationsDoNotNagAboutDriveHealthTheFreeAppHides() {
        var s = SystemSnapshot()
        s.disk.drives = [Fixtures.drive(name: "APPLE SSD", percentageUsed: 99, tempC: 41, healthy: false)]
        XCTAssertTrue(RecommendationsEngine.analyze(s).contains { $0.id.hasPrefix("smart-") }, "with drive data the warning exists")
        SystemMonitor.applyFreeLimits(to: &s.disk, allows: { _ in false })
        let driveIDs = RecommendationsEngine.analyze(s).map(\.id).filter { $0.hasPrefix("smart-") || $0.hasPrefix("ssd-life-") }
        XCTAssertTrue(driveIDs.isEmpty)
    }

    #if !APPSTORE
    func testLockedDiskMonitorSkipsTheHealthReads() {
        let m = DiskMonitor()
        m.gate = .backed(by: scratch())
        let s = m.read()
        XCTAssertTrue(s.drives.isEmpty)
        XCTAssertEqual(s.smartStatus, "")
        XCTAssertFalse(s.volumes.isEmpty, "the basic disk usage stays")
    }

    func testTracerouteNeverStartsWhileLocked() async {
        let monitor = SystemMonitor(defaults: scratch())
        monitor.gate = .backed(by: scratch())
        await monitor.startTraceroute(host: "127.0.0.1")
        let state = await monitor.tracerouteHops()
        XCTAssertFalse(state.running)
    }
    #endif

    func testEndingAProcessIsRefusedWhileLocked() async {
        let monitor = SystemMonitor(defaults: scratch())
        monitor.gate = .backed(by: scratch())
        let r = await monitor.killProcess(pid: 99_999, force: false)
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.message.contains("Blip Pro"), r.message)
    }

    // MARK: Cable Speed Test

    func testTheCableSpeedTestModelDoesNotStartWhileLocked() {
        let model = LineQualityModel(defaults: scratch())
        model.host = "127.0.0.1"
        model.isAllowed = { false }
        model.start()
        XCTAssertFalse(model.running)
        XCTAssertNil(model.measurements)
    }

    // MARK: - Intents

    private func withIntentDefaults(_ defaults: UserDefaults, _ body: () async throws -> Void) async rethrows {
        let saved = (AppIntentsEnvironment.defaults, AppIntentsEnvironment.keepAwake, AppIntentsEnvironment.volumesProvider)
        AppIntentsEnvironment.defaults = defaults
        defer {
            AppIntentsEnvironment.defaults = saved.0
            AppIntentsEnvironment.keepAwake = saved.1
            AppIntentsEnvironment.volumesProvider = saved.2
        }
        try await body()
    }

    /// Every App Intent, built the way Shortcuts builds it, with whatever parameters it needs.
    private func everyIntent() -> [(name: String, run: () async throws -> Void)] {
        let metric = GetMetricIntent()
        metric.metric = MetricEntity(descriptor: MetricCatalog.all[0])
        let getSetting = GetSettingIntent()
        getSetting.setting = SettingEntity(descriptor: BlipSettingDescriptor.descriptor(for: "showCPU")!)
        let setSetting = SetSettingIntent()
        setSetting.setting = SettingEntity(descriptor: BlipSettingDescriptor.descriptor(for: "showCPU")!)
        setSetting.value = "false"
        let bench = RunBenchmarkIntent()
        bench.profile = .quick
        let awake = KeepMacAwakeIntent()
        awake.duration = .oneHour
        let drive = RunDriveSpeedTestIntent()
        drive.volume = VolumeEntity(volume: VolumeInfo(name: "Macintosh HD", mountPoint: "/", totalBytes: 1, freeBytes: 1))
        drive.size = .small
        let net = RunNetworkSpeedTestIntent()
        let trace = RunTracerouteIntent()
        trace.host = "1.1.1.1"; trace.duration = 3; trace.keepRunning = false
        let open = OpenTracerouteWindowIntent()
        return [
            ("Get System Metric", { _ = try await metric.perform() }),
            ("Get Blip Setting", { _ = try await getSetting.perform() }),
            ("Set Blip Setting", { _ = try await setSetting.perform() }),
            ("Run Benchmark", { _ = try await bench.perform() }),
            ("Keep Mac Awake", { _ = try await awake.perform() }),
            ("Let Mac Sleep", { _ = try await LetMacSleepIntent().perform() }),
            ("Run Drive Speed Test", { _ = try await drive.perform() }),
            ("Run Network Speed Test", { _ = try await net.perform() }),
            ("Run Traceroute", { _ = try await trace.perform() }),
            ("Stop Traceroute", { _ = try await StopTracerouteIntent().perform() }),
            ("Open Traceroute Map", { _ = try await open.perform() }),
        ]
    }

    func testEveryIntentThrowsProRequiredWhenLocked() async {
        await withIntentDefaults(scratch()) {
            let intents = everyIntent()
            XCTAssertEqual(intents.count, 11, "a new App Intent must be added here and gated")
            for item in intents {
                do {
                    try await item.run()
                    XCTFail("\(item.name) ran without Pro")
                } catch let e as BlipIntentError {
                    guard case .proRequired = e else { return XCTFail("\(item.name): \(e)") }
                } catch {
                    XCTFail("\(item.name): \(error)")
                }
            }
        }
    }

    func testTheIntentsWorkWhenUnlocked() async throws {
        let d = proDefaults()
        try await withIntentDefaults(d) {
            // Get / Set Setting
            let key = "showCPU"
            let descriptor = BlipSettingDescriptor.descriptor(for: key)!
            let get = GetSettingIntent()
            get.setting = SettingEntity(descriptor: descriptor)
            _ = try await get.perform()
            let set = SetSettingIntent()
            set.setting = SettingEntity(descriptor: descriptor)
            set.value = "false"
            _ = try await set.perform()
            XCTAssertEqual(d.object(forKey: key) as? Bool, false)

            // Get System Metric
            let source = MockMetricSource()
            source.snapshot = Fixtures.snapshot()
            AppIntentsEnvironment.metricSource = source
            defer { AppIntentsEnvironment.metricSource = nil }
            let metric = GetMetricIntent()
            metric.metric = MetricEntity(descriptor: MetricCatalog.descriptor(forRawID: "cpu.usage")!)
            let value = try await metric.perform()
            XCTAssertEqual(value.value, 42.5)

            // Keep Awake
            let k = KeepAwake()
            k.defaults = d
            k.assertions = MockPowerAssertions()
            k.extrasBackend = nil
            k.gate = .backed(by: d)
            AppIntentsEnvironment.keepAwake = k
            let awake = KeepMacAwakeIntent()
            awake.duration = .indefinitely
            _ = try await awake.perform()
            XCTAssertTrue(k.isActive)
            _ = try await LetMacSleepIntent().perform()
            XCTAssertFalse(k.isActive)

            // Drive and network speed tests (mocked runners): Pro is unmetered
            AppIntentsEnvironment.volumesProvider = {
                [VolumeInfo(name: "Macintosh HD", mountPoint: "/", totalBytes: 1, freeBytes: 1),
                 VolumeInfo(name: "External", mountPoint: "/Volumes/External", totalBytes: 1, freeBytes: 1)]
            }
            AppIntentsEnvironment.diskSpeedRunner = { _, _ in
                DiskSpeedResult(writeMBps: 1, readMBps: 2, randomReadIOPS: nil, timestamp: Date())
            }
            AppIntentsEnvironment.networkSpeedRunner = { _ in NetSpeedResult(downMbps: 100, upMbps: 50, timestamp: Date()) }
            defer {
                AppIntentsEnvironment.diskSpeedRunner = { size, mountPoint in
                    try await IntentDiskSpeedRunner.run(size: size, mountPoint: mountPoint)
                }
                AppIntentsEnvironment.networkSpeedRunner = nil
                AppIntentsEnvironment.tracerouteControl = nil
            }
            for mount in ["/", "/Volumes/External", "/", "/"] {
                let drive = RunDriveSpeedTestIntent()
                drive.volume = VolumeEntity(volume: VolumeInfo(name: "x", mountPoint: mount, totalBytes: 1, freeBytes: 1))
                drive.size = .small
                _ = try await drive.perform()
            }
            for _ in 0..<3 { _ = try await RunNetworkSpeedTestIntent().perform() }

            // Stop Traceroute (mocked control)
            var stopped = false
            AppIntentsEnvironment.tracerouteControl = TracerouteControl(
                start: { _ in }, stop: { stopped = true }, poll: { ([], false) })
            _ = try await StopTracerouteIntent().perform()
            XCTAssertTrue(stopped)
        }
    }

    func testTheVolumeListIsTheBootVolumeOnlyWhileLocked() async {
        await withIntentDefaults(scratch()) {
            AppIntentsEnvironment.volumesProvider = AppIntentsEnvironment.liveVolumesProvider
            let listed = AppIntentsEnvironment.volumesProvider()
            XCTAssertTrue(listed.allSatisfy { $0.mountPoint == "/" })
        }
    }

    func testTheSpentAllowanceMessageIsPlain() {
        let text = String(localized: BlipIntentError.speedAllowanceSpent.localizedStringResource)
        XCTAssertTrue(text.contains("2 free speed tests"), text)
    }
}
