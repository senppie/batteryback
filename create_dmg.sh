#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="BatteryBack"
SCHEME="BatteryBack"
CONFIGURATION="Release"
PROJECT_PATH="$PROJECT_DIR/BatteryBack.xcodeproj"
VOLUME_ICON="$PROJECT_DIR/packaging/VolumeIcon.icns"
BACKGROUND_IMAGE="$PROJECT_DIR/packaging/background.tiff"
BUILD_DIR="$PROJECT_DIR/build"
DERIVED_DATA_PATH="$BUILD_DIR/DerivedData"
STAGING_DIR="$BUILD_DIR/dmg-staging"

if [ ! -f "$VOLUME_ICON" ]; then
    echo "Error: Volume icon not found at $VOLUME_ICON" >&2
    exit 1
fi

if [ ! -f "$BACKGROUND_IMAGE" ]; then
    echo "Error: DMG background image not found at $BACKGROUND_IMAGE" >&2
    exit 1
fi

SETFILE="$(xcrun --find SetFile 2>/dev/null || true)"
if [ -z "$SETFILE" ]; then
    echo "Error: SetFile tool not found (install Xcode Command Line Tools)." >&2
    exit 1
fi

GETFILEINFO="$(xcrun --find GetFileInfo 2>/dev/null || true)"
if [ -z "$GETFILEINFO" ]; then
    echo "Error: GetFileInfo tool not found (install Xcode Command Line Tools)." >&2
    exit 1
fi

echo "==> Building $APP_NAME ($CONFIGURATION)..."
xcodebuild \
    -project "$PROJECT_PATH" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -derivedDataPath "$DERIVED_DATA_PATH" \
    clean build

APP_PATH="$DERIVED_DATA_PATH/Build/Products/$CONFIGURATION/$APP_NAME.app"
if [ ! -d "$APP_PATH" ]; then
    echo "Error: Built app not found at $APP_PATH" >&2
    exit 1
fi

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist" 2>/dev/null || echo "1.0")
DMG_NAME="${APP_NAME}-${VERSION}"
TEMP_DMG="$BUILD_DIR/${DMG_NAME}-temp.dmg"
FINAL_DMG="$BUILD_DIR/${DMG_NAME}.dmg"
VERIFY_MOUNT_DIR="$BUILD_DIR/dmg-verify-mount"
VOLUME_NAME="$APP_NAME"

echo "==> Preparing staging directory..."
rm -rf "$STAGING_DIR" "$TEMP_DMG" "$FINAL_DMG" "$VERIFY_MOUNT_DIR"
mkdir -p "$STAGING_DIR"

ditto "$APP_PATH" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"

echo "==> Creating temporary read-write disk image..."
hdiutil create \
    -srcfolder "$STAGING_DIR" \
    -volname "$VOLUME_NAME" \
    -fs HFS+ \
    -format UDRW \
    -size 50m \
    "$TEMP_DMG"

echo "==> Mounting temporary disk image to configure Finder layout and volume icon..."
ATTACH_OUTPUT=$(hdiutil attach -readwrite -noverify -noautoopen "$TEMP_DMG")
DEVICE=$(echo "$ATTACH_OUTPUT" | awk '/^\/dev\// { print $1; exit }')
MOUNT_DIR=$(echo "$ATTACH_OUTPUT" | awk -F '\t' '/\/Volumes\// { print $NF; exit }')

cleanup() {
    if [ -n "${MOUNT_DIR:-}" ] && [ -d "$MOUNT_DIR" ]; then
        hdiutil detach "${DEVICE:-$MOUNT_DIR}" -force >/dev/null 2>&1 || true
    fi
    if [ -d "$VERIFY_MOUNT_DIR" ]; then
        hdiutil detach "$VERIFY_MOUNT_DIR" -force >/dev/null 2>&1 || true
        rmdir "$VERIFY_MOUNT_DIR" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

if [ -z "$MOUNT_DIR" ] || [ ! -d "$MOUNT_DIR" ]; then
    echo "Error: Failed to mount temporary disk image at $TEMP_DMG" >&2
    exit 1
fi

mkdir -p "$MOUNT_DIR/.background"
cp "$BACKGROUND_IMAGE" "$MOUNT_DIR/.background/background.tiff"

osascript <<APPLESCRIPT || echo "Warning: Skipping Finder layout customization (osascript unavailable or denied)."
tell application "Finder"
    tell disk "$VOLUME_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set bounds of container window to {200, 120, 860, 548}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 128
        set text size of viewOptions to 13
        set background picture of viewOptions to file ".background:background.tiff"
        set position of item "$APP_NAME.app" of container window to {170, 190}
        set position of item "Applications" of container window to {490, 190}
        close
        open
        update without registering applications
        delay 2
    end tell
end tell
APPLESCRIPT

# Apply the custom volume icon after Finder's `update` command, because Finder
# on macOS 27 removes `.VolumeIcon.icns` and clears the custom-icon flag when
# updating a writable volume.
echo "==> Applying custom volume icon..."
cp "$VOLUME_ICON" "$MOUNT_DIR/.VolumeIcon.icns"
"$SETFILE" -a C "$MOUNT_DIR"

sync
hdiutil detach "$DEVICE"
MOUNT_DIR=""

echo "==> Compressing final DMG..."
hdiutil convert "$TEMP_DMG" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$FINAL_DMG"

rm -f "$TEMP_DMG"
rm -rf "$STAGING_DIR"

echo "==> Verifying DMG..."
hdiutil verify "$FINAL_DMG"

mkdir -p "$VERIFY_MOUNT_DIR"
hdiutil attach "$FINAL_DMG" -nobrowse -readonly -mountpoint "$VERIFY_MOUNT_DIR" >/dev/null
if [ ! -f "$VERIFY_MOUNT_DIR/.background/background.tiff" ]; then
    echo "Error: Final DMG is missing .background/background.tiff." >&2
    exit 1
fi
if [ ! -f "$VERIFY_MOUNT_DIR/.VolumeIcon.icns" ]; then
    echo "Error: Final DMG is missing .VolumeIcon.icns." >&2
    exit 1
fi
CUSTOM_ICON_FLAG="$("$GETFILEINFO" -aC "$VERIFY_MOUNT_DIR")"
if [ "$CUSTOM_ICON_FLAG" != "1" ]; then
    echo "Error: Final DMG volume does not have the custom icon flag set (got '$CUSTOM_ICON_FLAG')." >&2
    exit 1
fi
hdiutil detach "$VERIFY_MOUNT_DIR" >/dev/null
rmdir "$VERIFY_MOUNT_DIR"

echo "==> Done: $FINAL_DMG"
