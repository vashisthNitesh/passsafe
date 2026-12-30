#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

APP_NAME="PassSafe"
BUILD_DIR="$ROOT/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RESOURCES_DIR="$CONTENTS/Resources"
ICONSET_DIR="$ROOT/Resources/AppIcon.iconset"
ICNS_PATH="$ROOT/Resources/AppIcon.icns"

echo "1/4 Generating PassSafe app icon..."
swift scripts/generate_icon.swift "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"

echo "2/4 Building PassSafe (Release)..."
swift build -c release --product PassSafe

BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
echo "    Binary: $BIN_PATH"

echo "3/4 Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"
cp "$ICNS_PATH" "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>PassSafe</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.passsafe.macos</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PassSafe</string>
    <key>CFBundleDisplayName</key>
    <string>PassSafe</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSBiometricUsageDescription</key>
    <string>PassSafe uses Touch ID to quickly and securely unlock your encrypted password vault.</string>
    <key>NSHumanReadableCopyright</key>
    <string>PassSafe — Private Offline Password Vault</string>
</dict>
</plist>
EOF

echo "4/4 Ad-hoc code signing..."
STAGE_DIR="$(mktemp -d)"
STAGE_APP="$STAGE_DIR/$APP_NAME.app"
ditto --norsrc --noextattr "$APP_BUNDLE" "$STAGE_APP"
codesign --force --deep --sign - "$STAGE_APP"
codesign --verify --deep --strict "$STAGE_APP"

if [[ "${1:-}" == "--install" ]]; then
    echo "    Installing single copy to /Applications/$APP_NAME.app..."
    rm -rf "/Applications/$APP_NAME.app"
    mv "$STAGE_APP" "/Applications/$APP_NAME.app"
    rm -rf "$BUILD_DIR" "$STAGE_DIR"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/$APP_NAME.app"
    codesign --verify --deep --strict "/Applications/$APP_NAME.app"
    echo "Done! Installed /Applications/$APP_NAME.app (no duplicate build/ copy)"
else
    rm -rf "$APP_BUNDLE"
    mv "$STAGE_APP" "$APP_BUNDLE"
    rm -rf "$STAGE_DIR"
    codesign --verify --deep --strict "$APP_BUNDLE"
    echo "Done! Built $APP_BUNDLE"
fi
