import SwiftUI
import AppKit
import XCTest
@testable import Blip

/// Lets the main actor turn over so AppKit can draw, fire `onAppear` and run queued work.
@MainActor
func settle(_ milliseconds: Int = 250) async {
    try? await Task.sleep(for: .milliseconds(milliseconds))
}

/// Polls until `condition` holds, failing the test if it never does.
@MainActor
func waitUntil(_ what: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line,
               _ condition: () -> Bool) async {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition(), Date() < deadline { await settle(50) }
    XCTAssertTrue(condition(), "timed out waiting for \(what)", file: file, line: line)
}

/// The shared Pro store in a chosen state, restored afterwards.
@MainActor
struct ProState {
    private let saved = ProStore.shared.source
    func set(_ source: ProSource?) { ProStore.shared.setSourceForTesting(source) }
    func restore() { ProStore.shared.setSourceForTesting(saved) }
}

/// The test host's preferences (inside the QA guest), put back exactly as they were.
struct DefaultsSnapshot {
    private let id = Bundle.main.bundleIdentifier ?? "com.blainemiller.Blip"
    private let saved: [String: Any]?
    init() { saved = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "com.blainemiller.Blip") }
    func restore() {
        if let saved { UserDefaults.standard.setPersistentDomain(saved, forName: id) }
        else { UserDefaults.standard.removePersistentDomain(forName: id) }
    }
}

/// Walks a hosted view's accessibility tree, so a test can find a control by its identifier and
/// press it the way assistive technology would.
@MainActor
enum AX {
    /// SwiftUI only builds its accessibility tree once an assistive client announces itself. This is
    /// the announcement VoiceOver makes, sent to this test host alone (the old setter is called by
    /// name because it is deprecated and warnings are errors).
    static func enable(_ on: Bool = true) {
        let selector = NSSelectorFromString("accessibilitySetValue:forAttribute:")
        guard NSApp.responds(to: selector) else { return XCTFail("cannot enable accessibility") }
        _ = NSApp.perform(selector, with: NSNumber(value: on), with: "AXEnhancedUserInterface" as NSString)
    }

    private static func value(_ object: NSObject, _ name: String) -> Any? {
        let selector = NSSelectorFromString(name)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue()
    }

    static func all(_ root: NSObject, depth: Int = 0) -> [NSObject] {
        guard depth < 60 else { return [] }
        let children = (value(root, "accessibilityChildren") as? [Any])?.compactMap { $0 as? NSObject } ?? []
        return [root] + children.flatMap { all($0, depth: depth + 1) }
    }

    static func identifiers(_ root: NSObject) -> Set<String> {
        Set(all(root).compactMap { value($0, "accessibilityIdentifier") as? String }.filter { !$0.isEmpty })
    }

    /// The words VoiceOver would read: every element's label, title and string value.
    static func texts(_ root: NSObject) -> Set<String> {
        Set(all(root).flatMap { element in
            ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { value(element, $0) as? String }
        }.filter { !$0.isEmpty })
    }

    static func element(_ id: String, in root: NSObject) -> NSObject? {
        all(root).first { value($0, "accessibilityIdentifier") as? String == id }
    }

    @discardableResult
    static func press(_ id: String, in root: NSObject, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        guard let target = element(id, in: root) else {
            XCTFail("no element '\(id)' among \(identifiers(root).sorted())", file: file, line: line)
            return false
        }
        let selector = NSSelectorFromString("accessibilityPerformPress")
        guard target.responds(to: selector) else {
            XCTFail("'\(id)' cannot be pressed", file: file, line: line)
            return false
        }
        _ = target.perform(selector)
        return true
    }
}

extension ViewHost {
    /// Hosts a view in a window that is really ordered front, so `onAppear` and timers run.
    /// Only for views whose appearance work stays on this machine (in the QA guest).
    static func live<V: View>(_ view: V, width: CGFloat = 340, height: CGFloat = 900,
                              prefs: [String: Any] = [:]) async -> Rendered {
        let rendered = render(view, width: width, height: height, prefs: prefs)
        rendered.window.setFrameOrigin(NSPoint(x: 40, y: 40))
        rendered.window.orderFrontRegardless()
        await settle()
        rendered.host.layoutSubtreeIfNeeded()
        return rendered
    }
}
