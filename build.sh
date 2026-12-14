#!/bin/bash
# 构建「新建文件」Finder 扩展并安装（可选打包 dmg）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
BUILD="$ROOT/build"
DIST="$ROOT/dist"

# 名称与版本号单一来源：src/AppInfo.swift
APP_NAME="$(grep -o 'static let name = "[^"]*"' "$ROOT/src/AppInfo.swift" | head -1 | sed 's/.*"\(.*\)"/\1/')"
VERSION="$(grep -o 'static let version = "[^"]*"' "$ROOT/src/AppInfo.swift" | head -1 | sed 's/.*"\(.*\)"/\1/')"
echo "==> 构建 $APP_NAME v$VERSION"
APP="$BUILD/$APP_NAME.app"
APPEX="$APP/Contents/PlugIns/NewTextFileFinder.appex"
APP_ID="$(grep -o 'static let bundleID = "[^"]*"' "$ROOT/src/AppInfo.swift" | head -1 | sed 's/.*"\(.*\)"/\1/')"
EXT_ID="$(grep -o 'static let extensionBundleID = "[^"]*"' "$ROOT/src/AppInfo.swift" | head -1 | sed 's/.*"\(.*\)"/\1/')"

rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APPEX/Contents/MacOS"

# 通用二进制：Apple Silicon + Intel 都能跑
ARCHS="${ARCHS:-arm64 x86_64}"
MIN_MACOS="${MIN_MACOS:-11.0}"

echo "==> 编译 Finder 扩展: ${ARCHS}"
EXT_SLICES=""
for arch in $ARCHS; do
  swiftc -O -parse-as-library -target "${arch}-apple-macos${MIN_MACOS}" \
    -module-name NewTextFileFinder \
    -framework Cocoa -framework FinderSync \
    -Xlinker -e -Xlinker _NSExtensionMain \
    "$ROOT/src/AppInfo.swift" "$ROOT/src/FileTypes.swift" "$ROOT/src/FinderSyncExtension.swift" \
    -o "$BUILD/appex-$arch"
  EXT_SLICES="$EXT_SLICES $BUILD/appex-$arch"
done
lipo -create -output "$APPEX/Contents/MacOS/NewTextFileFinder" $EXT_SLICES
rm -f $EXT_SLICES

echo "==> 编译宿主 App: ${ARCHS}"
APP_SLICES=""
for arch in $ARCHS; do
  swiftc -O -target "${arch}-apple-macos${MIN_MACOS}" -framework Cocoa \
    "$ROOT/src/AppInfo.swift" "$ROOT/src/FileTypes.swift" "$ROOT/src/main.swift" \
    -o "$BUILD/app-$arch"
  APP_SLICES="$APP_SLICES $BUILD/app-$arch"
done
lipo -create -output "$APP/Contents/MacOS/NewTextFile" $APP_SLICES
rm -f $APP_SLICES

echo "==> 生成图标"
rm -rf "$BUILD/AppIcon.iconset"
swift "$ROOT/tools/make-icon.swift" "$BUILD/AppIcon.iconset" >/dev/null
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APPEX/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>新建文本文件</string>
	<key>CFBundleExecutable</key>
	<string>NewTextFileFinder</string>
	<key>CFBundleIdentifier</key>
	<string>$EXT_ID</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>NewTextFileFinder</string>
	<key>CFBundlePackageType</key>
	<string>XPC!</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>${MIN_MACOS}</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSExtension</key>
	<dict>
		<key>NSExtensionAttributes</key>
		<dict/>
		<key>NSExtensionPointIdentifier</key>
		<string>com.apple.FinderSync</string>
		<key>NSExtensionPrincipalClass</key>
		<string>NewTextFileFinder.FinderSync</string>
	</dict>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>$APP_NAME</string>
	<key>CFBundleExecutable</key>
	<string>NewTextFile</string>
	<key>CFBundleIdentifier</key>
	<string>$APP_ID</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$APP_NAME</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>${MIN_MACOS}</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

echo "==> 签名（ad-hoc）"
codesign --force --sign - --identifier "$EXT_ID" --timestamp=none --entitlements "$ROOT/src/extension.entitlements" "$APPEX"
codesign --force --sign - --identifier "$APP_ID" --timestamp=none "$APP"
xattr -cr "$APP" || true

# 默认装到 /Applications（访达侧边栏「应用程序」指向这里）
# 想装到用户级目录：INSTALL_DIR="$HOME/Applications" ./build.sh
DEST_DIR="${INSTALL_DIR:-/Applications}"
if [ ! -w "$DEST_DIR" ]; then
  DEST_DIR="$HOME/Applications"
fi
mkdir -p "$DEST_DIR"
DEST="$DEST_DIR/$APP_NAME.app"

if [ "${SKIP_INSTALL:-0}" = "1" ]; then
  echo "==> 跳过安装（SKIP_INSTALL=1），仅构建 + 打包"
  PKG_SRC="$APP"
else
  echo "==> 安装到 $DEST"
  rm -rf "$DEST"
  ditto "$APP" "$DEST"

  echo "==> 注册扩展"
  open -g "$DEST" >/dev/null 2>&1 || true
  sleep 3
  pluginkit -a "$DEST/Contents/PlugIns/NewTextFileFinder.appex" || true
  pluginkit -e use -i "$EXT_ID" || true

  echo "==> 重启访达以加载扩展"
  killall Finder >/dev/null 2>&1 || true

  echo "==> 结果"
  pluginkit -m -i "$EXT_ID" || true
  echo "done: $DEST"
  PKG_SRC="$DEST"
fi

if [ "${MAKE_DMG:-0}" = "1" ]; then
  echo "==> 打包 dmg"
  rm -rf "$DIST/staging"
  mkdir -p "$DIST/staging"
  ditto "$PKG_SRC" "$DIST/staging/$APP_NAME.app"
  ln -s /Applications "$DIST/staging/Applications"
  # 通用包（多架构）不加后缀；只编单架构时才标注架构，避免 Intel 用户装错
  if [ "$(echo $ARCHS | wc -w | tr -d ' ')" -gt 1 ]; then
    DMG="$DIST/$APP_NAME-$VERSION.dmg"
  else
    DMG="$DIST/$APP_NAME-$VERSION-$ARCHS.dmg"
  fi
  rm -f "$DMG"
  hdiutil create -quiet -volname "$APP_NAME $VERSION" -srcfolder "$DIST/staging" \
    -fs HFS+ -format UDZO -ov "$DMG"
  rm -rf "$DIST/staging"
  echo "dmg: $DMG"
fi
