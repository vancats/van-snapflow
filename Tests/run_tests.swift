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
        expect(WindowAction.allCases.count == 14, "Must have exactly 14 window actions from screenshot")
        let expectedDisplays: [WindowAction: String] = [
            .center: "⌥⌘C",
            .fullscreen: "⌥⌘F",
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
        let arbitrary = CGRect(x: 100, y: 100, width: 800, height: 600)

        let t0 = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: arbitrary, visibleFrame: visible)
        expect(t0 == CGRect(x: 0, y: 25, width: 500, height: 900), "First nextThird starts at index 0")

        let t1 = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: t0, visibleFrame: visible)
        expect(t1 == CGRect(x: 500, y: 25, width: 500, height: 900), "Second nextThird moves to index 1")

        let t2 = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: t1, visibleFrame: visible)
        expect(t2 == CGRect(x: 1000, y: 25, width: 500, height: 900), "Third nextThird moves to index 2")

        let tWrap = WindowLayoutCalculator.targetFrame(for: .nextThird, currentFrame: t2, visibleFrame: visible)
        expect(tWrap == t0, "nextThird wraps back to index 0")

        let prevFrom0 = WindowLayoutCalculator.targetFrame(for: .previousThird, currentFrame: t0, visibleFrame: visible)
        expect(prevFrom0 == t2, "previousThird wraps from 0 to 2")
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
        expect(decoded.switcherModifier == .option, "Default switcherModifier should be option")
        expect(decoded.switcherScale == 1.0, "Default switcherScale should be 1.0")
        let clamped = AppSettings(switcherScale: 3.0)
        expect(clamped.switcherScale == 1.5, "switcherScale should clamp upper bound to 1.5")

        let conflict = def.conflictingAction(for: WindowAction.halfLeft.defaultKeyCombo, excluding: .center)
        expect(conflict == .halfLeft, "Conflict detection should identify halfLeft")
        let noConflict = def.conflictingAction(for: WindowAction.halfLeft.defaultKeyCombo, excluding: .halfLeft)
        expect(noConflict == nil, "Conflict detection should ignore self")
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
