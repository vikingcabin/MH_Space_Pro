#!/bin/zsh
set -euo pipefail

ROOT="${0:A:h}"
APP="$ROOT/build/MH Space Pro.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# 必须显式指定部署目标：不指定时 swiftc 会用工具链自带的默认值，
# 那个默认值是不存在的 macOS 大版本号，写进二进制与 Info.plist 会变成错误信息。
DEPLOY_TARGET="arm64-apple-macosx26.0"
swiftc -O -target "$DEPLOY_TARGET" -framework SystemConfiguration \
    -framework AVFoundation -framework PDFKit -framework ImageIO -framework UniformTypeIdentifiers \
    "$ROOT"/Sources/*.swift -o "$APP/Contents/MacOS/MH Space Pro"
cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Assets/MH Space Pro.icns" "$APP/Contents/Resources/MH Space Pro.icns"
cp "$ROOT/Resources/7zz" "$APP/Contents/Resources/7zz"
chmod +x "$APP/Contents/Resources/7zz"
# LGPL 义务：随包分发 7-Zip 与 unRAR 许可文本，关于窗内嵌弹窗读取
cp "$ROOT/Vendor/7zip/LICENSE.txt" "$APP/Contents/Resources/7zip-LICENSE.txt"
cp "$ROOT/Vendor/7zip/unRarLicense.txt" "$APP/Contents/Resources/unRar-License.txt"
mkdir -p "$APP/Contents/Resources/sevenzip"
cp "$ROOT"/Assets/sevenzip/*.png "$APP/Contents/Resources/sevenzip/"
cp "$ROOT"/Assets/sevenzip/*.ico "$APP/Contents/Resources/sevenzip/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 7-Zip 弹窗的独立 Dock 图标助手：独立进程才能在 Dock 中单独出现一个 7-Zip 图标
HELPER_SRC="$ROOT/Helper/SevenZipDock"
HELPER="$APP/Contents/Resources/SevenZipDock.app"
mkdir -p "$HELPER/Contents/MacOS" "$HELPER/Contents/Resources"
swiftc -O -target "$DEPLOY_TARGET" "$HELPER_SRC/main.swift" -o "$HELPER/Contents/MacOS/SevenZipDock"
# 必须保证助手可执行，否则 NSWorkspace.open 会报“应用程序 SevenZipDock 无法打开”
chmod +x "$HELPER/Contents/MacOS/SevenZipDock"
cp "$HELPER_SRC/Info.plist" "$HELPER/Contents/Info.plist"
cp "$ROOT/Assets/icon-square.png" "$HELPER/Contents/Resources/SevenZipDock.png"
printf 'APPL????' > "$HELPER/Contents/PkgInfo"

# 分别签名，避免 --deep 把 .cstemp 临时文件封进清单导致 "sealed resource is missing"
rm -rf "$HELPER/Contents/_CodeSignature" "$APP/Contents/_CodeSignature"
rm -f "$APP/Contents/MacOS/MH Space Pro.cstemp" "$HELPER/Contents/MacOS/SevenZipDock.cstemp"
codesign --force --sign - "$HELPER" >/dev/null 2>&1 || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

# 重新构建后刷新 LaunchServices 记录并 touch 包体，
# 否则 Finder / Dock 可能继续用旧的图标缓存（表现为 App 显示成空白通用图标）。
touch "$APP"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$LSREGISTER" ] && "$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true

echo "$APP"
