import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import ScreenCaptureKit

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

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

    private let cacheLock = NSLock()
    private var iconCache: [pid_t: NSImage] = [:]
    private var thumbnailCache: [CGWindowID: NSImage] = [:]
    private var fallbackIcon: NSImage?
    private var mruTracker = WindowMRUTracker()
    private var lastSelfSwitchUptimeNs: UInt64 = 0
    private var workspaceObserver: NSObjectProtocol?

    func startTrackingFocus() {
        guard workspaceObserver == nil else { return }
        // Seed initial frontmost window
        if let wid = frontmostFocusedWindowID() {
            recordWindowFocus(wid)
        }
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                return
            }
            // Skip if SnapFlow itself just switched focus within the last 250ms to avoid race with AX raise.
            self.cacheLock.lock()
            let elapsedNs = DispatchTime.now().uptimeNanoseconds &- self.lastSelfSwitchUptimeNs
            self.cacheLock.unlock()
            if elapsedNs < 250_000_000 { return }

            let pid = app.processIdentifier
            DispatchQueue.global(qos: .userInteractive).async { [weak self] in
                guard let self else { return }
                // Newly launched apps may create their main window slightly after activation;
                // retry briefly so cold-launched apps still get recorded in MRU.
                for attempt in 0..<12 {
                    if let wid = self.focusedWindowID(for: pid) {
                        let stillFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
                        if stillFront {
                            self.recordWindowFocus(wid)
                        } else {
                            self.recordWindowBehindFront(wid)
                        }
                        return
                    }
                    if attempt < 11 {
                        Thread.sleep(forTimeInterval: 0.1)
                    }
                }
            }
        }
    }

    private func recordWindowFocus(_ windowID: CGWindowID, isSelfSwitch: Bool = false) {
        cacheLock.lock()
        mruTracker.recordFocus(windowID)
        if isSelfSwitch {
            lastSelfSwitchUptimeNs = DispatchTime.now().uptimeNanoseconds
        }
        cacheLock.unlock()
    }

    private func recordWindowBehindFront(_ windowID: CGWindowID) {
        cacheLock.lock()
        mruTracker.recordBehindFront(windowID)
        cacheLock.unlock()
    }

    private func frontmostFocusedWindowID() -> CGWindowID? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return nil
        }
        return focusedWindowID(for: frontApp.processIdentifier)
    }

    private func focusedWindowID(for pid: pid_t) -> CGWindowID? {
        guard PermissionHelper.isAccessibilityTrusted else { return nil }
        let appElement = AXUIElementCreateApplication(pid)
        var winRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &winRef) != .success {
            winRef = nil
            AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &winRef)
        }
        guard let val = winRef, CFGetTypeID(val) == AXUIElementGetTypeID() else {
            return nil
        }
        var wid: CGWindowID = 0
        guard _AXUIElementGetWindow(val as! AXUIElement, &wid) == .success, wid != 0 else {
            return nil
        }
        return wid
    }

    private func cachedIcon(for app: NSRunningApplication) -> NSImage {
        let pid = app.processIdentifier
        cacheLock.lock()
        if let cached = iconCache[pid] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let icon = app.icon ?? defaultFallbackIcon()
        cacheLock.lock()
        iconCache[pid] = icon
        cacheLock.unlock()
        return icon
    }

    private func defaultFallbackIcon() -> NSImage {
        cacheLock.lock()
        if let existing = fallbackIcon {
            cacheLock.unlock()
            return existing
        }
        cacheLock.unlock()

        let icon = NSWorkspace.shared.icon(forFile: "/Applications")
        cacheLock.lock()
        fallbackIcon = icon
        cacheLock.unlock()
        return icon
    }

    private func cachedThumbnail(for windowID: CGWindowID) -> NSImage? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return thumbnailCache[windowID]
    }

    private func storeThumbnail(_ image: NSImage, for windowID: CGWindowID) {
        cacheLock.lock()
        thumbnailCache[windowID] = image
        cacheLock.unlock()
    }

    private func pruneCaches(activePIDs: Set<pid_t>, activeWindowIDs: Set<CGWindowID>, pruneThumbnailsStrictly: Bool) {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if iconCache.count > activePIDs.count + 8 {
            iconCache = iconCache.filter { activePIDs.contains($0.key) }
        }
        if pruneThumbnailsStrictly {
            thumbnailCache = thumbnailCache.filter { activeWindowIDs.contains($0.key) }
        } else if thumbnailCache.count > 64 {
            thumbnailCache = thumbnailCache.filter { activeWindowIDs.contains($0.key) }
        }
    }

    func listWindows(includeHidden: Bool = false) -> [SwitchableWindow] {
        let options: CGWindowListOption = includeHidden
            ? [.excludeDesktopElements]
            : [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infoList = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let allRunningApps = NSWorkspace.shared.runningApplications
        var runningApps: [pid_t: NSRunningApplication] = Dictionary(minimumCapacity: allRunningApps.count)
        var activePIDs = Set<pid_t>(minimumCapacity: allRunningApps.count)
        for app in allRunningApps {
            let pid = app.processIdentifier
            runningApps[pid] = app
            activePIDs.insert(pid)
        }

        // When listing hidden/minimized windows, query real standard AX windows per regular app
        // so off-screen helper/popup/omnibox/500x500 ghost windows are filtered out accurately.
        var axStandardWindowIDsByPID: [pid_t: Set<CGWindowID>] = [:]
        var axTitleByWindowID: [CGWindowID: String] = [:]
        var axQueriedPIDs = Set<pid_t>()
        if includeHidden && PermissionHelper.isAccessibilityTrusted {
            for app in allRunningApps where app.activationPolicy == .regular && app.processIdentifier != selfPID {
                let pid = app.processIdentifier
                let snapshot = queryStandardAXWindows(for: pid)
                if snapshot.succeeded {
                    axQueriedPIDs.insert(pid)
                    axStandardWindowIDsByPID[pid] = snapshot.windowIDs
                    for (wid, title) in snapshot.titles {
                        axTitleByWindowID[wid] = title
                    }
                }
            }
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
            let cgTitle = (info[kCGWindowName as String] as? String) ?? ""
            let axTitle = axTitleByWindowID[winID] ?? ""
            let title = cgTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? axTitle : cgTitle

            if includeHidden && !isOnscreen {
                if axQueriedPIDs.contains(pid) {
                    // Authoritative filter: only keep off-screen windows that are real AX standard windows.
                    guard axStandardWindowIDsByPID[pid]?.contains(winID) == true else {
                        continue
                    }
                } else {
                    // Fallback when AX isn't available: drop small popups, untitled ghosts, and 500x500 placeholders.
                    let isPlaceholder500 = Int(bounds.width) == 500 && Int(bounds.height) == 500
                    if bounds.width < 200 || bounds.height < 160 || isPlaceholder500 {
                        continue
                    }
                    if !app.isHidden && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        continue
                    }
                }
            }

            let appName = app.localizedName ?? (ownerName.isEmpty ? "App" : ownerName)
            let icon = cachedIcon(for: app)
            let cachedThumb = isHiddenOrMin ? nil : cachedThumbnail(for: winID)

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
                thumbnail: cachedThumb
            ))
        }

        // Ensure every running regular app appears in "all windows" mode (e.g. Cmd+H hidden,
        // living on another Space where AXWindows is empty, or running with all windows closed).
        if includeHidden {
            for app in allRunningApps {
                let pid = app.processIdentifier
                guard pid != selfPID,
                      app.activationPolicy == .regular,
                      !app.isTerminated,
                      !seenPIDs.contains(pid) else {
                    continue
                }
                let syntheticID = CGWindowID(0x8000_0000 | UInt32(bitPattern: pid))
                let appName = app.localizedName ?? "App"
                let icon = cachedIcon(for: app)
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

        pruneCaches(
            activePIDs: activePIDs,
            activeWindowIDs: seenIDs,
            pruneThumbnailsStrictly: includeHidden
        )

        let currentFocusedID = frontmostFocusedWindowID()
        cacheLock.lock()
        let ordered = mruTracker.sort(
            results,
            id: \.id,
            focusedWindowID: currentFocusedID,
            pruneMissing: includeHidden
        )
        cacheLock.unlock()

        return ordered
    }

    func captureThumbnails(
        for windows: [SwitchableWindow],
        scale: CGFloat = 1.0,
        hasPermission: Bool = PermissionHelper.isScreenRecordingGranted,
        onBatchUpdate: @escaping @MainActor ([CGWindowID: NSImage]) -> Void
    ) -> Task<Void, Never>? {
        let onScreenWindows = windows.filter { !$0.isHiddenOrMinimized }
        guard hasPermission, !onScreenWindows.isEmpty else {
            return nil
        }

        var orderMap: [CGWindowID: Int] = Dictionary(minimumCapacity: onScreenWindows.count)
        for (idx, win) in onScreenWindows.enumerated() {
            orderMap[win.id] = idx
        }
        let targetW = min(520, max(320, Int(round(216.0 * scale * 2.0))))
        let maxConcurrency = 4

        return Task.detached(priority: .userInitiated) { [weak self] in
            guard #available(macOS 14.0, *) else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(
                    false,
                    onScreenWindowsOnly: true
                )
                if Task.isCancelled { return }

                let orderedSCWindows = content.windows
                    .filter { orderMap[$0.windowID] != nil }
                    .sorted { (orderMap[$0.windowID] ?? Int.max) < (orderMap[$1.windowID] ?? Int.max) }
                guard !orderedSCWindows.isEmpty else { return }

                await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                    var nextIndex = 0

                    func enqueueNext(into group: inout TaskGroup<(CGWindowID, NSImage?)>) {
                        guard nextIndex < orderedSCWindows.count, !Task.isCancelled else { return }
                        let scWin = orderedSCWindows[nextIndex]
                        nextIndex += 1
                        group.addTask {
                            if Task.isCancelled { return (scWin.windowID, nil) }
                            let filter = SCContentFilter(desktopIndependentWindow: scWin)
                            let cfg = SCStreamConfiguration()
                            let aspect = scWin.frame.height > 0 ? scWin.frame.width / scWin.frame.height : 1.6
                            let targetH = max(140, min(360, Int(round(Double(targetW) / max(0.5, aspect)))))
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

                    for _ in 0..<min(maxConcurrency, orderedSCWindows.count) {
                        enqueueNext(into: &group)
                    }

                    var pendingBatch: [CGWindowID: NSImage] = [:]
                    var lastFlushNs = DispatchTime.now().uptimeNanoseconds
                    let flushIntervalNs: UInt64 = 45_000_000 // 45ms

                    for await (wid, image) in group {
                        if Task.isCancelled { break }
                        enqueueNext(into: &group)

                        if let image {
                            self?.storeThumbnail(image, for: wid)
                            pendingBatch[wid] = image
                        }

                        let nowNs = DispatchTime.now().uptimeNanoseconds
                        if !pendingBatch.isEmpty && (pendingBatch.count >= maxConcurrency || nowNs &- lastFlushNs >= flushIntervalNs) {
                            let batchToSend = pendingBatch
                            pendingBatch.removeAll(keepingCapacity: true)
                            lastFlushNs = nowNs
                            await onBatchUpdate(batchToSend)
                        }
                    }

                    if !Task.isCancelled, !pendingBatch.isEmpty {
                        await onBatchUpdate(pendingBatch)
                    }
                }
            } catch {
                // Gracefully keep app icon or cached thumbnail fallback if ScreenCaptureKit fails.
            }
        }
    }

    func focusWindow(_ item: SwitchableWindow) {
        recordWindowFocus(item.id, isSelfSwitch: true)
        let app = NSRunningApplication(processIdentifier: item.pid)
        let appElement = AXUIElementCreateApplication(item.pid)
        let wasHidden = app?.isHidden == true || item.isHiddenOrMinimized

        if wasHidden {
            AXUIElementSetAttributeValue(appElement, kAXHiddenAttribute as CFString, kCFBooleanFalse)
            app?.unhide()
            if let bundleURL = app?.bundleURL {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                cfg.hides = false
                NSWorkspace.shared.openApplication(at: bundleURL, configuration: cfg) { _, _ in }
            }
        }

        guard PermissionHelper.isAccessibilityTrusted else {
            app?.activate()
            return
        }

        var axWindows = fetchAXWindows(of: appElement)
        if axWindows.isEmpty && wasHidden {
            Thread.sleep(forTimeInterval: 0.04)
            axWindows = fetchAXWindows(of: appElement)
        }

        if let targetWindow = findMatchingAXWindow(for: item, in: axWindows) ?? axWindows.first {
            var minimizedRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, &minimizedRef) == .success,
               let minimized = minimizedRef as? Bool, minimized {
                AXUIElementSetAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(targetWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString)
            app?.activate()
            AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(targetWindow, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString)
        } else {
            app?.activate()
            AXUIElementSetAttributeValue(appElement, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        }
    }

    private func fetchAXWindows(of appElement: AXUIElement) -> [AXUIElement] {
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return []
        }
        return axWindows
    }

    private func queryStandardAXWindows(for pid: pid_t) -> (succeeded: Bool, windowIDs: Set<CGWindowID>, titles: [CGWindowID: String]) {
        let appElement = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsRef) == .success,
              let axWindows = windowsRef as? [AXUIElement] else {
            return (false, [], [:])
        }

        var ids = Set<CGWindowID>()
        var titles: [CGWindowID: String] = [:]
        for win in axWindows {
            var subroleRef: CFTypeRef?
            let subrole: String
            if AXUIElementCopyAttributeValue(win, kAXSubroleAttribute as CFString, &subroleRef) == .success,
               let s = subroleRef as? String {
                subrole = s
            } else {
                subrole = ""
            }
            // Only keep real user windows (standard windows or dialogs); exclude tooltips, popups, helper layers.
            if !subrole.isEmpty && subrole != (kAXStandardWindowSubrole as String) && subrole != (kAXDialogSubrole as String) {
                continue
            }

            var wid: CGWindowID = 0
            guard _AXUIElementGetWindow(win, &wid) == .success, wid != 0 else { continue }
            ids.insert(wid)

            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef) == .success,
               let t = titleRef as? String, !t.isEmpty {
                titles[wid] = t
            }
        }
        return (true, ids, titles)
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
        // Primary: exact CGWindowID match via _AXUIElementGetWindow (100% accurate even for overlapping windows).
        for win in axWindows {
            var wid: CGWindowID = 0
            if _AXUIElementGetWindow(win, &wid) == .success, wid == item.id {
                return win
            }
        }

        // Fallback: score by title match + exact geometric distance.
        var bestWindow: AXUIElement?
        var bestScore = Int.min

        for win in axWindows {
            var score = 0
            var titleRef: CFTypeRef?
            if AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef) == .success,
               let title = titleRef as? String,
               !item.windowTitle.isEmpty {
                if title == item.windowTitle {
                    score += 1000
                } else if title.contains(item.windowTitle) || item.windowTitle.contains(title) {
                    score += 400
                }
            }

            if let frame = axFrame(of: win) {
                let delta = Int(
                    abs(frame.origin.x - item.bounds.origin.x)
                    + abs(frame.origin.y - item.bounds.origin.y)
                    + abs(frame.width - item.bounds.width)
                    + abs(frame.height - item.bounds.height)
                )
                if delta <= 32 {
                    score += max(1, 300 - delta * 8)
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
