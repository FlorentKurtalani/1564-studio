#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

APP_NAME="1564 Studio"
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Packaging/Info.plist)"
ARCH="arm64"
VOL_NAME="${APP_NAME} ${VERSION}"
DMG_NAME="1564-Studio-${VERSION}-macOS-${ARCH}.dmg"
DIST_DIR="${STUDIO_DIST_DIR:-dist}"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"
SHA_PATH="${DMG_PATH}.sha256"

if [ -n "${STUDIO_APP_PATH:-}" ]; then
    APP_BUNDLE="$STUDIO_APP_PATH"
else
    APP_BUNDLE=".build/package/${APP_NAME}.app"
    rm -rf "$APP_BUNDLE"
    STUDIO_SKIP_INSTALL="${STUDIO_SKIP_INSTALL:-1}" \
    STUDIO_BUILD_PATH="${STUDIO_BUILD_PATH:-/private/tmp/1564-release}" \
        ./Packaging/package.sh
fi

if [ ! -d "$APP_BUNDLE" ]; then
    echo "Error: App bundle not found at $APP_BUNDLE" >&2
    exit 1
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/1564-dmg-stage.XXXXXX")"
MOUNT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/1564-dmg-mount.XXXXXX")"
MOUNTED=0

cleanup() {
    if [ "$MOUNTED" -eq 1 ]; then
        hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || hdiutil detach -force "$MOUNT_DIR" -quiet >/dev/null 2>&1 || true
    fi
    rm -rf "$STAGE_DIR" "$MOUNT_DIR"
}
trap cleanup EXIT

echo "Staging ${APP_NAME} ${VERSION}..."
ditto "$APP_BUNDLE" "$STAGE_DIR/${APP_NAME}.app"
codesign --verify --deep --strict "$STAGE_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGE_DIR/Applications"

verify_privacy_hygiene() {
    local target_app="$1"
    local label="$2"
    local bin_path="$target_app/Contents/MacOS/StudioApp"
    local users_prefix
    users_prefix="$(printf '/%s/' 'Users')"
    local forbidden_regex="${users_prefix}|Vibe-coded|Antigravity|Codex"

    if nm -ap "$bin_path" 2>/dev/null | grep -q "$users_prefix"; then
        echo "Error: Privacy gate failed — local user STABS path found in ${label} binary" >&2
        exit 1
    fi
    if strings -a "$bin_path" | grep -qiE "$forbidden_regex"; then
        echo "Error: Privacy gate failed — forbidden string found in ${label} binary:" >&2
        strings -a "$bin_path" | grep -iE "$forbidden_regex" | head -n 10 >&2
        exit 1
    fi
    if grep -rqiE --binary-files=without-match "$forbidden_regex" "$target_app/Contents/Info.plist" "$target_app/Contents/Resources" 2>/dev/null; then
        echo "Error: Privacy gate failed — forbidden string found in ${label} bundle resources" >&2
        exit 1
    fi
}

verify_privacy_hygiene "$STAGE_DIR/${APP_NAME}.app" "staged app"

mkdir -p "$DIST_DIR"
rm -f "$DMG_PATH" "$SHA_PATH"

echo "Creating compressed UDZO disk image: ${DMG_PATH}..."
hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

echo "Generating SHA-256 checksum: ${SHA_PATH}..."
(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME") > "$SHA_PATH"

echo "Verifying ${DMG_PATH}..."
(cd "$DIST_DIR" && shasum -a 256 -c "$(basename "$SHA_PATH")")
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT_DIR" "$DMG_PATH" >/dev/null
MOUNTED=1

if [ ! -d "$MOUNT_DIR/${APP_NAME}.app" ]; then
    echo "Error: Mounted DMG is missing ${APP_NAME}.app" >&2
    exit 1
fi

if [ ! -L "$MOUNT_DIR/Applications" ] || [ "$(readlink "$MOUNT_DIR/Applications")" != "/Applications" ]; then
    echo "Error: Mounted DMG is missing valid Applications symlink" >&2
    exit 1
fi

codesign --verify --deep --strict "$MOUNT_DIR/${APP_NAME}.app"
verify_privacy_hygiene "$MOUNT_DIR/${APP_NAME}.app" "mounted DMG app"

hdiutil detach "$MOUNT_DIR" -quiet
MOUNTED=0

DMG_SIZE="$(du -h "$DMG_PATH" | awk '{print $1}')"
echo "Verified DMG: ${DMG_PATH} (${DMG_SIZE})"
cat "$SHA_PATH"
