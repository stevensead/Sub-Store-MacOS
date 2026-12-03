#!/bin/bash
# 构建无开发者签名（ad-hoc 签名、未公证）的 Sub Store Release UDZO DMG 与 SHA-256 校验文件。
# 用法：[VERSION=1.0.0] [ARCH=arm64|x86_64|universal] [DIST=./dist] Scripts/package-dmg.sh
# 严禁写入 /Applications，严禁启动 Sub Store.app。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SHARED_XCCONFIG="$ROOT/Config/Shared.xcconfig"
PROJECT_PATH="$ROOT/SubStoreMac.xcodeproj"
SCHEME="SubStoreMac"
APP_BUNDLE_NAME="Sub Store.app"
APP_EXECUTABLE_NAME="Sub Store"
APP_SIGN_ID="org.substore.SubStoreMac"
ENTITLEMENTS="$ROOT/SubStoreMac/Resources/SubStoreMac.entitlements"

read_marketing_version() {
    local xcconfig="$1"
    if [ ! -f "$xcconfig" ]; then
        return 1
    fi
    /usr/bin/awk -F'=' '
        /^[[:space:]]*MARKETING_VERSION[[:space:]]*=/ {
            val = $2
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
            print val
            exit
        }
    ' "$xcconfig"
}

if [ -z "${VERSION:-}" ]; then
    VERSION="$(read_marketing_version "$SHARED_XCCONFIG" || true)"
fi
if [ -z "${VERSION:-}" ]; then
    echo "package-dmg: 无法确定 VERSION（请设置 VERSION 或检查 Config/Shared.xcconfig）" >&2
    exit 1
fi

ARCH="${ARCH:-arm64}"
DIST="${DIST:-$ROOT/dist}"

case "$ARCH" in
    arm64)
        XCODE_ARCHS="arm64"
        EXPECTED_ARCHS="arm64"
        ;;
    x86_64)
        XCODE_ARCHS="x86_64"
        EXPECTED_ARCHS="x86_64"
        ;;
    universal)
        XCODE_ARCHS="arm64 x86_64"
        EXPECTED_ARCHS="arm64 x86_64"
        ;;
    *)
        echo "package-dmg: 不支持的 ARCH='$ARCH'（仅支持 arm64|x86_64|universal）" >&2
        exit 1
        ;;
esac

[ -d "$PROJECT_PATH" ] || { echo "package-dmg: 缺少工程目录 $PROJECT_PATH" >&2; exit 1; }
[ -f "$ENTITLEMENTS" ] || { echo "package-dmg: 缺少 entitlements 文件 $ENTITLEMENTS" >&2; exit 1; }

DMG_NAME="Sub-Store-${VERSION}-macos-${ARCH}.dmg"
VOL_NAME="Sub Store ${VERSION} ${ARCH}"
DMG_PATH="$DIST/$DMG_NAME"
SHA_PATH="$DIST/${DMG_NAME}.sha256"

DERIVED_DATA="$DIST/.derived-data-${ARCH}"
STAGE="$DIST/.dmg-stage-${ARCH}"
RW_DMG="$DIST/.dmg-rw-${ARCH}.dmg"
MNT="$DIST/.dmg-mnt-${ARCH}"
BG_1X="$DIST/.dmg-bg-${ARCH}-1x.png"
BG_2X="$DIST/.dmg-bg-${ARCH}-2x.png"
ICON_TMP="$DIST/.dmg-icon-${ARCH}.icns"

cleanup() {
    if [ -d "$MNT" ]; then
        /usr/bin/hdiutil detach "$MNT" >/dev/null 2>&1 || /usr/bin/hdiutil detach "$MNT" -force >/dev/null 2>&1 || true
    fi
    /bin/rm -rf "$MNT" "$RW_DMG" "$STAGE" "$BG_1X" "$BG_2X" "$ICON_TMP" "$DERIVED_DATA"
}
trap cleanup EXIT

set_custom_icon_flag() {
    local target="$1"
    local setfile_bin=""
    if [ -x /usr/bin/SetFile ] && /usr/bin/SetFile -a C "$target" 2>/dev/null; then
        return 0
    fi
    if setfile_bin="$(/usr/bin/xcrun -f SetFile 2>/dev/null)" && [ -x "$setfile_bin" ]; then
        if "$setfile_bin" -a C "$target" 2>/dev/null; then
            return 0
        fi
    fi
    # 兜底方案：在 com.apple.FinderInfo（大端第 8..9 字节）中写入 kHasCustomIcon (0x0400)
    /usr/bin/swift - "$target" <<'SWIFT'
import Darwin
import Foundation

let path = CommandLine.arguments[1]
let attr = "com.apple.FinderInfo"
var buf = [UInt8](repeating: 0, count: 32)
let len = getxattr(path, attr, &buf, buf.count, 0, 0)
if len < 0 && errno != ENOATTR {
    fputs("package-dmg: getxattr failed with errno \(errno)\n", stderr)
    exit(1)
}
buf[8] |= 0x04
if setxattr(path, attr, buf, buf.count, 0, 0) != 0 {
    fputs("package-dmg: setxattr failed with errno \(errno)\n", stderr)
    exit(1)
}
SWIFT
}

configure_finder_layout() {
    local mount_path="$1"
    local bg_path="$2"
    local timeout_sec="${DMG_FINDER_TIMEOUT:-35}"
    local osa_pid watcher_pid rc

    /usr/bin/osascript - "$mount_path" "$bg_path" <<'APPLESCRIPT' &
on run argv
    set mountPath to item 1 of argv
    set bgPath to item 2 of argv
    set volAlias to (POSIX file mountPath) as alias
    set bgAlias to (POSIX file bgPath) as alias

    with timeout of 25 seconds
        tell application "Finder"
            set volItem to item volAlias
            open volItem
            delay 0.5
            set win to container window of volItem
            set current view of win to icon view
            set toolbar visible of win to false
            set statusbar visible of win to false
            try
                set pathbar visible of win to false
            end try
            try
                set sidebar width of win to 0
            end try
            set bounds of win to {220, 140, 880, 588}
            set theViewOptions to the icon view options of win
            set arrangement of theViewOptions to not arranged
            set icon size of theViewOptions to 112
            set text size of theViewOptions to 13
            set label position of theViewOptions to bottom
            set background picture of theViewOptions to bgAlias

            -- 可见项：第一行与 >>> 箭头在 y=148 对齐，安装说明居中于下半区
            set position of item "Sub Store.app" of volItem to {190, 148}
            set position of item "Applications" of volItem to {470, 148}
            set position of item "安装说明 Install.txt" of volItem to {330, 326}

            -- 将隐藏点文件移出可视窗口（避免开启“显示隐藏文件”的用户看到杂乱图标）
            set hiddenNames to {".background", ".fseventsd", ".VolumeIcon.icns", ".Trashes", ".DS_Store"}
            repeat with hName in hiddenNames
                try
                    set position of item (contents of hName) of volItem to {900, 900}
                end try
                try
                    set hAlias to (POSIX file (mountPath & "/" & (contents of hName))) as alias
                    set position of (item hAlias) to {900, 900}
                end try
            end repeat
            try
                repeat with dotItem in (every item of volItem whose name starts with ".")
                    try
                        set position of dotItem to {900, 900}
                    end try
                end repeat
            end try

            close (container window of volItem)
            open volItem
            delay 0.5
            update volItem without registering applications
            delay 1.5
            close (container window of volItem)
        end tell
    end timeout
end run
APPLESCRIPT
    osa_pid=$!

    (
        /bin/sleep "$timeout_sec"
        if kill -0 "$osa_pid" 2>/dev/null; then
            echo "package-dmg: warning: Finder AppleScript 超过 ${timeout_sec}s，已中止并优雅降级" >&2
            kill "$osa_pid" 2>/dev/null || true
            /bin/sleep 1
            kill -9 "$osa_pid" 2>/dev/null || true
        fi
    ) &
    watcher_pid=$!

    set +e
    wait "$osa_pid"
    rc=$?
    set -e

    kill "$watcher_pid" 2>/dev/null || true
    wait "$watcher_pid" 2>/dev/null || true

    if [ "$rc" -ne 0 ]; then
        echo "package-dmg: warning: Finder AppleScript 未完成 (exit=$rc)，已降级继续打包（可能处于无 GUI 会话或未授予 Automation 权限）" >&2
        return 1
    fi
    return 0
}

echo "package-dmg: 开始打包 $DMG_NAME (volume='$VOL_NAME', arch='$ARCH', version='$VERSION')"

/bin/mkdir -p "$DIST"
if [ -d "$MNT" ]; then
    /usr/bin/hdiutil detach "$MNT" -force >/dev/null 2>&1 || true
fi
/bin/rm -rf "$STAGE" "$MNT" "$RW_DMG" "$BG_1X" "$BG_2X" "$ICON_TMP" "$DERIVED_DATA"
/bin/mkdir -p "$STAGE/.background"

# --- 1. Release 构建（关闭自动开发者签名）------------------------------------
echo "package-dmg: xcodebuild Release (ARCHS='$XCODE_ARCHS')"
/usr/bin/xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    ARCHS="$XCODE_ARCHS" \
    ONLY_ACTIVE_ARCH=NO \
    MARKETING_VERSION="$VERSION" \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" \
    build

BUILT_APP="$DERIVED_DATA/Build/Products/Release/$APP_BUNDLE_NAME"
[ -d "$BUILT_APP" ] || { echo "package-dmg: 未找到构建产物 $BUILT_APP" >&2; exit 1; }

APP_STAGE="$STAGE/$APP_BUNDLE_NAME"
/bin/cp -R "$BUILT_APP" "$APP_STAGE"

# --- 2. 资源、权限位与架构校验 -----------------------------------------------
APP_ICON="$APP_STAGE/Contents/Resources/AppIcon.icns"
APP_BIN="$APP_STAGE/Contents/MacOS/$APP_EXECUTABLE_NAME"

[ -f "$APP_ICON" ] || { echo "package-dmg: 缺少 $APP_ICON" >&2; exit 1; }
[ -x "$APP_BIN" ] || { echo "package-dmg: 缺少可执行文件 $APP_BIN" >&2; exit 1; }

bad_bits="$(/usr/bin/find "$APP_STAGE" \( -perm -4000 -o -perm -2000 \) -print 2>/dev/null || true)"
if [ -n "$bad_bits" ]; then
    echo "package-dmg: 发现非法 setuid/setgid 权限位，已拒绝打包：" >&2
    printf '%s\n' "$bad_bits" >&2
    exit 1
fi

ACTUAL_ARCHS="$(/usr/bin/lipo -archs "$APP_BIN" 2>/dev/null | /usr/bin/tr ' ' '\n' | /usr/bin/sort | /usr/bin/tr '\n' ' ' | /usr/bin/sed 's/[[:space:]]*$//')"
if [ "$ACTUAL_ARCHS" != "$EXPECTED_ARCHS" ]; then
    echo "package-dmg: 可执行文件架构为 '$ACTUAL_ARCHS'，期望 '$EXPECTED_ARCHS'" >&2
    exit 1
fi
echo "package-dmg: 架构校验通过 ($ACTUAL_ARCHS)"

# --- 3. 统一 ad-hoc 签名与严格校验 -------------------------------------------
echo "package-dmg: ad-hoc codesign ($APP_SIGN_ID)"
/usr/bin/codesign --force --sign - \
    --identifier "$APP_SIGN_ID" \
    --entitlements "$ENTITLEMENTS" \
    --options runtime \
    "$APP_STAGE"

/usr/bin/codesign --verify --verbose=2 --strict "$APP_STAGE"
echo "package-dmg: codesign 严格校验通过"

# 生成符合 macOS 标准圆角网格与柔和阴影的圆角 .icns（用于 .VolumeIcon.icns 与 .dmg 外部文件图标，避免正方形黑块）
ICONSET_TMP="$DIST/.dmg-iconset-${ARCH}.iconset"
/bin/rm -rf "$ICONSET_TMP"
/bin/mkdir -p "$ICONSET_TMP"
/usr/bin/swift - "$APP_ICON" "$ICONSET_TMP" <<'SWIFT'
import AppKit
import CoreGraphics
import Foundation

let sourcePath = CommandLine.arguments[1]
let iconsetDir = CommandLine.arguments[2]

guard let sourceImage = NSImage(contentsOfFile: sourcePath) else {
    fputs("package-dmg: failed to load source icon at \(sourcePath)\n", stderr)
    exit(1)
}

var proposedRect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
guard let sourceCG = sourceImage.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil) else {
    fputs("package-dmg: failed to decode cgImage from \(sourcePath)\n", stderr)
    exit(1)
}

func renderRoundedIcon(pixels: Int) -> CGImage? {
    let size = CGFloat(pixels)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let inset = size * (100.0 / 1024.0)
    let plateRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = size * (186.0 / 1024.0)
    let platePath = CGPath(roundedRect: plateRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // 1. 柔和底部投影（CoreGraphics 坐标系 y 向上，故负 y 向下投射）
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -size * (12.0 / 1024.0)),
        blur: size * (22.0 / 1024.0),
        color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.28)
    )
    ctx.addPath(platePath)
    ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. 圆角裁切绘制原图标
    ctx.saveGState()
    ctx.addPath(platePath)
    ctx.clip()
    ctx.draw(sourceCG, in: plateRect)
    ctx.restoreGState()

    // 3. 极细外轮廓描边
    let strokeInset = max(0.5, size * (1.0 / 1024.0))
    let strokeRect = plateRect.insetBy(dx: strokeInset, dy: strokeInset)
    let strokePath = CGPath(
        roundedRect: strokeRect,
        cornerWidth: max(0, radius - strokeInset),
        cornerHeight: max(0, radius - strokeInset),
        transform: nil
    )
    ctx.addPath(strokePath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(max(1.0, size * (2.0 / 1024.0)))
    ctx.strokePath()

    return ctx.makeImage()
}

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

for (name, px) in specs {
    guard let img = renderRoundedIcon(pixels: px) else {
        fputs("package-dmg: failed to render \(name)\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: img)
    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fputs("package-dmg: failed to encode png for \(name)\n", stderr)
        exit(1)
    }
    let outURL = URL(fileURLWithPath: iconsetDir).appendingPathComponent(name)
    do {
        try pngData.write(to: outURL)
    } catch {
        fputs("package-dmg: failed to write \(name): \(error)\n", stderr)
        exit(1)
    }
}
SWIFT
/usr/bin/iconutil -c icns "$ICONSET_TMP" -o "$ICON_TMP"
/bin/rm -rf "$ICONSET_TMP"

# --- 4. 生成多分辨率 Retina Finder 背景图与安装说明 ---------------------------
/usr/bin/swift "$ROOT/Scripts/make-dmg-bg.swift" "$BG_1X" "$BG_2X"
/usr/bin/tiffutil -cathidpicheck "$BG_1X" "$BG_2X" -out "$STAGE/.background/background.tiff"
/bin/rm -f "$BG_1X" "$BG_2X"

# 创建指向 /Applications 的软链接（标准拖拽安装引导；绝不写入 /Applications）
/bin/ln -s /Applications "$STAGE/Applications"

cat > "$STAGE/安装说明 Install.txt" <<EOF
Sub Store ${VERSION} — 安装说明 / Install Notes

1. 安装：将 Sub Store 拖到 Applications（应用程序），再从「应用程序」打开。
2. 首次打开被拦截（本包为 ad-hoc 签名、未公证）：打开「系统设置 → 隐私与安全性」，
   点底部「仍要打开」即可；或在终端运行：
   xattr -dr com.apple.quarantine "/Applications/Sub Store.app"
3. 升级 / 卸载：升级前请先退出旧版再拖入覆盖；卸载时直接从「应用程序」移到废纸篓即可。

---

1. Install: Drag Sub Store into Applications, then open it from Applications.
2. First open blocked (ad-hoc signed, unnotarized): Open System Settings → Privacy & Security
   and click "Open Anyway", or run in Terminal:
   xattr -dr com.apple.quarantine "/Applications/Sub Store.app"
3. Upgrade / Uninstall: Quit the old version before replacing; move "Sub Store.app" to Trash to uninstall.

Version: ${VERSION}
Arch: ${ARCH}
EOF

# --- 5. 创建临时 UDRW HFS+ 镜像、配置卷图标与 Finder 窗口布局 -----------------
/bin/rm -f "$DMG_PATH" "$SHA_PATH" "$RW_DMG"
/usr/bin/hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$STAGE" \
    -fs HFS+ \
    -ov \
    -format UDRW \
    "$RW_DMG"

/bin/mkdir -p "$MNT"
# 不加 -nobrowse，以便 Finder 打开并写入 .DS_Store（仅限此临时构建卷）
/usr/bin/hdiutil attach \
    -readwrite \
    -noverify \
    -mountpoint "$MNT" \
    "$RW_DMG" >/dev/null

# 直接写入卷图标并设置 kHasCustomIcon，避免 hdiutil create -srcfolder -fs HFS+ 丢失顶层点文件
/bin/cp "$ICON_TMP" "$MNT/.VolumeIcon.icns"
set_custom_icon_flag "$MNT"

if configure_finder_layout "$MNT" "$MNT/.background/background.tiff"; then
    ds_ok=0
    for _ in 1 2 3 4 5 6; do
        if [ -s "$MNT/.DS_Store" ]; then
            ds_ok=1
            break
        fi
        /bin/sleep 0.5
    done
    if [ "$ds_ok" -ne 1 ]; then
        echo "package-dmg: warning: .DS_Store 在卸载前尚未生成" >&2
    fi
fi

# 确保 Finder 完成布局后卷图标与 kHasCustomIcon 仍完整，并尽量清理 .fseventsd
[ -f "$MNT/.VolumeIcon.icns" ] || /bin/cp "$ICON_TMP" "$MNT/.VolumeIcon.icns"
set_custom_icon_flag "$MNT"
/bin/rm -rf "$MNT/.fseventsd" 2>/dev/null || true
/bin/sync

detach_ok=0
for _ in 1 2 3 4 5; do
    if /usr/bin/hdiutil detach "$MNT" >/dev/null 2>&1; then
        detach_ok=1
        break
    fi
    /bin/sleep 1
done
if [ "$detach_ok" -ne 1 ]; then
    /usr/bin/hdiutil detach "$MNT" -force >/dev/null
fi
/bin/rmdir "$MNT" 2>/dev/null || true

# --- 6. 转换为压缩只读 UDZO 镜像、设置 .dmg 文件图标并生成 SHA-256 ------------
/usr/bin/hdiutil convert "$RW_DMG" \
    -format UDZO \
    -ov \
    -o "$DMG_PATH"

/bin/rm -rf "$RW_DMG" "$STAGE" "$DERIVED_DATA"

# 为 .dmg 文件自身设置应用图标（在生成 SHA-256 之前完成）
/usr/bin/swift - "$ICON_TMP" "$DMG_PATH" <<'SWIFT'
import AppKit
import Foundation

let iconPath = CommandLine.arguments[1]
let dmgPath = CommandLine.arguments[2]
guard let image = NSImage(contentsOfFile: iconPath) else {
    fputs("package-dmg: failed to load icon image at \(iconPath)\n", stderr)
    exit(1)
}
guard NSWorkspace.shared.setIcon(image, forFile: dmgPath, options: []) else {
    fputs("package-dmg: failed to set Finder icon on \(dmgPath)\n", stderr)
    exit(1)
}
SWIFT

/bin/rm -f "$ICON_TMP"

SHA="$(/usr/bin/shasum -a 256 "$DMG_PATH" | /usr/bin/awk '{print $1}')"
BYTES="$(/usr/bin/stat -f%z "$DMG_PATH")"
printf '%s  %s\n' "$SHA" "$DMG_NAME" > "$SHA_PATH"

echo "package-dmg: 完成 $DMG_PATH ($BYTES bytes, sha256=$SHA)"
echo "package-dmg: 校验文件 $SHA_PATH"
