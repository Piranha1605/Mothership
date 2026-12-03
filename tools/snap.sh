#!/bin/zsh
# Snapshots of every page in light and dark, with seed data, on a fresh test store.
# Usage: tools/snap.sh            all pages
#        APP_SNAPSHOT_PAGES=all,settings tools/snap.sh
#        tools/snap.sh -AppleShowScrollBars Always     see the scroll bars as people with a mouse see them
#        APP_SNAPSHOT_ACTIVE=1 tools/snap.sh           active-window look for the final review (takes focus)
# Without APP_SNAPSHOT_ACTIVE the run stays in the background and windows show their inactive look.
set -u
# The working copy from ./build.sh; ship.sh sets APP_BUNDLE to the installed app.
app="${APP_BUNDLE:-$HOME/Library/Developer/Tagwerk/app/Mothership.app}/Contents/MacOS/Mothership"
store=/tmp/Tagwerk-test.store
shots=/tmp/Tagwerk-shots
# The person's saved window state stays: with ApplePersistenceIgnoreState the app does not read or touch it
# (no "reopen windows?" alert after a crashed run) and writes its own to a temporary folder.
# Seed data only fills an empty store, so start from nothing.
rm -f $store $store-shm $store-wal
rm -rf $shots
# S-044: die Schein-Modelle der Seite Modelle liegen neben dem Store: Suchheim, Papierkorb-Ersatz, Zugriffs- und Systemordner,
# Suchordner und KIFinders Schein-Suchordner. Der Ordner ohne Zugriff (Ganzen Mac durchsuchen) und die gesperrten Proben
# (Festplattenvollzugriff, Apple Intelligence) bekommen ihre Rechte zuerst zurück, sonst kann rm sie nicht löschen.
home=$store-modelle-home
for dir in $home $home-Zugriff $home-System; do [[ -d $dir ]] && chmod -R u+rwX $dir 2>/dev/null; done
rm -rf $home $home-Papierkorb $home-Zugriff $home-System $store-suchordner.json $store-kifinder-suchordner.json && mkdir -p $home
# S-054 bis S-058: zwei Schein-Postfächer (Gmail- und IONOS-artig, IMAP und SMTP) auf 127.0.0.1 für die Seite E-Mail.
# Ohne Python fehlen nur die Postfächer; die Seite zeigt dann „Richte ein Postfach ein“.
mailport=$(mktemp -t tagwerk-imap)
mailprobe=()
if xcode-select -p >/dev/null 2>&1; then
  python3 "${0:A:h}/fake-imap.py" "$mailport" &
  postfach=$!
  trap 'kill $postfach 2>/dev/null; rm -rf "$mailport" "$mailport.smtp"' EXIT
  for i in {1..50}; do [[ -s "$mailport" ]] && break; sleep 0.1; done
fi
[[ -s "$mailport" ]] && mailprobe=(APP_MAIL_PROBE="$(cat "$mailport")") || echo "SKIP Schein-Postfächer ließen sich nicht starten"
# Fenstergröße und Spaltenbreiten der Person: vorher merken, danach zurücklegen, auch nach einem Absturz.
fenster=$(mktemp -t tagwerk-fenster)
python3 -I "${0:A:h}/fensterstand.py" merken "$fenster"
env $mailprobe APP_WALK_PAUSE_MS=150 APP_STORE=$store APP_SNAPSHOT=$shots "$app" -ApplePersistenceIgnoreState YES -NSQuitAlwaysKeepsWindows NO "$@"
rc=$?
python3 -I "${0:A:h}/fensterstand.py" zuruecklegen "$fenster"
rm -f "$fenster"
exit $rc
