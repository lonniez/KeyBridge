#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="${KEYBRIDGE_VERSION:-1.0.0}"
BUNDLE_ID="${KEYBRIDGE_BUNDLE_ID:-io.keybridge.mac}"
SIGN_IDENTITY="${KEYBRIDGE_SIGN_IDENTITY:--}"
STAGE_DIR="$PROJECT_DIR/.build/dmg-stage"
OUT_DIR="$PROJECT_DIR/dist/release"

rm -rf "$STAGE_DIR"
mkdir -p "$STAGE_DIR" "$OUT_DIR"

cd "$PROJECT_DIR"

echo "🔨 [1/5] 尝试编译 Apple Silicon + Intel 通用 Release 二进制..."
ARCH_LABEL="universal"
if swift build -c release --arch arm64 --arch x86_64 --product iPhoneKeyBridge; then
    BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/iPhoneKeyBridge"
else
    echo "⚠️  当前工具链不支持 x86_64 交叉编译，回退为 Apple Silicon (arm64) 原生构建..."
    ARCH_LABEL="arm64"
    swift build -c release --product iPhoneKeyBridge
    BIN_PATH="$(swift build -c release --show-bin-path)/iPhoneKeyBridge"
fi

echo "🔍 二进制架构信息："
lipo -info "$BIN_PATH" || file "$BIN_PATH"

APP_BUNDLE="$STAGE_DIR/KeyBridge.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "📦 [2/5] 组装 KeyBridge.app..."
cp "$BIN_PATH" "$MACOS_DIR/KeyBridge"
chmod +x "$MACOS_DIR/KeyBridge"

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>KeyBridge</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>KeyBridge</string>
    <key>CFBundleDisplayName</key>
    <string>KeyBridge</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSLocalNetworkUsageDescription</key>
    <string>KeyBridge listens on your local Wi-Fi network so your iPhone can stream real-time keystrokes directly to your Mac.</string>
    <key>NSBonjourServices</key>
    <array>
        <string>_iphonekey._tcp</string>
    </array>
</dict>
</plist>
EOF

echo "🎨 [3/5] 生成高清 AppIcon.icns..."
ICONSET_DIR="$PROJECT_DIR/.build/DmgAppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" << 'SWIFT_EOF'
import AppKit
import CoreGraphics

let outDir = CommandLine.arguments[1]

func renderPNG(size: Int, to path: String) {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return }

    let s = CGFloat(size)
    let margin = s * 0.08
    let rect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let bgPath = CGPath(roundedRect: rect, cornerWidth: rect.width * 0.22, cornerHeight: rect.height * 0.22, transform: nil)
    ctx.addPath(bgPath)
    ctx.clip()

    let colors = [
        CGColor(red: 0.09, green: 0.28, blue: 0.68, alpha: 1.0),
        CGColor(red: 0.04, green: 0.10, blue: 0.24, alpha: 1.0)
    ] as CFArray
    if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
    }

    let kbW = rect.width * 0.72
    let kbH = rect.height * 0.42
    let kbX = (s - kbW) / 2
    let kbY = rect.minY + rect.height * 0.20
    let kbRect = CGRect(x: kbX, y: kbY, width: kbW, height: kbH)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.95))
    ctx.addPath(CGPath(roundedRect: kbRect, cornerWidth: s * 0.05, cornerHeight: s * 0.05, transform: nil))
    ctx.fillPath()

    ctx.setFillColor(CGColor(red: 0.10, green: 0.22, blue: 0.48, alpha: 0.85))
    let rows = 3, cols = 6
    let padX = kbW * 0.09, padY = kbH * 0.16, gapX = kbW * 0.035, gapY = kbH * 0.10
    let keyW = (kbW - padX * 2 - gapX * CGFloat(cols - 1)) / CGFloat(cols)
    let keyH = (kbH - padY * 2 - gapY * CGFloat(rows - 1)) / CGFloat(rows)
    for r in 0..<rows {
        if r == 0 {
            let sw = kbW * 0.52
            let sr = CGRect(x: (s - sw) / 2, y: kbY + padY, width: sw, height: keyH)
            ctx.addPath(CGPath(roundedRect: sr, cornerWidth: keyH * 0.28, cornerHeight: keyH * 0.28, transform: nil))
            ctx.fillPath()
        } else {
            for c in 0..<cols {
                let kr = CGRect(x: kbX + padX + CGFloat(c) * (keyW + gapX), y: kbY + padY + CGFloat(r) * (keyH + gapY), width: keyW, height: keyH)
                ctx.addPath(CGPath(roundedRect: kr, cornerWidth: keyH * 0.25, cornerHeight: keyH * 0.25, transform: nil))
                ctx.fillPath()
            }
        }
    }

    ctx.setStrokeColor(CGColor(red: 0.48, green: 0.88, blue: 1.0, alpha: 0.96))
    ctx.setLineCap(.round)
    let center = CGPoint(x: s / 2, y: kbY + kbH + rect.height * 0.03)
    for i in 0..<2 {
        ctx.setLineWidth(s * 0.034)
        let r = rect.width * (0.10 + CGFloat(i) * 0.085)
        ctx.addArc(center: center, radius: r, startAngle: .pi * 0.24, endAngle: .pi * 0.76, clockwise: false)
        ctx.strokePath()
    }

    if let cg = ctx.makeImage() {
        let rep = NSBitmapImageRep(cgImage: cg)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
    }
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]
for (name, sz) in specs { renderPNG(size: sz, to: "\(outDir)/\(name)") }
SWIFT_EOF

iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "✍️ [4/5] 签名 KeyBridge.app..."
codesign --force --deep --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP_BUNDLE"

echo "💿 [5/5] 打包拖拽式 DMG 镜像..."
ln -s /Applications "$STAGE_DIR/Applications"

DMG_NAME="KeyBridge-${VERSION}-macOS-${ARCH_LABEL}.dmg"
DMG_PATH="$OUT_DIR/$DMG_NAME"
rm -f "$DMG_PATH" "${DMG_PATH}.sha256"

hdiutil create \
  -volname "KeyBridge ${VERSION}" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

(cd "$OUT_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")
rm -rf "$STAGE_DIR"

echo "✅ DMG 构建完成："
ls -lh "$DMG_PATH" "${DMG_PATH}.sha256"
cat "${DMG_PATH}.sha256"
