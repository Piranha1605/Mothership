#!/bin/zsh
# Builds Mothership (the project folder and the package are still called Tagwerk) into the working copy
# ~/Library/Developer/Tagwerk/app/Mothership.app, which the self-test, snapshots and click probe run.
# The person's ~/Applications/Mothership.app
# is never touched here: only tools/ship.sh installs there (APP_INSTALL_DIR=~/Applications).
# Build products live in ~/Library/Developer/Tagwerk, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build of the working copy
#        ./build.sh --debug    debug build of the working copy
set -euo pipefail
here=${0:A:h}
name="Tagwerk"
# S-042: what the person sees and the bundle the build makes.
appname="Mothership"
scratch="${APP_SCRATCH:-$HOME/Library/Developer/$name/build}"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# S-042: a fixed own signature, so macOS keeps Full Disk Access and Calendar access across updates
# ("Mothership Signatur", or the one KIFinder made, "KIFinder Signatur"); else Apple Development; else ad hoc.
identity="${SIGN_IDENTITY:-}"
for wanted in "Mothership Signatur" "KIFinder Signatur"; do
  [[ -n "$identity" ]] && break
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o "\"$wanted\"" | tr -d '"' || true)
done
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
[[ -n "$identity" ]] || identity=-

build_log=$(mktemp)
build_ok=1
swift build -c "$config" --package-path "$here" --scratch-path "$scratch" > "$build_log" 2>&1 || build_ok=0
grep -E "error|warning|Build complete" "$build_log" | grep -v "^\[" || true
rm -f "$build_log"
[[ "$build_ok" == 1 ]] || { echo "build failed"; exit 1; }
bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error" | head -20
  exit 1
fi

app="${APP_INSTALL_DIR:-$HOME/Library/Developer/$name/app}/$appname.app"
mkdir -p "${app:h}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$appname"
sed -e "s/__BUILD__/$(date +%Y%m%d%H%M)/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# Deutsch und Englisch (S-037): macOS wählt nach der Sprache des Mac; die eigenen Texte kommen aus
# Localization/Localizable.xcstrings, die Menüs von macOS selbst über die leeren .lproj-Ordner.
mkdir -p "$app/Contents/Resources/de.lproj" "$app/Contents/Resources/en.lproj"
if [[ -f "$here/Localization/Localizable.xcstrings" ]]; then
  xcrun xcstringstool compile "$here/Localization/Localizable.xcstrings" --output-directory "$app/Contents/Resources" > /dev/null \
    || { echo "build failed: Localizable.xcstrings"; exit 1; }
fi
# S-086: der Name im Dienste-Menü auf Englisch (macOS liest ihn aus ServicesMenu.strings).
# S-095: die Fragen von macOS nach Schreibtisch, Dokumente, Downloads und Laufwerken auf Englisch (InfoPlist.strings).
for sprache in de en; do
  for datei in ServicesMenu.strings InfoPlist.strings; do
    if [[ -f "$here/Localization/$sprache.lproj/$datei" ]]; then
      cp -X "$here/Localization/$sprache.lproj/$datei" "$app/Contents/Resources/$sprache.lproj/"
    fi
  done
done
# Feintuning 22: echte Bilder der App für die Aufgabe „Webseite bauen“ im Testcenter.
if [[ -d "$here/Testbilder" ]]; then
  mkdir -p "$app/Contents/Resources/Testbilder"
  cp -X "$here/Testbilder/"*.jpg "$app/Contents/Resources/Testbilder/"
fi
# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
xattr -cr "$app"
# S-042: no App Sandbox any more (the page Models looks into other programs' folders), so no entitlements.
codesign --force --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
echo "built $app (signed: ${identity}, no sandbox)"
