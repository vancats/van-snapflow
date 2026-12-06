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
        if action == .missionControl {
            let url = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
            NSWorkspace.shared.open(url)
            return
        }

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
        applyAXFrame(target, currentFrame: currentFrame, to: window, appElement: appElement)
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

    private func applyAXFrame(
        _ rect: CGRect,
        currentFrame: CGRect,
        to window: AXUIElement,
        appElement: AXUIElement
    ) {
        // Temporarily disable AXEnhancedUserInterface (e.g. Chrome/Electron/VS Code) to avoid animated drift.
        let enhancedAttr = "AXEnhancedUserInterface" as CFString
        var wasEnhanced = false
        var enhancedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, enhancedAttr, &enhancedRef) == .success,
           let flag = enhancedRef as? Bool, flag {
            wasEnhanced = true
            AXUIElementSetAttributeValue(appElement, enhancedAttr, kCFBooleanFalse)
        }
        defer {
            if wasEnhanced {
                AXUIElementSetAttributeValue(appElement, enhancedAttr, kCFBooleanTrue)
            }
        }

        let isGrowing = rect.width > currentFrame.width + 1 || rect.height > currentFrame.height + 1
        if isGrowing {
            // Growing (e.g. 1/2 -> 2/3): move to target origin first so expansion won't hit screen edge.
            setPosition(rect.origin, on: window)
            setSize(rect.size, on: window)
            if let actual = axFrame(of: window), !framesClose(actual, rect) {
                setPosition(rect.origin, on: window)
                setSize(rect.size, on: window)
            }
        } else {
            // Shrinking (e.g. fullscreen -> 1/2 or 2/3 -> 1/3): shrink first so move won't clip against edge.
            setSize(rect.size, on: window)
            setPosition(rect.origin, on: window)
            if let actual = axFrame(of: window), !framesClose(actual, rect) {
                setSize(rect.size, on: window)
                setPosition(rect.origin, on: window)
            }
        }
    }

    private func setPosition(_ origin: CGPoint, on window: AXUIElement) {
        var pt = origin
        if let val = AXValueCreate(.cgPoint, &pt) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, val)
        }
    }

    private func setSize(_ size: CGSize, on window: AXUIElement) {
        var sz = size
        if let val = AXValueCreate(.cgSize, &sz) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, val)
        }
    }

    private func framesClose(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 2.0) -> Bool {
        abs(a.origin.x - b.origin.x) <= tolerance
            && abs(a.origin.y - b.origin.y) <= tolerance
            && abs(a.width - b.width) <= tolerance
            && abs(a.height - b.height) <= tolerance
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
