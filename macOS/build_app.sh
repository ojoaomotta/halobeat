#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Lumn.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building Lumn (Release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/Lumn"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: Binary not found at $BIN_PATH"
  exit 1
fi

echo "==> Creating Lumn.app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/Lumn"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

echo "==> Generating AppIcon.icns..."
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit

let outDir = CommandLine.arguments[1]
let sizes = [16, 32, 64, 128, 256, 512, 1024]

func renderIcon(px: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    let s = CGFloat(px)
    let rect = CGRect(x: s * 0.04, y: s * 0.04, width: s * 0.92, height: s * 0.92)
    let corner = s * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Deep obsidian background with subtle rose glow
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    let bgColors = [
        NSColor(red: 0.07, green: 0.05, blue: 0.09, alpha: 1.0).cgColor,
        NSColor(red: 0.02, green: 0.02, blue: 0.03, alpha: 1.0).cgColor
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 1])!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])

    // Soft magenta-blue ambient halo inside icon
    let haloColors = [
        NSColor(red: 0.98, green: 0.25, blue: 0.56, alpha: 0.35).cgColor,
        NSColor(red: 0.25, green: 0.32, blue: 0.96, alpha: 0.12).cgColor,
        NSColor.clear.cgColor
    ] as CFArray
    let haloGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: haloColors, locations: [0, 0.55, 1])!
    ctx.drawRadialGradient(haloGrad, startCenter: CGPoint(x: s * 0.5, y: s * 0.5), startRadius: 0, endCenter: CGPoint(x: s * 0.5, y: s * 0.5), endRadius: s * 0.46, options: [])
    ctx.restoreGState()

    // Crisp rim stroke
    ctx.addPath(bgPath)
    ctx.setStrokeColor(NSColor(red: 0.98, green: 0.42, blue: 0.62, alpha: 0.45).cgColor)
    ctx.setLineWidth(max(1.0, s * 0.015))
    ctx.strokePath()

    // 7-dot hexagonal pink cluster
    let cx = s * 0.5
    let cy = s * 0.5
    let dotR = s * 0.098
    let ringR = s * 0.245

    func drawDot(x: CGFloat, y: CGFloat, color: NSColor) {
        let dotRect = CGRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2)
        ctx.setFillColor(color.cgColor)
        ctx.fillEllipse(in: dotRect)
    }

    drawDot(x: cx, y: cy, color: NSColor(red: 1.0, green: 0.48, blue: 0.62, alpha: 1.0))
    for i in 0..<6 {
        let a = CGFloat(i) * (.pi / 3.0) - .pi / 6.0
        let x = cx + cos(a) * ringR
        let y = cy + sin(a) * ringR
        let col = (i % 2 == 0)
            ? NSColor(red: 0.99, green: 0.33, blue: 0.54, alpha: 1.0)
            : NSColor(red: 0.84, green: 0.19, blue: 0.44, alpha: 1.0)
        drawDot(x: x, y: y, color: col)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let mapping: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in mapping {
    let data = renderIcon(px: px)
    try! data.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "==> Ad-hoc signing Lumn.app..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Done! App bundle created at: $APP_BUNDLE"
