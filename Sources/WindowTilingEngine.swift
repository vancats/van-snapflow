import AppKit
import ApplicationServices
import Foundation

enum PermissionHelper {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func promptAccessibilityIfNeeded() {
        let options: NSDictionary = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static var isScreenRecordingGranted: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingAccess() {
        _ = CGRequestScreenCaptureAccess()
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

final class WindowTilingEngine {
    func perform(_ action: WindowAction) {
        guard PermissionHelper.isAccessibilityTrusted else {
            PermissionHelper.promptAccessibilityIfNeeded()
            return
        }

        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }

        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        guard let window = focusedWindow(of: appElement) else { return }

        guard let currentFrame = axFrame(of: window),
              let screen = screenContaining(axRect: currentFrame),
              let primaryHeight = primaryScreenHeight() else {
            return
        }

        let visibleAX = WindowLayoutCalculator.cocoaToAXRect(
            screen.visibleFrame,
            primaryScreenHeight: primaryHeight
        )
        let target = WindowLayoutCalculator.targetFrame(
            for: action,
            currentFrame: currentFrame,
            visibleFrame: visibleAX
        )
        applyAXFrame(target, to: window)
    }

    private func focusedWindow(of appElement: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &value) == .success,
           let val = value,
           CFGetTypeID(val) == AXUIElementGetTypeID() {
            return (val as! AXUIElement)
        }
        value = nil
        if AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &value) == .success,
           let val = value,
           CFGetTypeID(val) == AXUIElementGetTypeID() {
            return (val as! AXUIElement)
        }
        return nil
    }

    private func axFrame(of window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &point)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    private func applyAXFrame(_ rect: CGRect, to window: AXUIElement) {
        var size = rect.size
        var origin = rect.origin
        // Set size -> position -> size to handle cross-display bounds & minimum window constraints reliably.
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
    }

    private func primaryScreenHeight() -> CGFloat? {
        NSScreen.screens.first?.frame.height
    }

    private func screenContaining(axRect: CGRect) -> NSScreen? {
        guard let primaryHeight = primaryScreenHeight() else { return NSScreen.main }
        var bestScreen: NSScreen?
        var bestArea: CGFloat = -1

        for screen in NSScreen.screens {
            let screenAX = WindowLayoutCalculator.cocoaToAXRect(
                screen.frame,
                primaryScreenHeight: primaryHeight
            )
            let inter = axRect.intersection(screenAX)
            let area = inter.isNull ? 0 : inter.width * inter.height
            if area > bestArea {
                bestArea = area
                bestScreen = screen
            }
        }
        return bestScreen ?? NSScreen.main
    }
}
