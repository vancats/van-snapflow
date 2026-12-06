import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import ScreenCaptureKit

struct SwitchableWindow: Identifiable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let windowTitle: String
    let bounds: CGRect
    let appIcon: NSImage
    let isHiddenOrMinimized: Bool
    var thumbnail: NSImage?

    var displayTitle: String {
        let trimmed = windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : trimmed
    }
}

final class WindowSwitcherEngine: @unchecked Sendable {
    private static let excludedOwners: Set<String> = [
        "Window Server", "Dock", "Control Center", "Notification Center",
        "Spotlight", "SystemUIServer", "loginwindow",
    ]

    func listWindows(includeHidden: Bool = false) -> [SwitchableWindow] {
        let options: CGWindowListOption = includeHidden
            ? [.excludeDesktopElements]
            : [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        var runningApps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            runningApps[app.processIdentifier] = app
        }

        var results: [SwitchableWindow] = []
        var seenIDs = Set<CGWindowID>()
        var seenPIDs = Set<pid_t>()

        for info in infoList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else { continue }
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != selfPID else { continue }
            guard let windowNumber = info[kCGWindowNumber as String] as? UInt32 else { continue }
            let winID = CGWindowID(windowNumber)
            guard !seenIDs.contains(winID) else { continue }

            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 100, bounds.height >= 60 else {
                continue
            }

            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? ""
            if Self.excludedOwners.contains(ownerName) { continue }

            guard let app = runningApps[pid], app.activationPolicy == .regular else { continue }

            let isOnscreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
            let isHiddenOrMin = app.isHidden || !isOnscreen
            let title = (info[kCGWindowName as String] as? String) ?? ""

            // Off-screen helper/ghost windows without a title from non-hidden apps are usually invisible placeholders.
            if includeHidden && !isOnscreen && !app.isHidden && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }

            let appName = app.localizedName ?? (ownerName.isEmpty ? "App" : ownerName)
            let icon = app.icon ?? NSWorkspace.shared.icon(forFile: "/Applications")

            seenIDs.insert(winID)
            seenPIDs.insert(pid)
            results.append(SwitchableWindow(
                id: winID,
                pid: pid,
                appName: appName,
                windowTitle: title,
                bounds: bounds,
                appIcon: icon,
                isHiddenOrMinimized: isHiddenOrMin,
                thumbnail: nil
            ))
        }

        // Ensure every Cmd+H hidden regular app appears even if CGWindowList omitted its windows.
        if includeHidden {
            for app in NSWorkspace.shared.runningApplications {
                let pid = app.processIdentifier
                guard pid != selfPID,
                      app.activationPolicy == .regular,
                      app.isHidden,
                      !seenPIDs.contains(pid) else {
                    continue
                }
                let syntheticID = CGWindowID(0x8000_0000 | UInt32(bitPattern: pid))
                let appName = app.localizedName ?? "App"
                let icon = app.icon ?? NSWorkspace.shared.icon(forFile: "/Applications")
                seenPIDs.insert(pid)
                results.append(SwitchableWindow(
                    id: syntheticID,
                    pid: pid,
                    appName: appName,
                    windowTitle: "",
                    bounds: .zero,
                    appIcon: icon,
                    isHiddenOrMinimized: true,
                    thumbnail: nil
                ))
            }
        }

        return results
    }

    func captureThumbnails(
        for windows: [SwitchableWindow],
        onUpdate: @escaping @MainActor (CGWindowID, NSImage) -> Void
    ) -> Task<Void, Never>? {
        let onScreenWindows = windows.filter { !$0.isHiddenOrMinimized }
        guard PermissionHelper.isScreenRecordingGranted, !onScreenWindows.isEmpty else {
            return nil
        }

        let targetIDs = Set(onScreenWindows.map(\.id))

        return Task.detached(priority: .userInitiated) {
            guard #available(macOS 14.0, *) else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                let scWindows = content.windows.filter { targetIDs.contains($0.windowID) }

                await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                    for scWin in scWindows {
                        group.addTask {
                            if Task.isCancelled { return (scWin.windowID, nil) }
                            let filter = SCContentFilter(desktopIndependentWindow: scWin)
                            let cfg = SCStreamConfiguration()
                            let aspect = scWin.frame.height > 0 ? scWin.frame.width / scWin.frame.height : 1.6
                            let targetW = 640
                            let targetH = max(200, min(480, Int(Double(targetW) / max(0.5, aspect))))
                            cfg.width = targetW
                            cfg.height = targetH
                            cfg.scalesToFit = true
                            cfg.showsCursor = false

                            guard let cgImg = try? await SCScreenshotManager.captureImage(
                                contentFilter: filter,
                                configuration: cfg
                            ) else {
                                return (scWin.windowID, nil)
                            }
                            let nsImg = NSImage(
                                cgImage: cgImg,
                                size: NSSize(width: cgImg.width, height: cgImg.height)
                            )
                            return (scWin.windowID, nsImg)
                        }
                    }

                    for await (wid, image) in group {
                        if Task.isCancelled { break }
                        if let image {
                            await onUpdate(wid, image)
                        }
                    }
                }
            } catch {
                // Gracefully keep app icon fallback if ScreenCaptureKit fails.
            }
        }
    }

    func focusWindow(_ item: SwitchableWindow) {
        let app = NSRunningApplication(processIdentifier: item.pid)
        let appElement = AXUIElementCreateApplication(item.pid)
        let wasHidden = app?.isHidden == true || item.isHiddenOrMinimized

        if wasHidden {
            AXUIElementSetAttributeValue(appElement, kAXHiddenAttribute as CFString, kCFBooleanFalse)
            app?.unhide()
        }

        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        app?.activate(options: [.activateAllWindows])

        if wasHidden, let bundleURL = app?.bundleURL {
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = true
            cfg.hides = false
            NSWorkspace.shared.openApplication(at: bundleURL, configuration: cfg) { _, _ in }
        }

        guard PermissionHelper.isAccessibilityTrusted else { return }

        var axWindows = fetchAXWindows(of: appElement)
        if axWindows.isEmpty && wasHidden {
            Thread.sleep(forTimeInterval: 0.04)
            axWindows = fetchAXWindows(of: appElement)
        }
        guard !axWindows.isEmpty else { return }

        let targetWindow = findMatchingAXWindow(for: item, in: axWindows) ?? axWindows.first
        guard let targetWindow else { return }

        var minimizedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
           let minimized = minimizedRef as? Bool, minimized {
            AXUIElementSetAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(targetWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private func fetchAXWindows(of appElement: AXUIElement) -> [AXUIElement] {
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return []
        }
        return axWindows
    }

    @discardableResult
    func closeWindow(_ item: SwitchableWindow) -> Bool {
        guard PermissionHelper.isAccessibilityTrusted else {
            PermissionHelper.promptAccessibilityIfNeeded()
            return false
        }

        let appElement = AXUIElementCreateApplication(item.pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement],
              !axWindows.isEmpty,
              let targetWindow = findMatchingAXWindow(for: item, in: axWindows) ?? axWindows.first else {
            return false
        }

        var closeBtnRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(targetWindow, kAXCloseButtonAttribute as CFString, &closeBtnRef) == .success,
              let closeBtn = closeBtnRef,
              CFGetTypeID(closeBtn) == AXUIElementGetTypeID() else {
            return false
        }

        return AXUIElementPerformAction(closeBtn as! AXUIElement, kAXPressAction as CFString) == .success
    }

    private func findMatchingAXWindow(
        for item: SwitchableWindow,
        in axWindows: [AXUIElement]
    ) -> AXUIElement? {
        var bestWindow: AXUIElement?
        var bestScore = Int.min

        for win in axWindows {
            var score = 0
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef) == .success,
               let title = titleRef as? String,
               !item.windowTitle.isEmpty,
               title == item.windowTitle {
                score += 100
            }

            if let frame = axFrame(of: win) {
                let dx = abs(frame.origin.x - item.bounds.origin.x)
                let dy = abs(frame.origin.y - item.bounds.origin.y)
                let dw = abs(frame.width - item.bounds.width)
                let dh = abs(frame.height - item.bounds.height)
                if dx <= 8 && dy <= 8 && dw <= 8 && dh <= 8 {
                    score += 80
                } else if dx <= 30 && dy <= 30 {
                    score += 30
                }
            }

            if score > bestScore {
                bestScore = score
                bestWindow = win
            }
        }

        return bestScore > 0 ? bestWindow : nil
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
}
