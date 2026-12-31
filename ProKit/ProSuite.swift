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
//  Reading a Suite bought in ANOTHER app needs the shared keychain access groups and CloudKit
//  container; the package uses them when this build carries them and skips them otherwise.
//  Without them Blip still honours a Suite subscription bought inside Blip.
//

import Foundation

/// The Suite answer, behind a protocol so tests drive the provider without StoreKit.
protocol ProSuiteFacts: Sendable {
    /// True while an active Suite or Ultimate entitlement covers Blip.
    func covers() async -> Bool
    /// The plan behind that answer, or nil when it cannot be read.
    func plan() async -> SuiteMemberPlan?
}

extension ProSuiteFacts {
    func plan() async -> SuiteMemberPlan? { nil }
}

struct SuiteProvider: ProProvider {
    let facts: ProSuiteFacts
    func grant() async -> ProSource? { await facts.covers() ? .suite : nil }
}

#if (APPSTORE || os(iOS)) && canImport(MillerSuite)
import MillerSuite

struct MillerSuiteFacts: ProSuiteFacts {
    static let bundleID = "com.blainemiller.Blip"
    private let suite: SuiteAccess?

    init(suite: SuiteAccess? = MillerSuiteFacts.makeSuite()) { self.suite = suite }

    func covers() async -> Bool {
        guard let suite else { return false }
        await suite.refresh()
        return await suite.covers(bundleID: Self.bundleID)
    }

    func plan() async -> SuiteMemberPlan? {
        guard let current = await suite?.current, current.isActive(at: Date()) else { return nil }
        return SuiteMemberPlan(isUltimate: current.tier == .ultimate, isLifetime: current.isLifetime)
    }

    /// The private app list (copied in by Scripts/sync-paywall-art.sh, never committed) plus Blip
    /// itself, so a plan bought here works even in a build without the list.
    static func catalog(registryJSON: Data?) -> SuiteCatalog {
        var catalog = registryJSON.flatMap { try? SuiteCatalog(registryJSON: $0) } ?? SuiteCatalog()
        catalog.families[bundleID] = .utility
        return catalog
    }

    /// The package picks the shared keychain groups and iCloud container from the
    /// `MillerSuiteIdentifier` Info.plist key, and leaves out what this build is not entitled to.
    static func makeSuite() -> SuiteAccess? {
        guard let url = Bundle.main.url(forResource: "AppleRootCA-G3", withExtension: "cer"),
              let der = try? Data(contentsOf: url) else { return nil }
        let registry = Bundle.main.url(forResource: "miller-suite-registry", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }
        return SuiteAccess.standard(bundleID: bundleID, catalog: catalog(registryJSON: registry),
                                    trust: AppleChainTrust(rootCertificateDER: der))
    }
}
#endif
