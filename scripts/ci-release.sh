#!/bin/bash
# Compile LaunchWarden, produit le DMG et met à jour dist/, update.json et README.md.
# Ne publie rien si le numéro de build du projet n'est pas plus récent que celui d'update.json.
set -euo pipefail
cd "$(dirname "$0")/.."

PBX=LaunchWarden.xcodeproj/project.pbxproj
VERSION=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' "$PBX" | head -1)
BUILDNUM=$(sed -n 's/.*CURRENT_PROJECT_VERSION = \(.*\);/\1/p' "$PBX" | head -1)
PUBLISHED=$(python3 -c "import json; print(json.load(open('update.json'))['build'])")
OUT="${GITHUB_OUTPUT:-/dev/null}"
echo "version=$VERSION" >> "$OUT"

if [ "$BUILDNUM" -le "$PUBLISHED" ]; then
  echo "Build $BUILDNUM déjà publié (update.json: $PUBLISHED) : rien à faire."
  echo "released=false" >> "$OUT"
  exit 0
fi

TMP="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/launchwarden"
rm -rf "$TMP"
xcodebuild -project LaunchWarden.xcodeproj -target LaunchWarden -configuration Release \
  SYMROOT="$TMP/build" OBJROOT="$TMP/obj" \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= ARCHS=arm64 build | tail -20

APP="$TMP/build/Release/LaunchWarden.app"
BUILT=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
[ "$BUILT" = "$VERSION" ] || { echo "Version construite $BUILT ≠ $VERSION"; exit 1; }
codesign --verify --deep --strict "$APP"

STAGE="$TMP/stage"
mkdir -p "$STAGE"
ditto --norsrc --noextattr "$APP" "$STAGE/LaunchWarden.app"
ln -s /Applications "$STAGE/Applications"
cp packaging/readme-first-launch.txt "$STAGE/Read me - first launch.txt"

git rm -q --ignore-unmatch 'dist/*.dmg'
mkdir -p dist
DMG="dist/LaunchWarden-$VERSION.dmg"
hdiutil create -volname "LaunchWarden" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)

python3 - "$VERSION" "$BUILDNUM" "$SHA" <<'PY'
import json, re, sys
version, build, sha = sys.argv[1], int(sys.argv[2]), sys.argv[3]
notes = open("RELEASE_NOTES.md").read().strip()
json.dump({
    "version": version,
    "build": build,
    "url": f"https://github.com/blckdvc/LaunchWarden/raw/main/dist/LaunchWarden-{version}.dmg",
    "sha256": sha,
    "notes": notes,
}, open("update.json", "w"), ensure_ascii=False, indent=2)
open("update.json", "a").write("\n")

readme = open("README.md").read()
readme = re.sub(r"Download LaunchWarden [0-9.]+ \(DMG\)\]\([^)]*\)",
                f"Download LaunchWarden {version} (DMG)](https://github.com/blckdvc/LaunchWarden/releases/latest/download/LaunchWarden-{version}.dmg)",
                readme, count=1)
readme = re.sub(r"SHA-256: `[0-9a-f]{64}`", f"SHA-256: `{sha}`", readme, count=1)
summary = " ".join(l.lstrip("•-* ").strip() for l in notes.splitlines() if l.strip())
entry = f"- **{version}** — {summary}\n"
if f"- **{version}** —" not in readme:
    readme = readme.replace("## Changelog\n\n", "## Changelog\n\n" + entry, 1)
open("README.md", "w").write(readme)
PY

echo "dmg=$DMG" >> "$OUT"
echo "released=true" >> "$OUT"
echo "Publié : LaunchWarden $VERSION (build $BUILDNUM), SHA-256 $SHA"
