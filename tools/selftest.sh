#!/bin/zsh
# Runs the in-app self-test against a fresh store in /tmp. Exit code 0 when every check passed.
set -u
# The working copy from ./build.sh; ship.sh sets APP_BUNDLE to the installed app.
app="${APP_BUNDLE:-$HOME/Library/Developer/Tagwerk/app/Mothership.app}/Contents/MacOS/Mothership"
# The person's saved window state stays: with ApplePersistenceIgnoreState the app does not read or touch it
# (no "reopen windows?" alert after a crashed run) and writes its own to a temporary folder.
# --selftest goes last: AppKit reads "-name value" pairs, so an argument after it would become
# its value and the next one a file to open, and the app would wait on that.
store=/tmp/Tagwerk-self.store
rm -f $store $store-shm $store-wal
# S-044: die Schein-Modelle der Seite Modelle liegen neben dem Store: Suchheim, Papierkorb-Ersatz, Zugriffs- und Systemordner,
# Suchordner und KIFinders Schein-Suchordner. Der Ordner ohne Zugriff (Ganzen Mac durchsuchen) und die gesperrten Proben
# (Festplattenvollzugriff, Apple Intelligence) bekommen ihre Rechte zuerst zurück, sonst kann rm sie nicht löschen.
home=$store-modelle-home
for dir in $home $home-Zugriff $home-System; do [[ -d $dir ]] && chmod -R u+rwX $dir 2>/dev/null; done
rm -rf $home $home-Papierkorb $home-Zugriff $home-System $store-suchordner.json $store-kifinder-suchordner.json && mkdir -p $home
# S-028: ein Schein-KI-Programm auf 127.0.0.1, damit der Weg über das Netz zu diesem Mac (aus der Sandbox) geprüft wird.
# Ein freier Anschluss; ohne Python (ohne Entwicklerwerkzeuge) fällt nur diese Prüfung weg, mit Hinweis.
probe=()
portdatei=$(mktemp -t tagwerk-programm)
if xcode-select -p >/dev/null 2>&1; then
  python3 "${0:A:h}/fake-ki-programm.py" "$portdatei" &
  programm=$!
  trap 'kill $programm 2>/dev/null; rm -f "$portdatei"' EXIT
  for i in {1..50}; do [[ -s "$portdatei" ]] && break; sleep 0.1; done
fi
if [[ -s "$portdatei" ]]; then
  probe=(APP_PROGRAMM_PROBE="http://127.0.0.1:$(cat "$portdatei")")
else
  echo "SKIP S-028 Schein-KI-Programm ließ sich nicht starten; der Weg übers Netz wird nicht geprüft"
fi
# S-032, S-054 bis S-058: zwei Schein-Postfächer (IMAP und SMTP) auf 127.0.0.1; sie lehnen alles ab, was die Stories nicht erlauben.
mailport=$(mktemp -t tagwerk-imap)
if xcode-select -p >/dev/null 2>&1; then
  python3 "${0:A:h}/fake-imap.py" "$mailport" &
  postfach=$!
  trap 'kill ${programm:-} $postfach 2>/dev/null; rm -rf "$portdatei" "$mailport" "$mailport.smtp"' EXIT
  for i in {1..50}; do [[ -s "$mailport" ]] && break; sleep 0.1; done
fi
# S-059: was der Schein-SMTP annimmt, liegt in "$mailport.smtp" (der Selbsttest liest es dort).
[[ -s "$mailport" ]] && probe+=(APP_MAIL_PROBE="$(cat "$mailport")" APP_MAIL_GESENDET="$mailport.smtp") || echo "SKIP S-032 Schein-Postfach ließ sich nicht starten"
# Fenstergröße und Spaltenbreiten der Person: vorher merken, danach zurücklegen, auch nach einem Absturz.
fenster=$(mktemp -t tagwerk-fenster)
python3 -I "${0:A:h}/fensterstand.py" merken "$fenster"
env APP_STORE=$store $probe "$app" -ApplePersistenceIgnoreState YES -AppleLanguages "(de)" -AppleLocale de_DE -NSQuitAlwaysKeepsWindows NO --selftest
rc=$?
python3 -I "${0:A:h}/fensterstand.py" zuruecklegen "$fenster"
rm -f "$fenster"
exit $rc
