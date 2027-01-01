import Foundation
import CryptoKit

public enum SuiteError: Error, Equatable, Sendable {
    case malformed, unsupportedAlgorithm, untrustedChain, badSignature
    case wrongBundle(String), notASuiteProduct(String), revoked, wrongEnvironment(String)
    case renewalMismatch, expired, store(String)
}

enum Base64URL {
    static func decode(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }
    static func encode(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// A parsed compact JWS (header.payload.signature), signature not yet checked.
struct CompactJWS {
    let signingInput: Data
    let payload: Data
    let signature: Data
    let algorithm: String
    let x5c: [Data]

    private struct SignedPayload: Decodable { var signedDate: Double? }
    /// When the App Store signed it, as the payload says; nil when it does not. Counts only once the signature is checked.
    var signedAt: Date? {
        (try? JSONDecoder().decode(SignedPayload.self, from: payload))?.signedDate.map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    init(_ token: String) throws {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, let h = Base64URL.decode(parts[0]), let p = Base64URL.decode(parts[1]),
              let s = Base64URL.decode(parts[2]),
              let header = try? JSONSerialization.jsonObject(with: h) as? [String: Any] else { throw SuiteError.malformed }
        guard let alg = header["alg"] as? String else { throw SuiteError.malformed }
        algorithm = alg
        x5c = ((header["x5c"] as? [String]) ?? []).compactMap { Data(base64Encoded: $0) }
        signingInput = Data((parts[0] + "." + parts[1]).utf8)
        payload = p
        signature = s
    }
}

/// Supplies the key that signed a JWS, after deciding whether to trust its certificate chain. `date` is when it was signed.
public protocol SuiteTrust: Sendable {
    func leafKey(chain: [Data], at date: Date) throws -> P256.Signing.PublicKey
}

/// How far this device's clock may be behind the App Store's. A wrong time zone set by hand is up to 14 hours out.
let signedDateTolerance: TimeInterval = 86_400

/// Checks a JWS signature with a trusted key. Only ES256, which is what the App Store signs with.
/// The certificates have to be valid when the App Store signed, not now: a purchase outlives the certificate it was signed
/// with. Without a signed date they have to be valid now.
func verifySignature(_ jws: CompactJWS, trust: SuiteTrust, at now: Date) throws {
    guard jws.algorithm == "ES256" else { throw SuiteError.unsupportedAlgorithm }
    guard jws.signature.count == 64, let sig = try? P256.Signing.ECDSASignature(rawRepresentation: jws.signature) else { throw SuiteError.badSignature }
    let signed = jws.signedAt ?? now
    guard signed <= now.addingTimeInterval(signedDateTolerance) else { throw SuiteError.untrustedChain }
    let key = try trust.leafKey(chain: jws.x5c, at: signed)
    guard key.isValidSignature(sig, for: jws.signingInput) else { throw SuiteError.badSignature }
}
