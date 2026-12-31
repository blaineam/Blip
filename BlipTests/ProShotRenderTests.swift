import XCTest
import SwiftUI
@testable import Blip

#if os(macOS) && APPSTORE
/// Renders the purchase screen off-screen for App Store Connect's in-app purchase review screenshot:
/// 1440 x 900 points at 2x (2880 x 1800 px, an accepted Mac size), no window, no overlays. The display
/// price is read at run time from /tmp/blip-shot-price in the QA guest (StoreKit cannot load the
/// product there, and no price is kept in the repository). Without that file, as in the regular
/// suite, every variant still renders with a placeholder price and no review screenshot is written.
/// `soren run Blip pro-shot-render`.
@MainActor
final class ProShotRenderTests: XCTestCase {
    private struct Variant { let name: String; let w: CGFloat; let h: CGFloat; let dark: Bool; let content: CGFloat }
    private let variants = [
        Variant(name: "mac-light", w: 1440, h: 900, dark: false, content: 1440),
        Variant(name: "mac-dark", w: 1440, h: 900, dark: true, content: 1440),
        Variant(name: "phone-light", w: 390, h: 844, dark: false, content: 390),
        Variant(name: "phone-dark", w: 390, h: 844, dark: true, content: 390),
        Variant(name: "settings-light", w: 640, h: 760, dark: false, content: 640),
    ]

    func testRenderPurchaseScreen() throws {
        let supplied = (try? String(contentsOfFile: "/tmp/blip-shot-price", encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        ProStore.shared.setDisplayPriceForScreenshot(supplied.isEmpty ? "$0.00" : supplied)
        defer { ProStore.shared.setDisplayPriceForScreenshot(nil) }
        try FileManager.default.createDirectory(atPath: "/tmp/blip-shots", withIntermediateDirectories: true)
        for v in variants {
            let png = try render(v)
            try png.write(to: URL(fileURLWithPath: "/tmp/blip-shots/\(v.name).png"))
        }
        // The App Store Connect review screenshot: the Mac window at 2880 x 1800.
        guard !supplied.isEmpty else { return }
        try? FileManager.default.removeItem(atPath: "/tmp/blip-iap-review.png")
        try FileManager.default.copyItem(atPath: "/tmp/blip-shots/mac-light.png", toPath: "/tmp/blip-iap-review.png")
    }

    private func render(_ v: Variant) throws -> Data {
        // ImageRenderer skips AppKit-backed views such as ScrollView, so host the view in an
        // off-screen window and draw it into a 2x bitmap.
        let view = BlipPlansView()
            .frame(width: v.content, height: v.h)
            .frame(width: v.w, height: v.h)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, v.dark ? .dark : .light)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: v.w, height: v.h)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: v.dark ? .darkAqua : .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        host.layoutSubtreeIfNeeded()
        let px = Int(v.w * 2), py = Int(v.h * 2)
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: py, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertEqual(rep.pixelsWide, px)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}
#endif
