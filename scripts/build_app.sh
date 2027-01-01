#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="LumenTex"
APP_BUNDLE="${PROJECT_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Building ${APP_NAME} (release)..."
cd "${PROJECT_DIR}"
SWIFT_EXTRA_ARGS=()
if [[ -n "${LUMENTEX_SANDBOX_BUILD:-}" ]]; then
    export CLANG_MODULE_CACHE_PATH=/tmp/swift-modcache
    SWIFT_EXTRA_ARGS=(--disable-sandbox --cache-path /tmp/swiftpm-cache --config-path /tmp/swiftpm-config --security-path /tmp/swiftpm-sec -Xswiftc -module-cache-path -Xswiftc /tmp/swift-modcache)
fi
swift build -c release "${SWIFT_EXTRA_ARGS[@]}"

BIN_PATH="$(swift build -c release "${SWIFT_EXTRA_ARGS[@]}" --show-bin-path)/${APP_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
    echo "Error: Built executable not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

# Generate a crisp macOS squircle AppIcon.icns from the Nature + Apple commercial artwork
ICON_SRC="${PROJECT_DIR}/Resources/AppIconSource.jpg"
swift -module-cache-path "${CLANG_MODULE_CACHE_PATH:-/tmp/swift-modcache}" - "${ICON_SRC}" "${RESOURCES_DIR}/AppIcon.icns" <<'SWIFT_ICON'
import AppKit
import CoreGraphics

let srcPath = CommandLine.arguments[1]
let outPath = CommandLine.arguments[2]
guard let srcImage = NSImage(contentsOfFile: srcPath),
      let srcCG = srcImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load icon source at \(srcPath)\n", stderr)
    exit(1)
}

let icnsEntries: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("icp6", 64),
    ("ic07", 128),
    ("ic08", 256),
    ("ic09", 512),
    ("ic10", 1024),
    ("ic11", 32),
    ("ic12", 64),
    ("ic13", 256),
    ("ic14", 512)
]

func renderIconPNG(px: Int) -> Data? {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .calibratedRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: px, height: px)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }
    ctx.interpolationQuality = .high

    let w = CGFloat(px)
    // Standard macOS Big Sur+ icon inset (~9.7% margin for Dock optical alignment & soft shadow)
    let inset = w * 0.095
    let rect = CGRect(x: inset, y: inset, width: w - inset * 2, height: w - inset * 2)
    let corner = rect.width * 0.225
    let squircle = CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Soft Apple commercial elevation shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -w * 0.014), blur: w * 0.032, color: NSColor.black.withAlphaComponent(0.36).cgColor)
    ctx.addPath(squircle)
    ctx.setFillColor(NSColor.black.cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Draw full-bleed Nature + Apple prism artwork clipped to squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    ctx.draw(srcCG, in: rect)

    // Subtle Apple hardware optical glass inner rim highlight
    ctx.addPath(squircle)
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.22).cgColor)
    ctx.setLineWidth(max(1.0, w * 0.008))
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func appendUInt32BE(_ data: inout Data, _ val: UInt32) {
    var be = val.bigEndian
    data.append(Data(bytes: &be, count: 4))
}

var cache: [Int: Data] = [:]
var body = Data()
for (fourCC, px) in icnsEntries {
    let png = cache[px] ?? renderIconPNG(px: px)
    if let pngData = png {
        cache[px] = pngData
        body.append(Data(fourCC.utf8))
        appendUInt32BE(&body, UInt32(8 + pngData.count))
        body.append(pngData)
    }
}

var icns = Data("icns".utf8)
appendUInt32BE(&icns, UInt32(8 + body.count))
icns.append(body)
try icns.write(to: URL(fileURLWithPath: outPath))
SWIFT_ICON

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.lumentex.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>3.0.3</string>
    <key>CFBundleVersion</key>
    <string>3003</string>
    <!-- Permit custom trust only for the pinned statistics host. PresenceTransport
         requires HTTPS on the exact port and refuses redirects. -->
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSExceptionDomains</key>
        <dict>
            <key>hk.wwszxc.tax</key>
            <dict>
                <key>NSExceptionAllowsInsecureHTTPLoads</key>
                <true/>
            </dict>
        </dict>
    </dict>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>LaTeX Source File</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>tex</string>
                <string>bib</string>
                <string>sty</string>
                <string>cls</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Folder</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.folder</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

# Ad-hoc sign so macOS Gatekeeper / local launch runs smoothly
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --strict "${APP_BUNDLE}"

echo "==> Done! App bundle created at: ${APP_BUNDLE}"
