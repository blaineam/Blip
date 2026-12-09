import Foundation
import Network

// Wired-interface support for the Line Test on iPhone and iPad.
//
// With a USB-C Ethernet adapter plugged in, iOS still routes most traffic over Wi-Fi, so a test
// that follows the routing table would measure the wrong link. The runner asks `WiredInterface`
// for the adapter's interface and binds every socket to it (IP_BOUND_IF / IPV6_BOUND_IF).
// `DeviceUSBLimit` is the other half: a phone whose own USB port is slower than the target must be
// reported as host-limited, never as a bad cable.

enum WiredInterface {
    struct Found: Equatable, Sendable {
        var name: String
        var index: UInt32
    }

    /// The first wired-Ethernet interface the system reports, or nil (no adapter, or no link).
    /// NWPathMonitor answers asynchronously, so this waits up to `timeout` seconds for the first path.
    static func find(timeout: Double = 1.0) -> Found? {
        let monitor = NWPathMonitor(requiredInterfaceType: .wiredEthernet)
        let box = Box()
        let sem = DispatchSemaphore(value: 0)
        monitor.pathUpdateHandler = { path in
            box.set(path.availableInterfaces.first { $0.type == .wiredEthernet })
            sem.signal()
        }
        monitor.start(queue: DispatchQueue(label: "blip.linetest.wired"))
        _ = sem.wait(timeout: .now() + timeout)
        monitor.cancel()
        guard let i = box.get() else { return nil }
        let idx = if_nametoindex(i.name)
        return idx == 0 ? nil : Found(name: i.name, index: idx)
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var value: NWInterface?
        func set(_ v: NWInterface?) { lock.lock(); value = v; lock.unlock() }
        func get() -> NWInterface? { lock.lock(); defer { lock.unlock() }; return value }
    }
}

enum DeviceUSBLimit {
    /// Practical ceiling of the device's own USB port in Mbit/s, from its hardware model identifier
    /// (`iPhone16,1`). nil = unknown or not USB-limited in a way we can name. iOS exposes no API for
    /// the port's speed, so this is a table: USB 2.0 (480 Mbit/s) on Lightning iPhones, the non-Pro
    /// USB-C iPhones (15, 15 Plus, 16, 16 Plus, 16e) and USB 3 (10 Gbit/s) on the Pro models.
    static func mbps(forModel id: String) -> Int? {
        guard id.hasPrefix("iPhone"), let (major, minor) = parse(id) else { return nil }
        switch (major, minor) {
        case (_, _) where major < 15: return 480                  // Lightning
        case (15, 2), (15, 3): return 480                         // iPhone 14 Pro / Pro Max (Lightning)
        case (15, 4), (15, 5): return 480                         // iPhone 15, 15 Plus
        case (16, 1), (16, 2): return 10_000                      // iPhone 15 Pro, Pro Max
        case (17, 3), (17, 4), (17, 5): return 480                // iPhone 16, 16 Plus, 16e
        case (17, 1), (17, 2): return 10_000                      // iPhone 16 Pro, Pro Max
        default: return nil                                       // newer than this table: don't guess
        }
    }

    private static func parse(_ id: String) -> (Int, Int)? {
        let nums = id.dropFirst("iPhone".count).split(separator: ",")
        guard nums.count == 2, let a = Int(nums[0]), let b = Int(nums[1]) else { return nil }
        return (a, b)
    }

    /// This device's hardware identifier on iOS; nil elsewhere (Macs have no USB cap worth naming).
    static var currentModel: String? {
        #if os(iOS)
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var buf = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &buf, &size, nil, 0)
        let id = String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return id.hasPrefix("iPhone") ? id : nil   // simulators report arm64/x86_64: no limit
        #else
        return nil
        #endif
    }

    static var current: Int? { currentModel.flatMap { mbps(forModel: $0) } }
}
