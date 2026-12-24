#!/usr/bin/env zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"

VERSION="${AURA_VERSION:-1.2.2}"
export AURA_VERSION="$VERSION"
APP_BUNDLE="$PROJECT_DIR/build/AuraNotch.app"
DIST_DIR="$PROJECT_DIR/build/dist"
DMG_OUTPUT="$DIST_DIR/AuraNotch-v${VERSION}.dmg"
ZIP_OUTPUT="$DIST_DIR/AuraNotch-v${VERSION}-macOS.zip"

echo "=========================================="
echo "🐙 AuraNotch · GitHub Release 自动打包工具"
echo "=========================================="

# 1. 编译最新的原生 App
echo "🔨 正在编译 AuraNotch 生产环境版本..."
"$PROJECT_DIR/Scripts/build_app.sh"

# 2. 清理并创建发布目录
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# 3. 生成 GitHub Release 专用的 .zip 压缩包
echo "📦 正在打包 ZIP 归档..."
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_OUTPUT"

# 4. 生成标准 macOS 拖拽安装镜像 (.dmg)
echo "💿 正在创建 DMG 镜像安装包..."
DMG_STAGING="/tmp/AuraNotch_dmg_staging_$$"
trap 'rm -rf "$DMG_STAGING"' EXIT
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"

cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create -volname "AuraNotch · 流光岛" \
    -srcfolder "$DMG_STAGING" \
    -ov -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_OUTPUT"

# 5. 计算 SHA256 校验和
echo "🔐 计算 SHA-256 校验码..."
DMG_SHA=$(shasum -a 256 "$DMG_OUTPUT" | awk '{print $1}')
ZIP_SHA=$(shasum -a 256 "$ZIP_OUTPUT" | awk '{print $1}')

echo ""
echo "=========================================="
echo "🎉 打包完成！GitHub Release 发布文件已就绪："
echo "=========================================="
echo "💿 DMG 镜像: $DMG_OUTPUT ($(ls -lh "$DMG_OUTPUT" | awk '{print $5}'))"
echo "   SHA256: $DMG_SHA"
echo "📦 ZIP 压缩: $ZIP_OUTPUT ($(ls -lh "$ZIP_OUTPUT" | awk '{print $5}'))"
echo "   SHA256: $ZIP_SHA"
echo "=========================================="
echo "👉 您只需在 GitHub 仓库中点击 Releases -> Draft a new release，"
echo "   将上述 .dmg 和 .zip 文件直接拖拽上传即可发布！"
