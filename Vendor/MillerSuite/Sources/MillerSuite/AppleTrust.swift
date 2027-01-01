import Foundation
import CryptoKit
import Security

/// Validates the `x5c` chain of an App Store JWS against Apple Root CA G3 and Apple's App Store markers, then returns the
/// leaf key. Same rules as Apple's own server library: valid when signed, pinned root, marked leaf and intermediate.
/// StoreKit Testing in Xcode signs with one certificate it makes itself, which this refuses.
/// The root is supplied by the caller (bundled in `Resources`, fingerprint-checked by `Scripts/fetch-apple-root.sh`).
public struct AppleChainTrust: SuiteTrust {
    private let rootDER: Data
    public init(rootCertificateDER: Data) { self.rootDER = rootCertificateDER }

    public func leafKey(chain: [Data], at date: Date) throws -> P256.Signing.PublicKey {
        guard chain.count >= 2, let root = SecCertificateCreateWithData(nil, rootDER as CFData) else { throw SuiteError.untrustedChain }
        let certs = chain.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        guard certs.count == chain.count else { throw SuiteError.untrustedChain }
        var trust: SecTrust?
        guard SecTrustCreateWithCertificates(certs as CFArray, SecPolicyCreateBasicX509(), &trust) == errSecSuccess, let trust else {
            throw SuiteError.untrustedChain
        }
        SecTrustSetAnchorCertificates(trust, [root] as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, true)
        SecTrustSetVerifyDate(trust, date as CFDate)
        guard SecTrustEvaluateWithError(trust, nil) else { throw SuiteError.untrustedChain }
        // The path that was validated (leaf, intermediate, root), which need not be the order the certificates came in.
        guard let path = SecTrustCopyCertificateChain(trust) as? [SecCertificate], path.count >= 3,
              CertificateMarker.appStoreLeaf.isPresent(in: SecCertificateCopyData(path[0]) as Data),
              CertificateMarker.appStoreIntermediate.isPresent(in: SecCertificateCopyData(path[1]) as Data) else {
            throw SuiteError.untrustedChain
        }
        guard let key = SecCertificateCopyKey(certs[0]),
              let raw = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              let pub = try? P256.Signing.PublicKey(x963Representation: raw) else { throw SuiteError.untrustedChain }
        return pub
    }
}
