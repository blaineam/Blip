import XCTest

// UI regressions for bugs these tests exposed (each fixed in its own commit).

final class SpeedServerRegressionTests: XCTestCase {
    /// Bug: the Speed tab read the self-hosted server address straight from UserDefaults in
    /// its body without observing it, so after entering an address in Settings and going
    /// back, the source menu still said "My server (not set)" and Configure still said
    /// "Set server…" until something unrelated re-rendered the screen.
    func testServerEnteredInSettingsShowsInSourceMenu() {
        let app = launchBlip(.seeded, ["-blip.route", "speed"])
        wait(app.el("speed.sourceMenu")).tap()
        wait(app.buttons["My server"]).tap()
        tap(app.el("speed.configure"), expecting: app.navigationBars["Settings"])
        let field = wait(app.el("settings.speedServer"))
        field.tap()
        field.typeText("192.0.2.50:3000")
        goBack(from: "Settings", to: "Speed", in: app)
        waitLabel(app.el("speed.sourceMenu"), contains: "192.0.2.50:3000")
        waitLabel(app.el("speed.configure"), contains: "Configure")
        app.el("speed.run").tap()
        waitLabel(app.el("speed.phase"), equals: "Mbps · down", 15)
        waitLabel(app.el("speed.result.down"), contains: "905 Mbps")
    }

}

// MARK: - Blip Pro (free build: -BlipUITestFree 1; every other test runs unlocked)

final class BlipProUITests: XCTestCase {
    func testFreeAppLocksSnapshotExportAndShowsTheOptionalNote() {
        let app = launchBlip(.seeded, ["-BlipUITestFree", "1"])
        XCTAssertTrue(app.el("overview.share.locked").waitForExistence(timeout: 10))
        XCTAssertFalse(app.el("overview.share").exists)
        tap(app.el("overview.settings"), expecting: app.navigationBars["Settings"])
        app.scrollTo(app.el("settings.pro"))
        app.el("settings.pro").tap()
        let note = wait(app.el("SuiteSupportNote"))
        XCTAssertTrue(note.label.contains("completely optional"), note.label)
    }

    func testFreeAppLocksTheCableSpeedTestAndSpeedResultShare() {
        let app = launchBlip(.seeded, ["-BlipUITestFree", "1", "-blip.route", "speed"])
        XCTAssertTrue(app.el("speed.lineQuality.locked").waitForExistence(timeout: 10))
        XCTAssertFalse(app.el("speed.lineQuality").exists)
        XCTAssertTrue(app.el("speed.result.share.locked").waitForExistence(timeout: 10))
        XCTAssertFalse(app.el("speed.result.share").exists)
    }

    func testFreeAppLocksTracerouteButKeepsPing() {
        let app = launchBlip(.seeded, ["-BlipUITestFree", "1", "-blip.route", "network"])
        XCTAssertTrue(app.el("net.ping.start").waitForExistence(timeout: 10))
        app.buttons["Traceroute"].tap()
        XCTAssertTrue(app.el("net.trace.locked").waitForExistence(timeout: 10))
        XCTAssertFalse(app.el("net.trace.start").exists)
        XCTAssertFalse(app.el("net.trace.map").exists)
    }

    func testFreeAppLocksGeoIPInSettings() {
        let app = launchBlip(.seeded, ["-BlipUITestFree", "1"])
        tap(app.el("overview.settings"), expecting: app.navigationBars["Settings"])
        app.scrollTo(app.el("settings.geoip.locked"))
        XCTAssertTrue(app.el("settings.geoip.locked").exists)
        XCTAssertFalse(app.el("settings.geoip.download").exists)
    }

    func testUnlockedAppKeepsSnapshotExport() {
        let app = launchBlip()
        XCTAssertTrue(app.el("overview.share").waitForExistence(timeout: 10))
        XCTAssertFalse(app.el("overview.share.locked").exists)
    }

    func testUnlockedAppShowsCableSpeedTestAndTraceroute() {
        let speed = launchBlip(.seeded, ["-blip.route", "speed"])
        XCTAssertTrue(speed.el("speed.lineQuality").waitForExistence(timeout: 10))
        XCTAssertFalse(speed.el("speed.lineQuality.locked").exists)
        XCTAssertTrue(speed.el("speed.result.share").waitForExistence(timeout: 10))
        speed.terminate()

        let net = launchBlip(.seeded, ["-blip.route", "network"])
        XCTAssertTrue(net.el("net.mode").waitForExistence(timeout: 10))
        net.buttons["Traceroute"].tap()
        XCTAssertTrue(net.el("net.trace.start").waitForExistence(timeout: 10))
        XCTAssertFalse(net.el("net.trace.locked").exists)
    }
}
