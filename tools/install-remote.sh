#!/bin/zsh
# Die installierte Mothership (~/Applications/Mothership.app, von tools/ship.sh geprüft) auf einen anderen Mac bringen.
#
#   tools/install-remote.sh <ssh-host>            installiert, wenn Mothership dort nicht läuft (sonst Exit 3: RUNNING)
#   tools/install-remote.sh <ssh-host> --replace  beendet eine laufende Mothership dort vorher (nur nach dem Okay der Person)
#
# <ssh-host> ist eine Verbindung aus ~/.ssh/config mit Schlüssel (nie ein Passwort). Vor dem Ersetzen werden die Daten
# dort gesichert (~/Library/Application Support/Mothership Backups/<Zeit>), danach Version, Chip und Signatur geprüft.
set -euo pipefail
host=${1:?"Aufruf: tools/install-remote.sh <ssh-host> [--replace]"}
ersetzen=${2:-}
app="$HOME/Applications/Mothership.app"
[[ -d "$app" ]] || { echo "Keine installierte Mothership unter $app: zuerst tools/ship.sh <version>"; exit 1; }
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
codesign --verify --deep --strict "$app"
ssh_=(ssh -o BatchMode=yes -o ConnectTimeout=8 "$host")

# Läuft Mothership dort? Dann nur mit --replace, und sauber beenden (wie beim Beenden über das Menü).
if "${ssh_[@]}" 'pgrep -f "Mothership.app/Contents/MacOS/Mothership" >/dev/null'; then
  if [[ "$ersetzen" != "--replace" ]]; then
    echo "RUNNING Mothership ist auf $host offen: die Person fragen, dann tools/install-remote.sh $host --replace"
    exit 3
  fi
  "${ssh_[@]}" 'osascript -e "tell application id \"com.mothership.mac\" to quit" >/dev/null 2>&1 || true
    for i in $(seq 1 40); do pgrep -f "Mothership.app/Contents/MacOS/Mothership" >/dev/null || exit 0; sleep 0.5; done
    echo "Mothership auf diesem Mac ließ sich nicht beenden"; exit 4'
fi

# Daten dort sichern, bevor etwas ersetzt wird.
"${ssh_[@]}" 'daten="$HOME/Library/Application Support/Mothership"
  if [ -d "$daten" ]; then
    ziel="$HOME/Library/Application Support/Mothership Backups/$(date +%Y-%m-%d_%H%M%S)"
    mkdir -p "$ziel" && ditto "$daten" "$ziel/Mothership" && echo "Daten gesichert: $ziel"
  fi'

# Die App als Archiv hinüber und an ihren Platz; erst ganz entpackt, dann getauscht (nie eine halbe App).
ditto -c -k --sequesterRsrc --keepParent "$app" - | "${ssh_[@]}" 'set -e
  neu=$(mktemp -d /tmp/mothership-neu.XXXXXX)
  ditto -x -k - "$neu"
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/Mothership.app.alt"
  [ -d "$HOME/Applications/Mothership.app" ] && mv "$HOME/Applications/Mothership.app" "$HOME/Applications/Mothership.app.alt"
  mv "$neu/Mothership.app" "$HOME/Applications/Mothership.app"
  rm -rf "$neu" "$HOME/Applications/Mothership.app.alt"'

# Prüfen: Version, Chip, Signatur.
"${ssh_[@]}" "set -e
  a=\"\$HOME/Applications/Mothership.app\"
  v=\$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \"\$a/Contents/Info.plist\")
  [ \"\$v\" = \"$version\" ] || { echo \"falsche Version: \$v\"; exit 5; }
  codesign --verify --deep --strict \"\$a\"
  echo \"Chip: \$(uname -m), macOS \$(sw_vers -productVersion)\""
echo "installed Mothership $version on $host"
