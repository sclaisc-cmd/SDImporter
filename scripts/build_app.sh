#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="SDImporter"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
MODULE_CACHE="${TMPDIR:-/tmp}/sdimporter-swift-module-cache"

echo "Building $APP_NAME (arm64, macOS 13+)..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$MODULE_CACHE"

CORE_SOURCES=(
    "$ROOT_DIR"/Sources/SDImporterCore/Models/*.swift
    "$ROOT_DIR"/Sources/SDImporterCore/Services/*.swift
)
APP_SOURCES=(
    "$ROOT_DIR"/Sources/SDImporterApp/*.swift
    "$ROOT_DIR"/Sources/SDImporterApp/Services/*.swift
    "$ROOT_DIR"/Sources/SDImporterApp/ViewModels/*.swift
    "$ROOT_DIR"/Sources/SDImporterApp/Views/*.swift
)

# 1. Build SDImporterCore module + object library
swiftc -O -parse-as-library \
    -target arm64-apple-macos13.0 \
    -sdk "$SDK_PATH" \
    -module-cache-path "$MODULE_CACHE" \
    -module-name SDImporterCore \
    -emit-module \
    -emit-library \
    -o "$BUILD_DIR/libSDImporterCore.dylib" \
    -emit-module-path "$BUILD_DIR/SDImporterCore.swiftmodule" \
    -Xlinker -install_name -Xlinker "@rpath/libSDImporterCore.dylib" \
    "${CORE_SOURCES[@]}"

mkdir -p "$CONTENTS_DIR/Frameworks"
cp "$BUILD_DIR/libSDImporterCore.dylib" "$CONTENTS_DIR/Frameworks/libSDImporterCore.dylib"

# 2. Build SDImporterApp executable linking SDImporterCore
swiftc -O -parse-as-library \
    -target arm64-apple-macos13.0 \
    -sdk "$SDK_PATH" \
    -module-cache-path "$MODULE_CACHE" \
    -I "$BUILD_DIR" \
    -L "$BUILD_DIR" \
    -lSDImporterCore \
    -Xlinker -rpath -Xlinker "@executable_path/../Frameworks" \
    -o "$MACOS_DIR/$APP_NAME" \
    "${APP_SOURCES[@]}"

chmod +x "$MACOS_DIR/$APP_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
fi

cat > "$CONTENTS_DIR/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh-HK</string>
    <key>CFBundleExecutable</key>
    <string>SDImporter</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.sdimporter</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>SDImporter</string>
    <key>CFBundleDisplayName</key>
    <string>SDImporter</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

# Ad-hoc sign so Gatekeeper / macOS runs it smoothly locally.
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Done! App bundle created at: $APP_BUNDLE"
