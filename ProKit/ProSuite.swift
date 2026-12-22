//
//  ProSuite.swift
//  Blip
//
//  Blip Pro is free for Miller Suite and Ultimate subscribers. The Suite is a subscription sold
//  by the owner's other apps (or this one); Apple signs every receipt, and the shared
//  `MillerSuite` package verifies them on the device against the bundled Apple root. This file
//  only turns that answer into one more `ProProvider`. It never revokes anything: the store
//  merges providers as a union, so an own purchase and a Suite entitlement each keep Pro
//  alone, and one lapsing never touches the other.
//
//  Reading a Suite bought in ANOTHER app needs the shared keychain access group and CloudKit
//  container; they are used when this build carries them and quietly skipped otherwise.
//  Without them Blip still honours a Suite subscription bought inside Blip.
//

import Foundation

/// The Suite answer, behind a protocol so tests drive the provider without StoreKit.
protocol ProSuiteFacts: Sendable {
    /// True while an active Suite or Ultimate entitlement covers Blip.
    func covers() async -> Bool
}

struct SuiteProvider: ProProvider {
    let facts: ProSuiteFacts
    func grant() async -> ProSource? { await facts.covers() ? .suite : nil }
}

#if (APPSTORE || os(iOS)) && canImport(MillerSuite)
import MillerSuite
import Security

/// Which entitlements this running build carries. CloudKit and the shared keychain group abort or
/// fail when the app is not signed with them (simulator hosts, unsigned dev builds), so ask first.
enum ProRuntimeEntitlements {
    private typealias CreateFn = @convention(c) (CFAllocator?) -> CFTypeRef?
    private typealias CopyFn = @convention(c) (CFTypeRef, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> CFTypeRef?

    static func value(for key: String) -> Any? {
        guard let handle = dlopen(nil, RTLD_NOW),
              let create = dlsym(handle, "SecTaskCreateFromSelf"),
              let copy = dlsym(handle, "SecTaskCopyValueForEntitlement") else { return nil }
        let createFn = unsafeBitCast(create, to: CreateFn.self)
        let copyFn = unsafeBitCast(copy, to: CopyFn.self)
        guard let task = createFn(nil) else { return nil }
        return copyFn(task, key as CFString, nil)
    }

    static var hasCloudKit: Bool {
        (value(for: "com.apple.developer.icloud-services") as? [String])?.contains { $0.hasPrefix("CloudKit") } ?? false
    }

    static var hasSuiteKeychainGroup: Bool {
        (value(for: "keychain-access-groups") as? [String])?.contains { $0.hasSuffix("com.blainemiller.suite") } ?? false
    }
}

struct MillerSuiteFacts: ProSuiteFacts {
    static let bundleID = "com.blainemiller.Blip"
    private let suite: SuiteAccess?

    init(suite: SuiteAccess? = MillerSuiteFacts.makeSuite()) { self.suite = suite }

    func covers() async -> Bool {
        guard let suite else { return false }
        await suite.refresh()
        return await suite.covers(bundleID: Self.bundleID)
    }

    /// Production receipts always count; debug and Xcode builds also accept sandbox and Xcode
    /// receipts, and so do TestFlight and App Review builds (they carry a sandbox receipt).
    static func acceptedEnvironments() -> Set<SuiteEnvironment> {
        #if DEBUG
        return [.production, .sandbox, .xcode]
        #else
        // KVC: the typed property is deprecated in iOS 18 and warnings are errors.
        let sandbox = (Bundle.main.value(forKey: "appStoreReceiptURL") as? URL)?.lastPathComponent == "sandboxReceipt"
        return sandbox ? [.production, .sandbox] : [.production]
        #endif
    }

    static func makeSuite() -> SuiteAccess? {
        guard let url = Bundle.main.url(forResource: "AppleRootCA-G3", withExtension: "cer"),
              let der = try? Data(contentsOf: url) else { return nil }
        let catalog = SuiteCatalog.seeded
        let verifier = SuiteVerifier(
            trust: AppleChainTrust(rootCertificateDER: der),
            allowedBundleIDs: catalog.sellingBundleIDs,
            acceptedEnvironments: acceptedEnvironments())
        let teamPrefix = Bundle.main.object(forInfoDictionaryKey: "AppIdentifierPrefix") as? String
        let group = ProRuntimeEntitlements.hasSuiteKeychainGroup ? teamPrefix.map { "\($0)com.blainemiller.suite" } : nil
        var stores: [any SuiteEntitlementStore] = []
        if group != nil {
            stores.append(KeychainEntitlementStore(accessGroup: group, service: "com.blainemiller.suite.entitlement"))
        }
        if ProRuntimeEntitlements.hasCloudKit { stores.append(CloudKitEntitlementStore(containerID: "iCloud.com.blainemiller.suite")) }
        return SuiteAccess(verifier: verifier, stores: stores, own: StoreKitSuiteSource(bundleID: bundleID), catalog: catalog)
    }
}

extension SuiteCatalog {
    /// The apps whose Suite subscription Blip honours. The shared package used to carry this list and no longer does, so Blip keeps the
    /// same one here: updating the package changes nothing about who has Pro.
    static let seeded: SuiteCatalog = {
        let games = [
            "com.blainemiller.Tilebreak", "com.blainemiller.zap", "com.blainemiller.pinline", "com.blainemiller.Kern",
            "com.cenode.Tri-Add", "com.blainemiller.ridgeshot", "com.blainemiller.parlor",
        ]
        let utilities = [
            "com.blainemiller.Deepsi", "com.blainemiller.Blip", "com.blaineam.kith", "com.blainemiller.ReSpace",
            "com.blaineam.Ari", "com.blaineam.Embr", "com.blainemiller.Luma", "com.blaineam.Mi-Speaks",
            "com.blainemiller.OwlPano", "com.blaineam.revela", "com.blainemiller.Sami", "com.blainemiller.SightQuick",
            "com.cenode.TechyOwlFlyer", "com.wemiller.afterglow",
        ]
        let families = games.map { ($0, AppFamily.game) } + utilities.map { ($0, AppFamily.utility) }
        return SuiteCatalog(families: Dictionary(uniqueKeysWithValues: families))
    }()
}
#endif
