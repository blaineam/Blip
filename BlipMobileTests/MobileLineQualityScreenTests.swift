import XCTest
import SwiftUI
@testable import BlipMobile

// The Line Test screen hosted in a real window on the simulator (run in the silent Hank guest,
// not on the owner's host Mac): the form is present and the Speed tab links to it.

@MainActor
final class MobileLineQualityScreenTests: XCTestCase {
    func testFormShowsHostFieldAndRunButton() {
        let hosted = Hosted(ScrollView { LineQualityView().padding() })
        XCTAssertTrue(hosted.accessibilityStrings.contains("linetest.run"), "\(hosted.accessibilityStrings)")
        XCTAssertTrue(hosted.accessibilityStrings.contains("linetest.host"))
        hosted.close()
    }

    func testVerdictCardRenders() {
        let m = LineMeasurements(target: .g10,
                                 link: LineLinkInfo(interface: "en5", medium: .ethernet, speedMbps: 1_000, fullDuplex: true))
        let hosted = Hosted(LineVerdictCard(verdict: LineQualityVerdict.evaluate(m), measurements: m))
        XCTAssertTrue(hosted.accessibilityStrings.contains("linetest.verdict"))
        hosted.close()
    }
}
