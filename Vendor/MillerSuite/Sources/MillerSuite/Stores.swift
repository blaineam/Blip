import Foundation
import Security
#if canImport(CloudKit)
import CloudKit
#endif

/// A place the portable entitlement is kept. Stores hold the JWS pair; none is trusted without `SuiteVerifier`.
public protocol SuiteEntitlementStore: Sendable {
    var name: String { get }
    func load() async throws -> SuiteEntitlement?
    func save(_ entitlement: SuiteEntitlement) async throws
    func clear() async throws
    /// Apple-signed refunds, of one-time purchases and of subscription periods, kept beside the entitlement so that other
    /// apps and devices stop honouring older copies. A store that does not implement these keeps none.
    func loadRevocations() async throws -> [String]
    func saveRevocations(_ transactions: [String]) async throws
    /// The best plan that covers `family`, kept beside the one entitlement: a Miller Suite and a Player Won plan can both
    /// be running, and one record cannot carry both to the other apps. A store that does not implement these keeps none.
    func load(family: AppFamily) async throws -> SuiteEntitlement?
    func save(_ entitlement: SuiteEntitlement, family: AppFamily) async throws
    func clear(family: AppFamily) async throws
}

extension SuiteEntitlementStore {
    public func loadRevocations() async throws -> [String] { [] }
    public func saveRevocations(_ transactions: [String]) async throws {}
    public func load(family: AppFamily) async throws -> SuiteEntitlement? { nil }
    public func save(_ entitlement: SuiteEntitlement, family: AppFamily) async throws {}
    public func clear(family: AppFamily) async throws {}
}

public actor InMemoryEntitlementStore: SuiteEntitlementStore {
    public nonisolated let name: String
    private var value: SuiteEntitlement?
    public var saves = 0
    public init(name: String = "memory", value: SuiteEntitlement? = nil) { self.name = name; self.value = value }
    public func load() async throws -> SuiteEntitlement? { value }
    public func save(_ e: SuiteEntitlement) async throws { value = e; saves += 1 }
    public func clear() async throws { value = nil }
    private var revocations: [String] = []
    public func loadRevocations() async throws -> [String] { revocations }
    public func saveRevocations(_ transactions: [String]) async throws { revocations = transactions }
    private var families: [AppFamily: SuiteEntitlement] = [:]
    public func load(family: AppFamily) async throws -> SuiteEntitlement? { families[family] }
    public func save(_ e: SuiteEntitlement, family: AppFamily) async throws { families[family] = e }
    public func clear(family: AppFamily) async throws { families[family] = nil }
}

/// Keychain item shared by every suite app through an access group (`<TeamID>.<shared group>`).
/// `synchronizable` additionally rides iCloud Keychain for people who have it on.
public struct KeychainEntitlementStore: SuiteEntitlementStore {
    public let name: String
    private let accessGroup: String?
    private let service: String
    private let synchronizable: Bool
    private let dataProtection: Bool

    /// `dataProtection` matters on macOS only: without it an item lands in the file keychain, which ignores access groups,
    /// so another app sees nothing or asks for the person's password. It needs the group in the signed entitlements.
    public init(accessGroup: String?, service: String, synchronizable: Bool = false, dataProtection: Bool = false,
                name: String = "keychain") {
        self.accessGroup = accessGroup; self.service = service; self.synchronizable = synchronizable
        self.dataProtection = dataProtection; self.name = name
    }

    private func query(account: String = "current") -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecAttrSynchronizable as String: synchronizable ? kCFBooleanTrue as Any : kCFBooleanFalse as Any]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        if dataProtection { q[kSecUseDataProtectionKeychain as String] = true }
        return q
    }

    public func load() async throws -> SuiteEntitlement? {
        try read(account: "current").map(SuiteEntitlement.decode)
    }

    public func save(_ e: SuiteEntitlement) async throws { try write(e.encoded(), account: "current") }

    public func load(family: AppFamily) async throws -> SuiteEntitlement? {
        try read(account: "family.\(family.rawValue)").map(SuiteEntitlement.decode)
    }

    public func save(_ e: SuiteEntitlement, family: AppFamily) async throws {
        try write(e.encoded(), account: "family.\(family.rawValue)")
    }

    public func clear(family: AppFamily) async throws { try delete(account: "family.\(family.rawValue)") }

    public func loadRevocations() async throws -> [String] {
        try read(account: "revoked").map { try JSONDecoder().decode([String].self, from: $0) } ?? []
    }

    public func saveRevocations(_ transactions: [String]) async throws {
        try write(JSONEncoder().encode(transactions), account: "revoked")
    }

    private func read(account: String) throws -> Data? {
        var q = query(account: account); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw SuiteError.store("keychain read \(status)") }
        return data
    }

    private func write(_ data: Data, account: String) throws {
        let update = SecItemUpdate(query(account: account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw SuiteError.store("keychain update \(update)") }
        var add = query(account: account)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { throw SuiteError.store("keychain add \(status)") }
    }

    public func clear() async throws { try delete(account: "current") }

    private func delete(account: String) throws {
        let status = SecItemDelete(query(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SuiteError.store("keychain delete \(status)") }
    }
}

#if canImport(CloudKit)
/// One record, `SuiteEntitlement/current`, in the owner's private database of the shared container
/// (the suite's shared `iCloud.` container). Needs the container in every app's entitlements; never touches our servers.
public struct CloudKitEntitlementStore: SuiteEntitlementStore {
    public let name = "cloudkit"
    private let containerID: String
    private let enabled: Bool
    /// `enabled: false` makes the store inert (load finds nothing, save and clear do nothing) instead of touching CloudKit.
    /// `CKContainer(identifier:)` traps when the container is not in the app's entitlements, so apps pass the same build flag that adds the
    /// entitlement. On macOS the entitlement is also read from the signed binary, so a missing one disables the store on its
    /// own; so does a simulator. `SuiteSharing.stores()` handles all of this.
    public init(containerID: String, enabled: Bool = true) {
        self.containerID = containerID
        self.enabled = enabled && CloudKitEntitlementStore.isProvisioned(containerID)
    }

    /// False on a simulator, and on a Mac whose signed binary does not list the container. Elsewhere there is no public way
    /// to read entitlements, so it answers true and relies on `enabled`.
    static func isProvisioned(_ containerID: String) -> Bool {
        if EntitlementValue.isSimulator { return false }
        #if os(macOS)
        return EntitlementValue.ofThisProcess("com.apple.developer.icloud-container-identifiers").contains { $0 == containerID }
        #else
        return true
        #endif
    }

    private var recordID: CKRecord.ID { CKRecord.ID(recordName: "current") }
    /// Same record type and field as the entitlement, so the schema does not change.
    private var revocationID: CKRecord.ID { CKRecord.ID(recordName: "revoked") }
    private var db: CKDatabase { CKContainer(identifier: containerID).privateCloudDatabase }

    public func load() async throws -> SuiteEntitlement? {
        try await read(recordID).map(SuiteEntitlement.decode)
    }

    public func save(_ e: SuiteEntitlement) async throws { try await write(e.encoded(), to: recordID) }

    private func familyID(_ family: AppFamily) -> CKRecord.ID { CKRecord.ID(recordName: "family.\(family.rawValue)") }

    public func load(family: AppFamily) async throws -> SuiteEntitlement? {
        try await read(familyID(family)).map(SuiteEntitlement.decode)
    }

    public func save(_ e: SuiteEntitlement, family: AppFamily) async throws {
        try await write(e.encoded(), to: familyID(family))
    }

    public func clear(family: AppFamily) async throws { try await delete(familyID(family)) }

    public func loadRevocations() async throws -> [String] {
        try await read(revocationID).map { try JSONDecoder().decode([String].self, from: $0) } ?? []
    }

    public func saveRevocations(_ transactions: [String]) async throws {
        try await write(JSONEncoder().encode(transactions), to: revocationID)
    }

    private func read(_ id: CKRecord.ID) async throws -> Data? {
        guard enabled else { return nil }
        do { return try await db.record(for: id)["payload"] as? Data }
        catch let e as CKError where e.code == .unknownItem || e.code == .zoneNotFound { return nil }
    }

    private func write(_ data: Data, to id: CKRecord.ID) async throws {
        guard enabled else { return }
        let record: CKRecord
        do { record = try await db.record(for: id) }
        catch let err as CKError where err.code == .unknownItem { record = CKRecord(recordType: "SuiteEntitlement", recordID: id) }
        record["payload"] = data as CKRecordValue
        _ = try await db.save(record)
    }

    public func clear() async throws { try await delete(recordID) }

    private func delete(_ id: CKRecord.ID) async throws {
        guard enabled else { return }
        do { _ = try await db.deleteRecord(withID: id) } catch let e as CKError where e.code == .unknownItem {}
    }
}
#endif
