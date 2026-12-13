import XCTest
import SwiftUI
@testable import Blip

#if os(macOS) && APPSTORE
/// Renders the purchase screen off-screen for App Store Connect's in-app purchase review screenshot:
/// 1440 x 900 points at 2x (2880 x 1800 px, an accepted Mac size), no window, no overlays. The display
/// price is read at run time from /tmp/blip-shot-price in the QA guest (StoreKit cannot load the
/// product there, and no price is kept in the repository); without that file the test is skipped.
/// `soren run Blip pro-shot-render`.
@MainActor
final class ProShotRenderTests: XCTestCase {
    func testRenderPurchaseScreen() throws {
        let raw = try XCTUnwrap(try? String(contentsOfFile: "/tmp/blip-shot-price", encoding: .utf8), "no price file")
        let price = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        try XCTSkipIf(price.isEmpty, "no price supplied")
        ProStore.shared.setDisplayPriceForScreenshot(price)
        let view = ZStack {
            Color(nsColor: .windowBackgroundColor)
            ProSheet().frame(width: 600, height: 700)
        }
        .frame(width: 1440, height: 900)
        .environment(\.colorScheme, .light)
        // ImageRenderer skips AppKit-backed views such as ScrollView, so host the view in an
        // off-screen window and draw it into a 2x bitmap.
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        host.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 2880, pixelsHigh: 1800, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        rep.size = host.bounds.size
        host.cacheDisplay(in: host.bounds, to: rep)
        XCTAssertEqual(rep.pixelsWide, 2880)
        XCTAssertEqual(rep.pixelsHigh, 1800)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: "/tmp/blip-iap-review.png"))
    }
}
#endif
