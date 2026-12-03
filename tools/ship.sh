#!/bin/zsh
# Ships a version: sets it, backs up the app's data, builds and installs the release, checks it.
# Usage: tools/ship.sh <version> [--replace]     for example: tools/ship.sh 1.0
# A running copy of the app is never replaced silently: without --replace the script stops with
# RUNNING (exit 3). Ask the person, then run again with --replace, which quits the app first.
set -euo pipefail
here=${0:A:h:h}
version=${1:?usage: tools/ship.sh <version> [--replace]}
replace=0; [[ ${2:-} == --replace ]] && replace=1
[[ $version =~ '^[0-9]+(\.[0-9]+){0,2}$' ]] || { echo "version must look like 1, 1.2 or 1.2.3"; exit 1; }
# S-042: the app is Mothership; Tagwerk is its old name (its data moves over on the first start).
name="Mothership"
alt="Tagwerk"

# 0. Is the person's copy running (Mothership, or the old Tagwerk)? Quit it only with their go.
for laufend in "$name" "$alt"; do
  pgrep -x "$laufend" >/dev/null 2>&1 || continue
  if (( ! replace )); then
    echo "RUNNING $laufend is open: ask the person, then run tools/ship.sh $version --replace"
    exit 3
  fi
  osascript -e "quit app \"$laufend\"" >/dev/null 2>&1 || true
  for i in {1..20}; do pgrep -x "$laufend" >/dev/null 2>&1 || break; sleep 0.5; done
  pgrep -x "$laufend" >/dev/null 2>&1 && { echo "RUNNING $laufend did not quit; ask the person to quit it"; exit 3; }
done

# 1. Version
plist="$here/Info.plist.in"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $version" "$plist"

# 2. Back up the person's data before anything replaces the app
# In der Sandbox liegen die Daten im Container der App (Notizen, Einstellungen); ohne Sandbox am alten Ort.
stempel=$(date +%Y-%m-%d-%H%M)
for data in "$HOME/Library/Application Support/$name" \
            "$HOME/Library/Application Support/$alt" \
            "$HOME/Library/Containers/com.tagwerk.mac/Data/Library/Application Support/$alt" \
            "$HOME/Library/Containers/com.tagwerk.mac/Data/Library/Preferences"; do
  [[ -d $data ]] || continue
  backup="$HOME/Library/Application Support/$name Backups/$stempel"
  [[ $data == *Containers* ]] && backup="$backup-sandbox"
  [[ $data == */Preferences ]] && backup="${backup%-sandbox}-sandbox-einstellungen"
  [[ $data == "$HOME/Library/Application Support/$alt" ]] && backup="$backup-tagwerk"
  mkdir -p "${backup:h}"
  cp -Rp "$data" "$backup"
  echo "backed up $data to $backup"
done

# 3. Release build, installed to ~/Applications (the only place that installs there)
APP_INSTALL_DIR="$HOME/Applications" "$here/build.sh"

# 4. Check after: the installed app's self-test without new crash reports
APP_BUNDLE="$HOME/Applications/$name.app" "$here/tools/crashcheck.sh" "$here/tools/selftest.sh"

installed=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$HOME/Applications/$name.app/Contents/Info.plist")
echo "shipped $name $installed to $HOME/Applications/$name.app"
