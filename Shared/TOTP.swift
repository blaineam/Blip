import Foundation
import CryptoKit
import Security

/// RFC 6238 TOTP implementation for helper-app IPC authentication.
/// The HMAC key is derived from a fixed seed AND a random per-install key kept in the
/// shared container (`bliphelper_key`, owner-only). The seed alone is public (this repo is
/// open source), so on its own it would let any local process on the machine, sandboxed
/// apps included, mint valid tokens for the loopback helper port.
enum TOTP {
    private static let secret: SymmetricKey = {
        var seed = Data("com.blainemiller.Blip.HelperAuth.v1".utf8)
        if let key = installKey() { seed.append(key) }
        let hash = SHA256.hash(data: seed)
        return SymmetricKey(data: hash)
    }()

    /// Reads the per-install key, creating it (32 CSPRNG bytes, mode 0600, exclusive create so
    /// the app and the helper racing at first launch agree on one value) when absent.
    /// Returns nil only if the shared container is unusable; the seed-only key is then used.
    private static func installKey() -> Data? {
        let url = HelperConstants.sharedContainerURL.appendingPathComponent("bliphelper_key")
        func read() -> Data? {
            guard let d = try? Data(contentsOf: url), d.count == 32 else { return nil }
            return d
        }
        if let d = read() { return d }
        // The App Group container directory may not exist yet (first launch, unsigned CI hosts).
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        if fd >= 0 {
            let written = bytes.withUnsafeBytes { write(fd, $0.baseAddress, 32) }
            close(fd)
            if written == 32 { return Data(bytes) }
            unlink(url.path)
            return nil
        }
        // Lost the race: the winner may not have finished writing yet.
        for _ in 0..<20 {
            if let d = read() { return d }
            usleep(50_000)
        }
        return nil
    }

    private static let period: UInt64 = 30
    private static let digits = 6

    /// Generate a TOTP token for the current time window (`at` is a test seam).
    static func generate(at date: Date = Date()) -> String {
        let counter = UInt64(date.timeIntervalSince1970) / period
        return code(for: counter)
    }

    /// Validate a TOTP token, allowing +/- 1 time step drift (`at` is a test seam).
    static func validate(_ token: String, at date: Date = Date()) -> Bool {
        let counter = UInt64(date.timeIntervalSince1970) / period
        for offset: Int64 in [-1, 0, 1] {
            let c = UInt64(max(0, Int64(counter) + offset))
            if code(for: c) == token {
                return true
            }
        }
        return false
    }

    private static func code(for counter: UInt64) -> String {
        var c = counter.bigEndian
        let data = withUnsafeBytes(of: &c) { Data($0) }
        let hmac = HMAC<Insecure.SHA1>.authenticationCode(for: data, using: secret)
        let bytes = Array(hmac)
        let offset = Int(bytes[bytes.count - 1] & 0x0f)
        let value = (UInt32(bytes[offset]) & 0x7f) << 24 |
                    UInt32(bytes[offset + 1]) << 16 |
                    UInt32(bytes[offset + 2]) << 8 |
                    UInt32(bytes[offset + 3])
        let otp = value % 1_000_000
        return String(format: "%06d", otp)
    }
}
