#!/usr/bin/env zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

VERSION="${AURA_VERSION:-1.2.1}"
BUILD_NUMBER="${AURA_BUILD_NUMBER:-6}"
UNIVERSAL="${AURA_UNIVERSAL:-0}"

echo "🔨 Building AuraNotch executable (v${VERSION} build ${BUILD_NUMBER})..."
if [ "$UNIVERSAL" = "1" ]; then
    echo "🌐 Building Universal Binary (arm64 + x86_64)..."
    swift build --disable-sandbox -c release --arch arm64 --arch x86_64
    BIN_PATH="$(swift build --disable-sandbox -c release --arch arm64 --arch x86_64 --show-bin-path)/AuraNotch"
else
    swift build --disable-sandbox -c release
    BIN_PATH="$(swift build --disable-sandbox -c release --show-bin-path)/AuraNotch"
fi
APP_BUNDLE="$PROJECT_DIR/build/AuraNotch.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/AuraNotch"
chmod +x "$MACOS_DIR/AuraNotch"

# Ensure AppIcon.icns is present
if [ ! -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
    echo "🎨 Generating AppIcon.icns..."
    swift "$PROJECT_DIR/Scripts/generate_icon.swift"
fi
cp "$PROJECT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"

# Copy Apple Mandatory Privacy Manifest
if [ -f "$PROJECT_DIR/Resources/PrivacyInfo.xcprivacy" ]; then
    cp "$PROJECT_DIR/Resources/PrivacyInfo.xcprivacy" "$RESOURCES_DIR/PrivacyInfo.xcprivacy"
fi

cat > "$CONTENTS_DIR/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>AuraNotch · 流光岛</string>
    <key>CFBundleExecutable</key>
    <string>AuraNotch</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.auranotch.notchisland</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>AuraNotch</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>ITSAppUsesNonExemptEncryption</key>
    <false/>
    <key>NSCameraUsageDescription</key>
    <string>AuraNotch 需要访问前置摄像头以在灵动刘海岛内提供随身美妆镜预览功能。</string>
    <key>NSAppleMusicUsageDescription</key>
    <string>AuraNotch 需要获取当前播放的音乐信息与歌词以在灵动刘海岛内实时呈现。</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>AuraNotch 需要读取 Apple Music / Spotify 播放状态与执行系统快捷指令。</string>
    <key>NSCalendarsUsageDescription</key>
    <string>AuraNotch 需要读取系统日历中的企业微信/会议日程，以在刘海区域展示下一场会议倒计时与一键入会。</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>AuraNotch 需要读取系统日历中的企业微信/会议日程，以在刘海区域展示下一场会议倒计时与一键入会。</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>AuraNotch 需要监听蓝牙设备连接状态，以在连接 AirPods 或键鼠时展示灵动岛弹窗。</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>AuraNotch 需要屏幕录制权限以在您框选区域后实时捕获并无缝拼接滚动长截屏。</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>com.auranotch.notchisland.url</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>auranotch</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

ENTITLEMENTS="${AURA_ENTITLEMENTS:-$PROJECT_DIR/Resources/AuraNotch-Direct.entitlements}"
if [ -n "${AURA_SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="$AURA_SIGN_IDENTITY"
elif security find-identity -p codesigning 2>/dev/null | grep -q '"AuraNotch Local Dev"'; then
    SIGN_IDENTITY="AuraNotch Local Dev"
    echo "🔐 Using local code-signing identity: $SIGN_IDENTITY"
else
    SIGN_IDENTITY="-"
fi
SIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [[ "$SIGN_IDENTITY" == Developer\ ID* ]] || [ "${AURA_NOTARIZE:-0}" = "1" ]; then
    SIGN_ARGS+=(--options runtime --timestamp)
fi
if [ -f "$ENTITLEMENTS" ]; then
    SIGN_ARGS+=(--entitlements "$ENTITLEMENTS")
fi
codesign "${SIGN_ARGS[@]}" "$APP_BUNDLE"
codesign --verify --strict "$APP_BUNDLE"

echo "✅ Packaged native macOS bundle at: $APP_BUNDLE"
