#!/bin/bash
# Compile LaunchWarden en Release et produit dist/LaunchWarden-<version>.dmg
cd "$(dirname "$0")"
LOG="$PWD/release.log"
{
set -euo pipefail
echo "=== $(date) ==="
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
BUILD="${TMPDIR:-/tmp}/launchwarden-build"
rm -rf "$BUILD"
xcodebuild -project LaunchWarden.xcodeproj -target LaunchWarden -configuration Release \
  SYMROOT="$BUILD" OBJROOT="$BUILD/obj" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ARCHS=arm64 build | tail -25
APP="$BUILD/Release/LaunchWarden.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
codesign -dv "$APP" 2>&1 | head -5
mkdir -p dist "$BUILD/stage"
ditto --norsrc --noextattr "$APP" "$BUILD"/stage/LaunchWarden.app
ln -s /Applications "$BUILD"/stage/Applications
cp packaging/readme-first-launch.txt "$BUILD/stage/Read me - first launch.txt"
xattr -cr "$BUILD/stage/LaunchWarden.app" || true
DMG="dist/LaunchWarden-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "LaunchWarden" -srcfolder "$BUILD/stage" -ov -format UDZO "$DMG"
rm -rf "$BUILD/stage"
shasum -a 256 "$DMG"
echo "OK $DMG"
} > "$LOG" 2>&1
echo "EXIT=$?" >> "$LOG"
