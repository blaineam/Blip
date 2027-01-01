import Foundation
import XCTest

/// Each bundle that ships says in its privacy manifest which of the system APIs on Apple's list it uses, and why.
/// A change that starts to use another one adds it to the manifest and here.
final class PrivacyManifestTests: XCTestCase {
    private static let reasons: [String: [String: Set<String>]] = [
        "Blip.app": ["UserDefaults": ["CA92.1"], "DiskSpace": ["85F4.1"]],
        "BlipMobile.app": ["UserDefaults": ["CA92.1", "1C8F.1"], "DiskSpace": ["85F4.1"], "SystemBootTime": ["35F9.1"]],
        "BlipMobileWidgets.appex": ["UserDefaults": ["CA92.1", "1C8F.1"], "DiskSpace": ["85F4.1"], "SystemBootTime": ["35F9.1"]],
    ]
    /// What leaves the device and is kept by someone else.
    private static let collected: [String: [String]] = [:]

    /// The app and every extension or watch app inside it. A watch app's name starts with "Watch/", as it can share the phone app's.
    private static func bundles(in app: URL, name: String) -> [(name: String, url: URL)] {
        [(name, app)] + ["PlugIns", "Extensions", "Contents/PlugIns", "Contents/Extensions", "Watch"].flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(at: app.appendingPathComponent(folder), includingPropertiesForKeys: nil)) ?? [])
                .filter { ["app", "appex"].contains($0.pathExtension) }
                .flatMap { bundles(in: $0, name: (folder == "Watch" ? "Watch/" : "") + $0.lastPathComponent) }
        }
    }

    func testEveryBundleDeclaresTheAPIsItUses() throws {
        let app = Bundle.main.bundleURL
        for (name, url) in Self.bundles(in: app, name: app.lastPathComponent) {
            let file = try XCTUnwrap(Bundle(url: url)?.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"), "\(name) has no privacy manifest")
            let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: Any], name)
            let types = plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]] ?? []
            var declared: [String: Set<String>] = [:]
            for type in types {
                let name = (type["NSPrivacyAccessedAPIType"] as? String ?? "").replacingOccurrences(of: "NSPrivacyAccessedAPICategory", with: "")
                declared[name] = Set(type["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
            }
            let collected = (plist["NSPrivacyCollectedDataTypes"] as? [[String: Any]])?.map {
                ($0["NSPrivacyCollectedDataType"] as? String ?? "").replacingOccurrences(of: "NSPrivacyCollectedDataType", with: "")
            }
            XCTAssertEqual(declared, Self.reasons[name], name)
            XCTAssertEqual(collected, Self.collected[name] ?? [], name)
            XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false, name)
        }
    }
}
