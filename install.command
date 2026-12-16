#!/bin/bash
# Compile LaunchWarden en Release (DMG dans dist/) puis l'installe dans /Applications et le lance.
cd "$(dirname "$0")"
./release.command
{
echo "=== install $(date) ==="
APP="${TMPDIR:-/tmp}/launchwarden-build/Release/LaunchWarden.app"
[ -d "$APP" ] || { echo "build introuvable"; exit 1; }
/usr/bin/killall LaunchWarden 2>/dev/null || true
for i in 1 2 3 4 5 6 7 8 9 10; do /usr/bin/pgrep -x LaunchWarden >/dev/null || break; sleep 0.5; done
rm -rf /Applications/LaunchWarden.app
ditto "$APP" /Applications/LaunchWarden.app
xattr -cr /Applications/LaunchWarden.app 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/LaunchWarden.app
/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" /Applications/LaunchWarden.app/Contents/Info.plist
open /Applications/LaunchWarden.app
echo "INSTALLED"
} >> install.log 2>&1
