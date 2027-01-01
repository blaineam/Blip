import Foundation

/// An extension Apple puts in the certificates it signs App Store purchases with, and in no others under the same root.
/// Only macOS can list a certificate's extensions, so this reads the DER itself. It says no to anything it cannot follow.
struct CertificateMarker {
    /// The object identifier as it is encoded in the certificate.
    let identifier: [UInt8]

    /// 1.2.840.113635.100.6.11.1, in the certificate that signs.
    static let appStoreLeaf = CertificateMarker(identifier: [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x06, 0x0B, 0x01])
    /// 1.2.840.113635.100.6.2.1, in the one that issued it.
    static let appStoreIntermediate = CertificateMarker(identifier: [0x2A, 0x86, 0x48, 0x86, 0xF7, 0x63, 0x64, 0x06, 0x02, 0x01])

    /// Certificate ::= { tbsCertificate { ..., [3] { { { extnID, critical?, extnValue }, ... } } }, algorithm, signature }
    func isPresent(in certificate: Data) -> Bool {
        let whole = DER(certificate)
        guard let outer = whole.only(0x30), let parts = outer.elements(), parts.count == 3, parts[0].tag == 0x30,
              let fields = parts[0].value.elements() else { return false }
        let holders = fields.filter { $0.tag == 0xA3 }
        guard holders.count == 1, let extensions = holders[0].value.only(0x30)?.elements() else { return false }
        return extensions.contains { entry in
            guard entry.tag == 0x30, let identifier = entry.value.elements()?.first else { return false }
            return identifier.tag == 0x06 && identifier.value.bytes.elementsEqual(self.identifier)
        }
    }
}

/// A run of DER elements: one-byte tag, definite length, value.
private struct DER {
    let bytes: ArraySlice<UInt8>
    init(_ data: Data) { bytes = [UInt8](data)[...] }
    private init(_ bytes: ArraySlice<UInt8>) { self.bytes = bytes }

    /// The elements one after another, or nil when they do not fill the run exactly.
    func elements() -> [(tag: UInt8, value: DER)]? {
        var found: [(tag: UInt8, value: DER)] = [], rest = bytes
        while let tag = rest.popFirst() {
            guard var length = rest.popFirst().map(Int.init) else { return nil }
            if length >= 0x80 {
                // Long form: the low bits count the length bytes. Three hold 16 MB, far more than a certificate.
                let count = length & 0x7F
                guard (1...3).contains(count), rest.count >= count else { return nil }
                length = rest.prefix(count).reduce(0) { $0 << 8 | Int($1) }
                rest = rest.dropFirst(count)
            }
            guard rest.count >= length else { return nil }
            found.append((tag, DER(rest.prefix(length))))
            rest = rest.dropFirst(length)
        }
        return found
    }

    /// The value of the single element that fills the run, if it has this tag.
    func only(_ tag: UInt8) -> DER? {
        guard let all = elements(), all.count == 1, all[0].tag == tag else { return nil }
        return all[0].value
    }
}
