import Carbon
import CoreGraphics
import Foundation

struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32

    var displayString: String {
        var parts = ""
        if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        parts += KeyCodeMapper.name(for: keyCode)
        return parts
    }

    var keycapDisplayString: String {
        var parts: [String] = []
        if carbonModifiers & UInt32(controlKey) != 0 { parts.append("⌃") }
        if carbonModifiers & UInt32(optionKey) != 0 { parts.append("⌥") }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts.append("⇧") }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts.append("⌘") }
        parts.append(KeyCodeMapper.name(for: keyCode))
        return parts.joined(separator: " ")
    }

    var isValidGlobalShortcut: Bool {
        carbonModifiers != 0 || KeyCodeMapper.isFunctionKey(keyCode)
    }

    static func carbonModifiers(from cocoaFlagsRaw: UInt) -> UInt32 {
        let shiftMask: UInt = 1 << 17
        let controlMask: UInt = 1 << 18
        let optionMask: UInt = 1 << 19
        let commandMask: UInt = 1 << 20

        var mods: UInt32 = 0
        if cocoaFlagsRaw & commandMask != 0 { mods |= UInt32(cmdKey) }
        if cocoaFlagsRaw & optionMask != 0 { mods |= UInt32(optionKey) }
        if cocoaFlagsRaw & controlMask != 0 { mods |= UInt32(controlKey) }
        if cocoaFlagsRaw & shiftMask != 0 { mods |= UInt32(shiftKey) }
        return mods
    }
}

enum SwitcherModifier: String, CaseIterable, Codable, Identifiable, Sendable {
    case option
    case command
    case control

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .option: return "⌥"
        case .command: return "⌘"
        case .control: return "⌃"
        }
    }

    var displayName: String {
        switch self {
        case .option: return "Option (⌥)"
        case .command: return "Command (⌘)"
        case .control: return "Control (⌃)"
        }
    }

    var carbonModifier: UInt32 {
        switch self {
        case .option: return UInt32(optionKey)
        case .command: return UInt32(cmdKey)
        case .control: return UInt32(controlKey)
        }
    }

    var cgEventFlag: CGEventFlags {
        switch self {
        case .option: return .maskAlternate
        case .command: return .maskCommand
        case .control: return .maskControl
        }
    }
}

enum WindowAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case center
    case fullscreen
    case missionControl
    case halfLeft
    case halfRight
    case halfTop
    case halfBottom
    case nextThird
    case previousThird
    case firstTwoThirds
    case lastTwoThirds
    case upperLeft
    case upperRight
    case lowerLeft
    case lowerRight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .center: return "居中"
        case .fullscreen: return "最大化"
        case .missionControl: return "调度中心"
        case .halfLeft: return "左半屏"
        case .halfRight: return "右半屏"
        case .halfTop: return "上半屏"
        case .halfBottom: return "下半屏"
        case .nextThird: return "下一个三分屏"
        case .previousThird: return "上一个三分屏"
        case .firstTwoThirds: return "前三分之二"
        case .lastTwoThirds: return "后三分之二"
        case .upperLeft: return "左上四分屏"
        case .upperRight: return "右上四分屏"
        case .lowerLeft: return "左下四分屏"
        case .lowerRight: return "右下四分屏"
        }
    }

    var englishSubtitle: String {
        switch self {
        case .center: return "Center"
        case .fullscreen: return "Fullscreen"
        case .missionControl: return "Mission Control"
        case .halfLeft: return "Half Left"
        case .halfRight: return "Half Right"
        case .halfTop: return "Half Top"
        case .halfBottom: return "Half Bottom"
        case .nextThird: return "Next Third"
        case .previousThird: return "Previous Third"
        case .firstTwoThirds: return "First Two Thirds"
        case .lastTwoThirds: return "Last Two Thirds"
        case .upperLeft: return "Upper Left"
        case .upperRight: return "Upper Right"
        case .lowerLeft: return "Lower Left"
        case .lowerRight: return "Lower Right"
        }
    }

    var defaultKeyCombo: KeyCombo {
        let optCmd = UInt32(optionKey | cmdKey)
        let ctrlOpt = UInt32(controlKey | optionKey)
        let ctrlCmd = UInt32(controlKey | cmdKey)

        switch self {
        case .center:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: optCmd)
        case .fullscreen:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_F), carbonModifiers: optCmd)
        case .missionControl:
            return KeyCombo(keyCode: UInt32(kVK_UpArrow), carbonModifiers: UInt32(controlKey))
        case .halfLeft:
            return KeyCombo(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: optCmd)
        case .halfRight:
            return KeyCombo(keyCode: UInt32(kVK_RightArrow), carbonModifiers: optCmd)
        case .halfTop:
            return KeyCombo(keyCode: UInt32(kVK_UpArrow), carbonModifiers: optCmd)
        case .halfBottom:
            return KeyCombo(keyCode: UInt32(kVK_DownArrow), carbonModifiers: optCmd)
        case .nextThird:
            return KeyCombo(keyCode: UInt32(kVK_RightArrow), carbonModifiers: ctrlOpt)
        case .previousThird:
            return KeyCombo(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: ctrlOpt)
        case .firstTwoThirds:
            return KeyCombo(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: ctrlCmd)
        case .lastTwoThirds:
            return KeyCombo(keyCode: UInt32(kVK_RightArrow), carbonModifiers: ctrlCmd)
        case .upperLeft:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_U), carbonModifiers: optCmd)
        case .upperRight:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_I), carbonModifiers: optCmd)
        case .lowerLeft:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_J), carbonModifiers: optCmd)
        case .lowerRight:
            return KeyCombo(keyCode: UInt32(kVK_ANSI_K), carbonModifiers: optCmd)
        }
    }

    static var defaultShortcuts: [WindowAction: KeyCombo] {
        var dict: [WindowAction: KeyCombo] = [:]
        for action in allCases {
            dict[action] = action.defaultKeyCombo
        }
        return dict
    }

    static let leftColumnActions: [WindowAction] = [
        .center, .fullscreen, .missionControl,
        .halfLeft, .halfRight, .halfTop, .halfBottom,
        .nextThird, .previousThird, .firstTwoThirds, .lastTwoThirds,
    ]

    static let rightColumnActions: [WindowAction] = [
        .upperLeft, .upperRight, .lowerLeft, .lowerRight,
    ]
}

/// Pure geometry calculator in top-left-origin screen coordinates (matching AXUIElement).
enum WindowLayoutCalculator {
    static func targetFrame(
        for action: WindowAction,
        currentFrame: CGRect,
        visibleFrame: CGRect
    ) -> CGRect {
        let x = visibleFrame.origin.x
        let y = visibleFrame.origin.y
        let w = visibleFrame.width
        let h = visibleFrame.height

        let halfW = floor(w / 2.0)
        let rightW = w - halfW
        let halfH = floor(h / 2.0)
        let bottomH = h - halfH

        let thirdW = floor(w / 3.0)
        let twoThirdsW = floor(w * 2.0 / 3.0)

        switch action {
        case .center:
            let cw = min(currentFrame.width > 0 ? currentFrame.width : floor(w * 0.7), w)
            let ch = min(currentFrame.height > 0 ? currentFrame.height : floor(h * 0.75), h)
            return CGRect(
                x: x + floor((w - cw) / 2.0),
                y: y + floor((h - ch) / 2.0),
                width: cw,
                height: ch
            )

        case .fullscreen, .missionControl:
            return visibleFrame

        case .halfLeft:
            return CGRect(x: x, y: y, width: halfW, height: h)

        case .halfRight:
            return CGRect(x: x + halfW, y: y, width: rightW, height: h)

        case .halfTop:
            return CGRect(x: x, y: y, width: w, height: halfH)

        case .halfBottom:
            return CGRect(x: x, y: y + halfH, width: w, height: bottomH)

        case .nextThird:
            let idx = currentThirdIndex(currentFrame: currentFrame, visibleFrame: visibleFrame)
            let nextIdx = idx.map { ($0 + 1) % 3 } ?? 2
            return thirdFrame(index: nextIdx, visibleFrame: visibleFrame, thirdW: thirdW)

        case .previousThird:
            let idx = currentThirdIndex(currentFrame: currentFrame, visibleFrame: visibleFrame)
            let prevIdx = idx.map { ($0 + 2) % 3 } ?? 0
            return thirdFrame(index: prevIdx, visibleFrame: visibleFrame, thirdW: thirdW)

        case .firstTwoThirds:
            return CGRect(x: x, y: y, width: twoThirdsW, height: h)

        case .lastTwoThirds:
            let startX = x + (w - twoThirdsW)
            return CGRect(x: startX, y: y, width: twoThirdsW, height: h)

        case .upperLeft:
            return CGRect(x: x, y: y, width: halfW, height: halfH)

        case .upperRight:
            return CGRect(x: x + halfW, y: y, width: rightW, height: halfH)

        case .lowerLeft:
            return CGRect(x: x, y: y + halfH, width: halfW, height: bottomH)

        case .lowerRight:
            return CGRect(x: x + halfW, y: y + halfH, width: rightW, height: bottomH)
        }
    }

    private static func thirdFrame(index: Int, visibleFrame: CGRect, thirdW: CGFloat) -> CGRect {
        let x = visibleFrame.origin.x
        let y = visibleFrame.origin.y
        let w = visibleFrame.width
        let h = visibleFrame.height
        switch index {
        case 0:
            return CGRect(x: x, y: y, width: thirdW, height: h)
        case 1:
            return CGRect(x: x + thirdW, y: y, width: thirdW, height: h)
        default:
            let startX = x + thirdW * 2.0
            return CGRect(x: startX, y: y, width: w - thirdW * 2.0, height: h)
        }
    }

    /// Returns 0, 1, or 2 if `currentFrame` currently occupies one of the three vertical thirds.
    static func currentThirdIndex(currentFrame: CGRect, visibleFrame: CGRect) -> Int? {
        let thirdW = visibleFrame.width / 3.0
        let tolerance = min(28.0, thirdW * 0.12)
        guard abs(currentFrame.width - thirdW) <= tolerance,
              currentFrame.height >= visibleFrame.height * 0.6 else {
            return nil
        }

        let relX = currentFrame.origin.x - visibleFrame.origin.x
        for i in 0..<3 {
            let expectedX = CGFloat(i) * thirdW
            if abs(relX - expectedX) <= tolerance {
                return i
            }
        }
        return nil
    }

    /// Converts an AppKit (bottom-left origin) rect to Accessibility/Quartz (top-left origin of primary screen) rect.
    static func cocoaToAXRect(_ cocoaRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cocoaRect.origin.x,
            y: primaryScreenHeight - cocoaRect.origin.y - cocoaRect.height,
            width: cocoaRect.width,
            height: cocoaRect.height
        )
    }
}

/// Tracks per-window Most-Recently-Used (MRU) focus order independently of macOS app-grouped Z-order.
struct WindowMRUTracker: Sendable {
    private(set) var order: [CGWindowID] = []

    mutating func recordFocus(_ windowID: CGWindowID) {
        if let idx = order.firstIndex(of: windowID) {
            if idx == 0 { return }
            order.remove(at: idx)
        }
        order.insert(windowID, at: 0)
    }

    mutating func recordBehindFront(_ windowID: CGWindowID) {
        if order.contains(windowID) { return }
        let idx = min(1, order.count)
        order.insert(windowID, at: idx)
    }

    mutating func sort<T>(
        _ items: [T],
        id: (T) -> CGWindowID,
        focusedWindowID: CGWindowID? = nil,
        pruneMissing: Bool = false
    ) -> [T] {
        let presentIDs = Set(items.map(id))
        if let focused = focusedWindowID, presentIDs.contains(focused) {
            recordFocus(focused)
        }

        // Insert unseen windows relative to their nearest preceding known neighbor in CGWindowList order,
        // so newly launched apps (e.g. opened via QuickBar right before clicking another app) land near the front
        // instead of dropping to the very end.
        var lastKnownID: CGWindowID? = nil
        for item in items {
            let wid = id(item)
            if order.contains(wid) {
                lastKnownID = wid
            } else {
                if let anchor = lastKnownID, let anchorIdx = order.firstIndex(of: anchor) {
                    order.insert(wid, at: anchorIdx + 1)
                } else if order.isEmpty {
                    order.append(wid)
                } else {
                    order.insert(wid, at: 0)
                }
                lastKnownID = wid
            }
        }

        if pruneMissing || order.count > 128 {
            order.removeAll { !presentIDs.contains($0) }
        }
        var rank: [CGWindowID: Int] = Dictionary(minimumCapacity: order.count)
        for (i, wid) in order.enumerated() {
            rank[wid] = i
        }
        return items.sorted { (rank[id($0)] ?? Int.max) < (rank[id($1)] ?? Int.max) }
    }
}

enum KeyCodeMapper {
    private static let keyNames: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
        UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
        UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
        UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
        UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
        UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
        UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
        UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
        UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
        UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
        UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_ANSI_Minus): "-", UInt32(kVK_ANSI_Equal): "=",
        UInt32(kVK_ANSI_LeftBracket): "[", UInt32(kVK_ANSI_RightBracket): "]",
        UInt32(kVK_ANSI_Backslash): "\\", UInt32(kVK_ANSI_Semicolon): ";",
        UInt32(kVK_ANSI_Quote): "'", UInt32(kVK_ANSI_Comma): ",",
        UInt32(kVK_ANSI_Period): ".", UInt32(kVK_ANSI_Slash): "/",
        UInt32(kVK_ANSI_Grave): "`",
        UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥", UInt32(kVK_Space): "Space",
        UInt32(kVK_Delete): "⌫", UInt32(kVK_ForwardDelete): "⌦",
        UInt32(kVK_Escape): "⎋",
        UInt32(kVK_LeftArrow): "←", UInt32(kVK_RightArrow): "→",
        UInt32(kVK_UpArrow): "↑", UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_Home): "↖", UInt32(kVK_End): "↘",
        UInt32(kVK_PageUp): "⇞", UInt32(kVK_PageDown): "⇟",
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3",
        UInt32(kVK_F4): "F4", UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6",
        UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8", UInt32(kVK_F9): "F9",
        UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
        UInt32(kVK_F13): "F13", UInt32(kVK_F14): "F14", UInt32(kVK_F15): "F15",
        UInt32(kVK_F16): "F16", UInt32(kVK_F17): "F17", UInt32(kVK_F18): "F18",
        UInt32(kVK_F19): "F19", UInt32(kVK_F20): "F20",
    ]

    private static let functionKeyCodes: Set<UInt32> = [
        UInt32(kVK_F1), UInt32(kVK_F2), UInt32(kVK_F3), UInt32(kVK_F4),
        UInt32(kVK_F5), UInt32(kVK_F6), UInt32(kVK_F7), UInt32(kVK_F8),
        UInt32(kVK_F9), UInt32(kVK_F10), UInt32(kVK_F11), UInt32(kVK_F12),
        UInt32(kVK_F13), UInt32(kVK_F14), UInt32(kVK_F15), UInt32(kVK_F16),
        UInt32(kVK_F17), UInt32(kVK_F18), UInt32(kVK_F19), UInt32(kVK_F20),
    ]

    static func isFunctionKey(_ keyCode: UInt32) -> Bool {
        functionKeyCodes.contains(keyCode)
    }

    static func name(for keyCode: UInt32) -> String {
        keyNames[keyCode] ?? "Key(\(keyCode))"
    }
}
