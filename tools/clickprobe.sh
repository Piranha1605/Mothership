#!/bin/zsh
# Selects every sidebar row and every item row through the list controls, the way a click does, on a fresh /tmp store with sample data.
# Runs in the background (no focus taken). Exit code 0 when every click did what it should.
# Run it inside the crash watch: tools/crashcheck.sh tools/clickprobe.sh
set -u
# The working copy from ./build.sh; ship.sh sets APP_BUNDLE to the installed app.
app="${APP_BUNDLE:-$HOME/Library/Developer/Tagwerk/app/Mothership.app}/Contents/MacOS/Mothership"
# The person's saved window state stays: with ApplePersistenceIgnoreState the app does not read or touch it
# (no "reopen windows?" alert after a crashed run) and writes its own to a temporary folder.
store=/tmp/Tagwerk-click.store
rm -f $store $store-shm $store-wal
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
env $mailprobe APP_WALK_PAUSE_MS=40 APP_STORE=$store APP_CLICKPROBE=1 "$app" -ApplePersistenceIgnoreState YES -AppleLanguages "(de)" -AppleLocale de_DE -NSQuitAlwaysKeepsWindows NO
rc=$?
python3 -I "${0:A:h}/fensterstand.py" zuruecklegen "$fenster"
rm -f "$fenster"
exit $rc
