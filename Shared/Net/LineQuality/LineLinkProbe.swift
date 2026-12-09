import Foundation

// Which local interface carries traffic to the server, and what did it negotiate?
// SIOCGIFMEDIA is the same query `ifconfig en7 | grep media` makes; it works in the App Sandbox.

enum LineLinkProbe {
    /// Decoded media word: speed in Mbit/s (nil when the subtype carries none) and duplex.
    struct Media: Equatable {
        var medium: LineLinkInfo.Medium
        var speedMbps: Int?
        var fullDuplex: Bool?
        var active: Bool
    }

    // net/if_media.h
    private static let ifmEther: Int32 = 0x20
    private static let ifmIEEE80211: Int32 = 0x80
    private static let ifmNMask: Int32 = 0xe0
    private static let ifmTMask: Int32 = 0x0000_001f | 0x000f_0000
    private static let ifmFDX: Int32 = 0x0010_0000
    private static let ifmHDX: Int32 = 0x0020_0000
    private static let ifmAVALID: Int32 = 1
    private static let ifmACTIVE: Int32 = 2

    /// Ethernet subtype → Mbit/s. Pure, so it's unit-tested without hardware.
    static func ethernetSpeed(subtype: Int32) -> Int? {
        switch subtype {
        case 3, 12, 13: return 10                // 10baseT, STP, FL
        case 6, 7, 8, 9, 10: return 100          // 100baseTX/FX/T4/VG/T2
        case 11, 14, 15, 16, 24, 25: return 1000 // 1000base SX/LX/CX/T/CX-SGMII/KX
        case 18, 19, 20, 21, 26, 27, 28, 29: return 10_000   // 10G SR/LR/CX4/T/KX4/KR/CR1/ER
        case 22: return 2500                     // 2500baseT
        case 23: return 5000                     // 5000baseT
        case 30: return 20_000
        default: return nil
        }
    }

    static func decode(active word: Int32, status: Int32) -> Media {
        let type = word & ifmNMask
        let sub = word & ifmTMask
        let isActive = (status & ifmAVALID) != 0 ? (status & ifmACTIVE) != 0 : true
        if type == ifmEther {
            // Extended subtypes (IFM_X): 2500_SX = X(32), twinax = X(33/34), 10G_LRM = X(35), 2500_KX = X(36).
            var speed = ethernetSpeed(subtype: sub)
            if speed == nil {
                // IFM_X_SUBTYPE packs the high bits at <<11; recover the original number.
                let n = (sub & 0x1f) | ((sub & 0x000f_0000) >> 11)
                switch n {
                case 32, 36: speed = 2500
                case 33, 34, 35: speed = 10_000
                case 37, 38: speed = 40_000
                default: break
                }
            }
            let duplex: Bool? = (word & ifmFDX) != 0 ? true : (word & ifmHDX) != 0 ? false : nil
            return Media(medium: .ethernet, speedMbps: speed, fullDuplex: duplex, active: isActive)
        }
        if type == ifmIEEE80211 { return Media(medium: .wifi, speedMbps: nil, fullDuplex: nil, active: isActive) }
        return Media(medium: .other, speedMbps: nil, fullDuplex: nil, active: isActive)
    }

    /// `struct ifmediareq` is 44 bytes on Darwin (its trailing `ifm_ulist` pointer is packed), which
    /// Swift's layout rules can't reproduce, so it's a raw buffer: name[16], then current, mask,
    /// status, active and count as Int32s at offsets 16/20/24/28/32.
    static let ifmediareqSize = 44

    static func media(of interface: String) -> Media? {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var req = [UInt8](repeating: 0, count: ifmediareqSize)
        for (i, b) in interface.utf8.prefix(15).enumerated() { req[i] = b }
        // _IOWR('i', 56, struct ifmediareq)
        let code: UInt = 0xC000_0000 | (UInt(ifmediareqSize) << 16) | (UInt(UInt8(ascii: "i")) << 8) | 56
        guard ioctl(fd, code, &req) == 0 else { return nil }
        func word(_ off: Int) -> Int32 { req.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: Int32.self) } }
        return decode(active: word(28), status: word(24))
    }

    /// The interface the kernel would use to reach `host`: a connected UDP socket sends nothing but
    /// binds the route's source address, which we match back to an interface.
    static func interface(toward host: String) -> String? {
        var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_DGRAM, ai_protocol: 0,
                             ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "9", &hints, &res) == 0, let ai = res else { return nil }
        defer { freeaddrinfo(res) }
        let fd = socket(ai.pointee.ai_family, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen) == 0 else { return nil }
        var ss = sockaddr_storage()
        var len = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let ok = withUnsafeMutablePointer(to: &ss) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) == 0 }
        }
        guard ok else { return nil }

        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var cur = list
        while let p = cur {
            defer { cur = p.pointee.ifa_next }
            guard let a = p.pointee.ifa_addr, a.pointee.sa_family == ss.ss_family else { continue }
            if sameAddress(a, withUnsafePointer(to: &ss) { UnsafeRawPointer($0).assumingMemoryBound(to: sockaddr.self) }) {
                return String(cString: p.pointee.ifa_name)
            }
        }
        return nil
    }

    private static func sameAddress(_ a: UnsafePointer<sockaddr>, _ b: UnsafePointer<sockaddr>) -> Bool {
        if a.pointee.sa_family == sa_family_t(AF_INET) {
            return a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { x in
                b.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { y in x.pointee.sin_addr.s_addr == y.pointee.sin_addr.s_addr }
            }
        }
        if a.pointee.sa_family == sa_family_t(AF_INET6) {
            return a.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { x in
                b.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { y in
                    var p = x.pointee.sin6_addr, q = y.pointee.sin6_addr
                    return memcmp(&p, &q, 16) == 0
                }
            }
        }
        return false
    }

    static func info(toward host: String) -> LineLinkInfo? {
        guard let name = interface(toward: host) else { return nil }
        return info(forInterface: name)
    }

    static func info(forInterface name: String) -> LineLinkInfo? {
        guard let m = media(of: name) else {
            return LineLinkInfo(interface: name, medium: .unknown, speedMbps: nil, fullDuplex: nil)
        }
        return LineLinkInfo(interface: name, medium: m.medium, speedMbps: m.speedMbps, fullDuplex: m.fullDuplex)
    }
}
