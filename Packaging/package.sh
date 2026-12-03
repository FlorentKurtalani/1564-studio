#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
scratch="${STUDIO_BUILD_PATH:-.build}"
git_commit="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
swift build --scratch-path "$scratch" -c release --arch arm64
bin="$(swift build --scratch-path "$scratch" -c release --arch arm64 --show-bin-path)"
bundle=".build/package/1564 Studio.app"
icons_dir="$scratch/icons"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$icons_dir"
cp "$bin/StudioApp" "$bundle/Contents/MacOS/"
cp Packaging/Info.plist "$bundle/Contents/"
/usr/libexec/PlistBuddy -c "Delete :StudioGitCommit" "$bundle/Contents/Info.plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :StudioGitCommit string $git_commit" "$bundle/Contents/Info.plist"
cp brand/shakespeare_black_src.png "$bundle/Contents/Resources/Shakespeare.png"
cp brand/shakespeare_white_src.png "$bundle/Contents/Resources/ShakespeareDay.png"
swift brand/render_icon.swift brand/shakespeare_white_src.png brand/shakespeare_black_src.png \
    "$icons_dir/white_raw.icns" "$icons_dir/black.icns" "$icons_dir"
rm -rf "$icons_dir/AppIcon.iconset"
iconutil -c iconset "$icons_dir/white_raw.icns" -o "$icons_dir/AppIcon.iconset"
iconutil -c icns "$icons_dir/AppIcon.iconset" -o "$bundle/Contents/Resources/AppIcon.icns"
strip -x "$bundle/Contents/MacOS/StudioApp"
codesign --force --deep --sign - "$bundle"
codesign --verify --deep --strict "$bundle"
binary_sha256="$(shasum -a 256 "$bundle/Contents/MacOS/StudioApp" | awk '{print $1}')"
echo "Packaged 1564 Studio.app | StudioGitCommit=$git_commit | StudioApp SHA-256=$binary_sha256"
if [ "${STUDIO_SKIP_INSTALL:-0}" != "1" ]; then
    installed="/Applications/1564 Studio.app"
    rm -rf "$installed"
    ditto "$bundle" "$installed"
    codesign --verify --deep --strict "$installed"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$installed"
    qlmanage -r >/dev/null 2>&1 || true
    qlmanage -r cache >/dev/null 2>&1 || true
fi
