import Carbon
import CoreGraphics
import Foundation

@main
enum SnapFlowTests {
    static func main() {
        testAll14DefaultHotkeys()
        testWindowLayoutGeometry()
        testThirdsCycling()
        testCocoaToAXConversion()
        testSettingsSerializationAndConflict()
        testWindowMRUOrdering()
        testUpdateManagerParsingAndVersionCompare()
        print("All SnapFlow self-tests passed!")
    }

    static func expect(_ cond: Bool, _ msg: String) {
        if !cond {
            fputs("FAIL: \(msg)\n", stderr)
            exit(1)
        }
    }

    static func testAll14DefaultHotkeys() {
        expect(WindowAction.allCases.count == 15, "Must have 15 window actions including missionControl")
        let expectedDisplays: [WindowAction: String] = [
            .center: "⌥⌘C",
            .fullscreen: "⌥⌘F",
            .missionControl: "⌃↑",
            .halfLeft: "⌥⌘←",
            .halfRight: "⌥⌘→",
            .halfTop: "⌥⌘↑",
            .halfBottom: "⌥⌘↓",
            .nextThird: "⌃⌥→",
            .previousThird: "⌃⌥←",
            .firstTwoThirds: "⌃⌘←",
            .lastTwoThirds: "⌃⌘→",
            .upperLeft: "⌥⌘U",
            .upperRight: "⌥⌘I",
            .lowerLeft: "⌥⌘J",
            .lowerRight: "⌥⌘K",
        ]
        for (action, disp) in expectedDisplays {
            let actual = action.defaultKeyCombo.displayString
            expect(actual == disp, "Default combo for \(action.rawValue) expected \(disp), got \(actual)")
        }
    }

    static func testWindowLayoutGeometry() {
        let visible = CGRect(x: 0, y: 25, width: 1500, height: 900)
        let current = CGRect(x: 100, y: 100, width: 800, height: 600)

        expect(
            WindowLayoutCalculator.targetFrame(for: .center, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 350, y: 175, width: 800, height: 600),
            "Center should keep size and center within visible frame"
        )
        let oversized = CGRect(x: 0, y: 0, width: 2000, height: 1200)
        expect(
            WindowLayoutCalculator.targetFrame(for: .center, currentFrame: oversized, visibleFrame: visible)
                == visible,
            "Center should clamp oversized window to visible frame"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .fullscreen, currentFrame: current, visibleFrame: visible)
                == visible,
            "Fullscreen should fill visible frame"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .halfLeft, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 0, y: 25, width: 750, height: 900),
            "Half Left"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .halfRight, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 750, y: 25, width: 750, height: 900),
            "Half Right"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .halfTop, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 0, y: 25, width: 1500, height: 450),
            "Half Top"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .halfBottom, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 0, y: 475, width: 1500, height: 450),
            "Half Bottom"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .firstTwoThirds, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 0, y: 25, width: 1000, height: 900),
            "First Two Thirds"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .lastTwoThirds, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 500, y: 25, width: 1000, height: 900),
            "Last Two Thirds"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .upperLeft, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 0, y: 25, width: 750, height: 450),
            "Upper Left"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .upperRight, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 750, y: 25, width: 750, height: 450),
            "Upper Right"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .lowerLeft, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 0, y: 475, width: 750, height: 450),
            "Lower Left"
        )
        expect(
            WindowLayoutCalculator.targetFrame(for: .lowerRight, currentFrame: current, visibleFrame: visible)
                == CGRect(x: 750, y: 475, width: 750, height: 450),
            "Lower Right"
        )
    }

    static func testThirdsCycling() {
        let visible = CGRect(x: 0, y: 25, width: 1500, height: 900)
        let halfLeft = CGRect(x: 0, y: 25, width: 750, height: 900)
        let halfRight = CGRect(x: 750, y: 25, width: 750, height: 900)

        // From non-third (e.g. 1/2), left arrow (previousThird) MUST land on left third (index 0).
        let left0 = WindowLayoutCalculator.targetFrame(for: .previousThird, currentFrame: halfRight, visibleFrame: visible)
        expect(left0 == CGRect(x: 0, y: 25, width: 500, height: 900), "First previousThird (left arrow) lands on left third")

        // From non-third (e.g. 1/2), right arrow (nextThird) MUST land on right third (index 2).
        let right2 = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: halfLeft, visibleFrame: visible)
        expect(right2 == CGRect(x: 1000, y: 25, width: 500, height: 900), "First nextThird (right arrow) lands on right third")

        // Once in thirds, nextThird cycles 0 -> 1 -> 2 -> 0
        let t1 = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: left0, visibleFrame: visible)
        expect(t1 == CGRect(x: 500, y: 25, width: 500, height: 900), "nextThird moves 0 -> 1")

        let t2 = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: t1, visibleFrame: visible)
        expect(t2 == CGRect(x: 1000, y: 25, width: 500, height: 900), "nextThird moves 1 -> 2")

        let tWrap = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: t2, visibleFrame: visible)
        expect(tWrap == left0, "nextThird wraps 2 -> 0")

        // Once in thirds, previousThird cycles 0 -> 2 -> 1 -> 0
        let prevFrom0 = WindowLayoutCalculator.targetFrame(for: .previousThird, currentFrame: left0, visibleFrame: visible)
        expect(prevFrom0 == t2, "previousThird wraps 0 -> 2")

        let prevFrom2 = WindowLayoutCalculator.targetFrame(for: .previousThird, currentFrame: t2, visibleFrame: visible)
        expect(prevFrom2 == t1, "previousThird moves 2 -> 1")

        // Two-thirds from right half MUST always land on left/right respectively
        let first23 = WindowLayoutCalculator.targetFrame(for: .firstTwoThirds, currentFrame: halfRight, visibleFrame: visible)
        expect(first23 == CGRect(x: 0, y: 25, width: 1000, height: 900), "firstTwoThirds always starts at left")
        let last23 = WindowLayoutCalculator.targetFrame(for: .lastTwoThirds, currentFrame: halfLeft, visibleFrame: visible)
        expect(last23 == CGRect(x: 500, y: 25, width: 1000, height: 900), "lastTwoThirds always ends at right")
    }

    static func testCocoaToAXConversion() {
        // Primary screen 1440x900, visibleFrame in Cocoa has menu bar 25pt at top & dock 60pt at bottom -> y=60, h=815
        let cocoaVisible = CGRect(x: 0, y: 60, width: 1440, height: 815)
        let axVisible = WindowLayoutCalculator.cocoaToAXRect(cocoaVisible, primaryScreenHeight: 900)
        expect(axVisible == CGRect(x: 0, y: 25, width: 1440, height: 815), "AX rect conversion")
    }

    static func testSettingsSerializationAndConflict() {
        let def = AppSettings.defaultSettings
        let data = try! JSONEncoder().encode(def)
        let decoded = try! JSONDecoder().decode(AppSettings.self, from: data)
        expect(decoded == def, "Settings round-trip codable")
        expect(decoded.switcherModifier == .command, "Default switcherModifier should be command")
        expect(decoded.allWindowsModifier == .option, "Default allWindowsModifier should be option")
        expect(decoded.switcherScale == 1.0, "Default switcherScale should be 1.0")
        let clamped = AppSettings(switcherScale: 3.0)
        expect(clamped.switcherScale == 2.0, "switcherScale should clamp upper bound to 2.0")

        // Legacy config without allWindowsModifier migrates to Cmd (visible) + Opt (all incl. hidden)
        let legacyJSON = #"{"switcherModifier":"option","switcherScale":1.2}"#.data(using: .utf8)!
        let migrated = try! JSONDecoder().decode(AppSettings.self, from: legacyJSON)
        expect(migrated.switcherModifier == .command && migrated.allWindowsModifier == .option, "Legacy config migration")

        let conflict = def.conflictingAction(for: WindowAction.halfLeft.defaultKeyCombo, excluding: .center)
        expect(conflict == .halfLeft, "Conflict detection should identify halfLeft")
        let noConflict = def.conflictingAction(for: WindowAction.halfLeft.defaultKeyCombo, excluding: .halfLeft)
        expect(noConflict == nil, "Conflict detection should ignore self")
    }

    static func testWindowMRUOrdering() {
        var tracker = WindowMRUTracker()
        let z: CGWindowID = 10
        let a: CGWindowID = 20
        let b: CGWindowID = 30

        // Initial order from CGWindowList: [Z, A, B] with Z focused
        let s1 = tracker.sort([z, a, b], id: { $0 }, focusedWindowID: z)
        expect(s1 == [z, a, b], "Initial MRU order should be [Z, A, B]")

        // User switches from Z -> Chrome A. macOS Z-order pulls both Chrome windows to front: [A, B, Z].
        tracker.recordFocus(a)
        let s2 = tracker.sort([a, b, z], id: { $0 }, focusedWindowID: a)
        expect(s2 == [a, z, b], "After Z -> A, MRU must stay [A, Z, B] despite CGWindowList [A, B, Z]")

        // User switches back to Z
        tracker.recordFocus(z)
        let s3 = tracker.sort([z, a, b], id: { $0 }, focusedWindowID: z)
        expect(s3 == [z, a, b], "After A -> Z, MRU should be [Z, A, B]")

        // User clicks Chrome B directly with mouse -> B becomes focused
        let s4 = tracker.sort([b, a, z], id: { $0 }, focusedWindowID: b)
        expect(s4 == [b, z, a], "Direct mouse focus on B should produce [B, Z, A]")

        // Newly launched app (Calendar = 40) opened via QuickBar, then user clicks Z before MRU saw Calendar.
        // CGWindowList has [Z, Calendar, B, A]. Calendar should land at index 1 (second), not at the very end.
        let cal: CGWindowID = 40
        let s5 = tracker.sort([z, cal, b, a], id: { $0 }, focusedWindowID: z)
        expect(s5 == [z, cal, b, a], "Newly opened Calendar should be second behind Z, got \(s5)")
    }

    static func testUpdateManagerParsingAndVersionCompare() {
        expect(UpdateManager.compareVersions("0.1.0", "0.2.0") == .orderedAscending, "0.1.0 < 0.2.0")
        expect(UpdateManager.compareVersions("1.0.0", "1.0.0") == .orderedSame, "1.0.0 == 1.0.0")
        expect(UpdateManager.compareVersions("1.2.0", "1.1.9") == .orderedDescending, "1.2.0 > 1.1.9")

        let json = """
        {"version":"v0.2.0","tag":"v0.2.0","notes":"更新说明","zipUrl":"https://example.com/SnapFlow.zip","sha256":"abc123"}
        """.data(using: .utf8)!
        let info = UpdateManager.parseManifest(data: json)
        expect(info?.version == "0.2.0", "Strip v prefix in manifest")
        expect(info?.sha256 == "abc123", "Parse sha256")
    }
}
