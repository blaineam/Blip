#if canImport(StoreKit) && (os(iOS) || os(macOS) || os(visionOS))
import Foundation
import StoreKit
#if canImport(UIKit)
import UIKit
#endif
#if canImport(AppKit)
import AppKit
#endif

/// Opens Apple's own "Redeem offer code" sheet, the way a gifted Ultimate Lifetime (or any offer code) is claimed.
/// The code is entered into Apple's sheet, never into our UI, and the resulting purchase arrives through
/// `Transaction.updates` like any other, so the app's normal refresh picks it up and shares it with the Suite.
@MainActor
public enum SuiteOfferCode {
    /// Whether this platform can show the sheet at all.
    public static var isSupported: Bool {
        #if os(macOS)
        if #available(macOS 15.0, *) { return true } else { return false }
        #else
        return true
        #endif
    }

    /// Shows the sheet in the frontmost window. Returns false when there is no window to attach to or the OS has no sheet.
    @discardableResult
    public static func present() async -> Bool {
        #if os(macOS)
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: \.isVisible) else { return false }
        // The window and view-controller forms arrived with the 27 SDKs (Xcode 27, Swift 6.4).
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            return (try? await AppStore.presentOfferCodeRedeemSheet(from: window)) != nil
        }
        #endif
        if #available(macOS 15.0, *) {
            guard let controller = window.contentViewController else { return false }
            do { try await AppStore.presentOfferCodeRedeemSheet(from: controller); return true } catch { return false }
        }
        return false
        #else
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return false }
        #if compiler(>=6.4)
        if #available(iOS 27.0, visionOS 27.0, *) {
            guard let controller = scene.keyWindow?.rootViewController else { return false }
            var top = controller
            while let next = top.presentedViewController { top = next }
            return (try? await AppStore.presentOfferCodeRedeemSheet(from: top)) != nil
        }
        #endif
        do { try await AppStore.presentOfferCodeRedeemSheet(in: scene); return true } catch { return false }
        #endif
    }
}
#endif
