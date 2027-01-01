//
//  ProLicence.swift
//  Blip
//
//  Blip Pro for the Mac direct download and the Homebrew cask. Those builds sell nothing and
//  take no payment: a Miller Suite or Ultimate subscriber holds a signed licence key from the
//  shared licensing service, and this file checks it OFFLINE against the public keys pinned in
//  the app. The key is `BLP1.<claims>.<Ed25519 signature>` (the Licensing repo's
//  docs/LICENCE-FORMAT.md); the verifier below mirrors its Swift client so the same vectors
//  hold. Apple builds (App Store Mac, iPhone, iPad) never read this: they have StoreKit and the
//  Suite entitlement, and Apple forbids unlock keys there (guideline 3.1.1).
//
//  The key is one more provider in a union. It never removes an own purchase or a Suite grant,
//  and a refresh that fails never removes the stored key.
//

import CryptoKit
import Foundation

enum ProLicenceConfig {
    static let prefix = "BLP1"
    /// The catalog app id a licence's `p` claim must equal. The Windows and Linux direct builds
    /// are the same app id.
    static let app = "blip-desktop"
    static let offlineGraceSeconds: Int64 = 7 * 24 * 3600
    static let refreshWindowSeconds: Int64 = 7 * 24 * 3600
    /// For how long after expiry the service still trades a licence for a fresh one.
    static let refreshUntilSeconds: Int64 = 30 * 24 * 3600
    /// How often a running Blip repeats the background pass.
    static let syncEvery: Duration = .seconds(6 * 3600)
    /// The service answering refresh and revocation requests, and the public keys pinned for it
    /// (Ed25519, base64url; public by nature). A copy of the Licensing repo's clients/endpoints.json.
    static let baseURL = URL(string: "https://licensed.wemiller.com")!
    static let publicKeys = ["z9RNhJ6Qevnl3Zp3mw3nLZ-NJtcx1kmNEAU_s5m2PAQ"]
}

struct ProLicenceClaims: Equatable, Sendable {
    let id: String
    let app: String
    let features: Set<String>
    let account: String
    let expires: Int64
    let holder: String
}

enum ProLicenceStatus: Equatable, Sendable {
    case active(ProLicenceClaims)
    case grace(ProLicenceClaims)
    case invalid(String)

    var unlocked: Bool {
        switch self { case .active, .grace: true; case .invalid: false }
    }
}

struct ProLicenceVerifier: Sendable {
    private let keys: [Curve25519.Signing.PublicKey]

    init(publicKeys: [String] = ProLicenceConfig.publicKeys) {
        keys = publicKeys.compactMap { Self.strictBase64URL($0).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) } }
    }

    func verify(_ token: String, now: Int64, revoked: Set<String> = []) -> ProLicenceStatus {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ".")
        guard parts.count == 3, parts[0] == ProLicenceConfig.prefix else { return .invalid("malformed") }
        guard let sig = Self.strictBase64URL(parts[2]), sig.count == 64 else { return .invalid("malformed") }
        let message = Data("\(parts[0]).\(parts[1])".utf8)
        guard keys.contains(where: { $0.isValidSignature(sig, for: message) }) else { return .invalid("signature") }
        guard let claims = Self.claims(parts[1]) else { return .invalid("malformed") }
        guard claims.app == ProLicenceConfig.app else { return .invalid("product") }
        guard claims.features.contains("pro") || claims.features.contains("all") else { return .invalid("features") }
        if revoked.contains(claims.id) { return .invalid("revoked") }
        if claims.expires == 0 || now < claims.expires { return .active(claims) }
        return now < claims.expires + ProLicenceConfig.offlineGraceSeconds ? .grace(claims) : .invalid("expired")
    }

    private static func claims(_ b64: String) -> ProLicenceClaims? {
        guard let raw = strictBase64URL(b64),
              let obj = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any],
              (obj["v"] as? NSNumber)?.intValue == 1,
              let id = obj["id"] as? String, !id.isEmpty,
              let account = obj["a"] as? String, !account.isEmpty else { return nil }
        return ProLicenceClaims(
            id: id, app: obj["p"] as? String ?? "",
            features: Set((obj["f"] as? [Any])?.compactMap { $0 as? String } ?? []),
            account: account, expires: (obj["exp"] as? NSNumber)?.int64Value ?? 0, holder: obj["h"] as? String ?? "")
    }

    /// Strict unpadded base64url: padding, the standard alphabet, whitespace and non-canonical input are refused.
    static func strictBase64URL(_ s: String) -> Data? {
        guard !s.isEmpty, s.utf8.allSatisfy({ ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) || $0 == 0x2D || $0 == 0x5F }) else { return nil }
        var std = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while std.count % 4 != 0 { std += "=" }
        guard let data = Data(base64Encoded: std) else { return nil }
        let again = data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return again == s ? data : nil
    }
}

/// Where the licence and the newest revocation list live. Preferences hold them (the key is bound
/// to an account, not a device, and only ever unlocks a free app feature set), behind a type so
/// tests use a scratch suite.
struct ProLicenceStore: @unchecked Sendable {
    let defaults: UserDefaults
    static let tokenKey = "blip.pro.licence"
    static let revocationKey = "blip.pro.revocations"

    var token: String? {
        get { defaults.string(forKey: Self.tokenKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.tokenKey) }
    }

    /// The newest accepted list: `iat` plus ids. Only a strictly newer, validly signed list replaces it.
    var revoked: (iat: Int64, ids: Set<String>) {
        guard let d = defaults.dictionary(forKey: Self.revocationKey),
              let iat = (d["iat"] as? NSNumber)?.int64Value, let ids = d["ids"] as? [String] else { return (0, []) }
        return (iat, Set(ids))
    }

    func acceptRevocations(_ text: String, publicKeys: [String] = ProLicenceConfig.publicKeys) -> Bool {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: ".")
        let prefix = String(ProLicenceConfig.prefix.dropLast()) + "R1"
        guard parts.count == 3, parts[0] == prefix,
              let sig = ProLicenceVerifier.strictBase64URL(parts[2]), sig.count == 64,
              let body = ProLicenceVerifier.strictBase64URL(parts[1]),
              let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let ids = obj["ids"] as? [Any] else { return false }
        let message = Data("\(parts[0]).\(parts[1])".utf8)
        let signed = publicKeys.contains { key in
            ProLicenceVerifier.strictBase64URL(key).flatMap { try? Curve25519.Signing.PublicKey(rawRepresentation: $0) }?.isValidSignature(sig, for: message) ?? false
        }
        let strings = ids.compactMap { $0 as? String }
        let iat = (obj["iat"] as? NSNumber)?.int64Value ?? 0
        guard signed, strings.count == ids.count, iat > revoked.iat else { return false }
        defaults.set(["iat": iat, "ids": strings], forKey: Self.revocationKey)
        return true
    }
}

/// Grants Pro while the stored licence verifies. The one provider of the Mac direct and Homebrew builds.
struct LicenceProvider: ProProvider {
    let store: ProLicenceStore
    let verifier: ProLicenceVerifier
    let now: @Sendable () -> Int64

    init(store: ProLicenceStore, verifier: ProLicenceVerifier = ProLicenceVerifier(), now: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970) }) {
        self.store = store; self.verifier = verifier; self.now = now
    }

    func grant() async -> ProSource? {
        guard let token = store.token, verifier.verify(token, now: now(), revoked: store.revoked.ids).unlocked else { return nil }
        return .license
    }
}

/// The two network calls, behind a type so tests stay offline. A failure is silent: it never removes a licence.
protocol ProLicenceNetwork: Sendable {
    func refresh(token: String) async -> String?
    func revocations() async -> String?
}

struct LiveProLicenceNetwork: ProLicenceNetwork {
    func refresh(token: String) async -> String? {
        var req = URLRequest(url: ProLicenceConfig.baseURL.appendingPathComponent("v1/licence/refresh"))
        req.httpMethod = "POST"
        req.timeoutInterval = 15
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["app": ProLicenceConfig.app])
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return obj["licence"] as? String
    }

    func revocations() async -> String? {
        var req = URLRequest(url: ProLicenceConfig.baseURL.appendingPathComponent("v1/revocations/blip"))
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

enum ProLicenceSync {
    /// Takes the newest revocation list, then trades the stored licence for a fresh one when it is within a week of
    /// expiry, or up to 30 days past it. The fresh one must verify before it replaces the old; nothing here ever
    /// removes a licence. No licence (or one too old to refresh) means no call.
    @discardableResult
    static func run(store: ProLicenceStore, network: ProLicenceNetwork, verifier: ProLicenceVerifier = ProLicenceVerifier(), now: Int64 = Int64(Date().timeIntervalSince1970)) async -> Bool {
        // Read as of time 0: what the licence says matters here, not whether it still unlocks.
        guard let token = store.token, case .active(let claims) = verifier.verify(token, now: 0),
              claims.expires == 0 || now <= claims.expires + ProLicenceConfig.refreshUntilSeconds else { return false }
        if let list = await network.revocations() { _ = store.acceptRevocations(list) }
        // Stored only in place of the licence it was traded for: another may have been entered meanwhile.
        guard !store.revoked.ids.contains(claims.id),
              claims.expires != 0, now + ProLicenceConfig.refreshWindowSeconds >= claims.expires,
              let fresh = await network.refresh(token: token), store.token == token,
              verifier.verify(fresh, now: now, revoked: store.revoked.ids).unlocked else { return false }
        store.token = fresh
        return true
    }
}
