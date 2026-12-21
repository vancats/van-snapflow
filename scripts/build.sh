#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="SnapFlow"
BUNDLE_ID="me.vancats.snapflow"
VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
BUILD_DIR="$ROOT_DIR/build"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

MAKE_ZIP=0
RUN_TESTS=0
for arg in "$@"; do
  case "$arg" in
    --zip) MAKE_ZIP=1 ;;
    --self-test) RUN_TESTS=1 ;;
  esac
done

rm -rf "$BUILD_DIR" "$APP_BUNDLE"
mkdir -p "$BUILD_DIR" "$MACOS_DIR" "$RESOURCES_DIR"

if [[ "$RUN_TESTS" == "1" ]]; then
  echo "[0/5] Running unit tests..."
  swiftc \
    -target arm64-apple-macosx14.0 \
    -parse-as-library \
    -framework AppKit \
    -framework Carbon \
    "$ROOT_DIR/Sources/Models.swift" \
    "$ROOT_DIR/Sources/AppSettings.swift" \
    "$ROOT_DIR/Sources/UpdateManager.swift" \
    "$ROOT_DIR/Tests/run_tests.swift" \
    -o "$BUILD_DIR/run_tests"
  "$BUILD_DIR/run_tests"
fi

echo "[1/5] Compiling Swift sources (v${VERSION})..."
swiftc \
  -O \
  -target arm64-apple-macosx14.0 \
  -parse-as-library \
  -framework AppKit \
  -framework Carbon \
  -framework SwiftUI \
  -framework ScreenCaptureKit \
  "$ROOT_DIR/Sources/Models.swift" \
  "$ROOT_DIR/Sources/AppSettings.swift" \
  "$ROOT_DIR/Sources/HotKeyManager.swift" \
  "$ROOT_DIR/Sources/WindowTilingEngine.swift" \
  "$ROOT_DIR/Sources/WindowSwitcherEngine.swift" \
  "$ROOT_DIR/Sources/SwitcherPanelController.swift" \
  "$ROOT_DIR/Sources/UpdateManager.swift" \
  "$ROOT_DIR/Sources/PreferencesView.swift" \
  "$ROOT_DIR/Sources/AppDelegate.swift" \
  -o "$MACOS_DIR/$APP_NAME"

echo "[2/5] Generating native AppIcon.icns..."
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit
import CoreGraphics

let outDir = CommandLine.arguments[1]
let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, size) in specs {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = s * 0.08
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: s * 0.225, yRadius: s * 0.225)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.16, green: 0.30, blue: 0.66, alpha: 1.0),
        NSColor(calibratedRed: 0.10, green: 0.15, blue: 0.36, alpha: 1.0),
        NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.18, alpha: 1.0),
    ])!
    gradient.draw(in: bgPath, angle: -55)

    // Subtle top ambient glow inside the squircle
    NSGraphicsContext.saveGraphicsState()
    bgPath.addClip()
    let glowRect = NSRect(x: s * 0.05, y: s * 0.48, width: s * 0.9, height: s * 0.52)
    let glow = NSGradient(
        starting: NSColor(calibratedRed: 0.45, green: 0.72, blue: 1.0, alpha: 0.22),
        ending: NSColor(calibratedRed: 0.45, green: 0.72, blue: 1.0, alpha: 0.0)
    )!
    glow.draw(in: NSBezierPath(ovalIn: glowRect), relativeCenterPosition: .zero)
    NSGraphicsContext.restoreGraphicsState()

    NSColor.white.withAlphaComponent(0.22).setStroke()
    bgPath.lineWidth = max(1, s * 0.016)
    bgPath.stroke()

    // Window tiles composition with soft shadow
    let pad = s * 0.205
    let gap = s * 0.055
    let innerW = s - pad * 2
    let innerH = s - pad * 2
    let leftW = (innerW - gap) * 0.52
    let rightW = innerW - gap - leftW
    let rowH = (innerH - gap) * 0.5
    let r = max(2.0, s * 0.068)

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.018)
    shadow.shadowBlurRadius = s * 0.035

    let leftTile = NSRect(x: pad, y: pad, width: leftW, height: innerH)
    let topRightTile = NSRect(x: pad + leftW + gap, y: pad + rowH + gap, width: rightW, height: rowH)
    let bottomRightTile = NSRect(x: pad + leftW + gap, y: pad, width: rightW, height: rowH)

    // Left main window card (frosted pearl white)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let leftPath = NSBezierPath(roundedRect: leftTile, xRadius: r, yRadius: r)
    NSGradient(
        starting: NSColor(calibratedRed: 0.98, green: 0.99, blue: 1.0, alpha: 0.97),
        ending: NSColor(calibratedRed: 0.86, green: 0.91, blue: 0.98, alpha: 0.95)
    )!.draw(in: leftPath, angle: -80)
    NSGraphicsContext.restoreGraphicsState()

    // Subtle traffic lights on main window for larger icon sizes
    if size >= 64 {
        let dotR = s * 0.017
        let dotY = leftTile.maxY - s * 0.062
        let dotStartX = leftTile.minX + s * 0.052
        let dotStep = s * 0.044
        let dotColors: [NSColor] = [
            NSColor(calibratedRed: 1.0, green: 0.37, blue: 0.34, alpha: 0.92),
            NSColor(calibratedRed: 1.0, green: 0.74, blue: 0.18, alpha: 0.92),
            NSColor(calibratedRed: 0.16, green: 0.79, blue: 0.25, alpha: 0.92),
        ]
        for (i, c) in dotColors.enumerated() {
            c.setFill()
            let cx = dotStartX + CGFloat(i) * dotStep
            NSBezierPath(ovalIn: NSRect(x: cx - dotR, y: dotY - dotR, width: dotR * 2, height: dotR * 2)).fill()
        }
    }

    // Top-right tile (bright sky cyan)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let trPath = NSBezierPath(roundedRect: topRightTile, xRadius: r, yRadius: r)
    NSGradient(
        starting: NSColor(calibratedRed: 0.32, green: 0.84, blue: 1.0, alpha: 0.98),
        ending: NSColor(calibratedRed: 0.09, green: 0.58, blue: 0.96, alpha: 0.96)
    )!.draw(in: trPath, angle: -65)
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.32).setStroke()
    trPath.lineWidth = max(0.8, s * 0.01)
    trPath.stroke()

    // Bottom-right tile (aurora indigo-mint)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    let brPath = NSBezierPath(roundedRect: bottomRightTile, xRadius: r, yRadius: r)
    NSGradient(
        starting: NSColor(calibratedRed: 0.52, green: 0.56, blue: 1.0, alpha: 0.96),
        ending: NSColor(calibratedRed: 0.31, green: 0.36, blue: 0.92, alpha: 0.96)
    )!.draw(in: brPath, angle: -65)
    NSGraphicsContext.restoreGraphicsState()
    NSColor.white.withAlphaComponent(0.28).setStroke()
    brPath.lineWidth = max(0.8, s * 0.01)
    brPath.stroke()

    NSGraphicsContext.restoreGraphicsState()
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
}
SWIFT
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

echo "[3/5] Writing Info.plist & PkgInfo..."
printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"
cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "[4/5] Signing app bundle..."
SIGN_ID="${SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -q '"VanCats Local Sign"'; then
    SIGN_ID="VanCats Local Sign"
  elif security find-identity -p codesigning 2>/dev/null | grep -q '"VanCats Local Sign"'; then
    SIGN_ID="VanCats Local Sign"
  else
    SIGN_ID="-"
  fi
fi
echo "Using signing identity: $SIGN_ID"
codesign --force --deep --sign "$SIGN_ID" "$APP_BUNDLE"

echo "[5/5] Refreshing LaunchServices..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE" >/dev/null 2>&1 || true

if [[ "$MAKE_ZIP" == "1" ]]; then
  ZIP_PATH="$DIST_DIR/${APP_NAME}.zip"
  rm -f "$ZIP_PATH" "${ZIP_PATH}.sha256"
  ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
  shasum -a 256 "$ZIP_PATH" > "${ZIP_PATH}.sha256"
  echo "Packaged: $ZIP_PATH"
fi

echo "Built: $APP_BUNDLE"
