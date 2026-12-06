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
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: s * 0.22, yRadius: s * 0.22)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.11, green: 0.22, blue: 0.38, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.06, green: 0.11, blue: 0.20, alpha: 1.0)
    )!
    gradient.draw(in: bgPath, angle: -55)

    NSColor.white.withAlphaComponent(0.18).setStroke()
    bgPath.lineWidth = max(1, s * 0.02)
    bgPath.stroke()

    // Draw split window grid motif (left half + two right quarters)
    let pad = s * 0.22
    let gap = s * 0.055
    let innerW = s - pad * 2
    let innerH = s - pad * 2
    let colW = (innerW - gap) * 0.5
    let rowH = (innerH - gap) * 0.5
    let r = max(1.5, s * 0.055)

    let leftTile = NSRect(x: pad, y: pad, width: colW, height: innerH)
    let topRightTile = NSRect(x: pad + colW + gap, y: pad + rowH + gap, width: colW, height: rowH)
    let bottomRightTile = NSRect(x: pad + colW + gap, y: pad, width: colW, height: rowH)

    NSColor(calibratedRed: 0.38, green: 0.78, blue: 1.0, alpha: 0.95).setFill()
    NSBezierPath(roundedRect: leftTile, xRadius: r, yRadius: r).fill()

    NSColor(calibratedRed: 0.95, green: 0.97, blue: 1.0, alpha: 0.92).setFill()
    NSBezierPath(roundedRect: topRightTile, xRadius: r, yRadius: r).fill()

    NSColor(calibratedRed: 0.55, green: 0.88, blue: 0.85, alpha: 0.92).setFill()
    NSBezierPath(roundedRect: bottomRightTile, xRadius: r, yRadius: r).fill()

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
