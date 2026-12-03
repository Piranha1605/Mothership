#!/bin/zsh
# S-037: Texte der App für die Übersetzung einsammeln und prüfen.
#
#   tools/strings.sh          sammelt alle Texte aus dem Code in Localization/Localizable.xcstrings
#                             (neue kommen dazu, nicht mehr benutzte werden als „stale“ markiert)
#   tools/strings.sh --check  prüft, dass jeder benutzte Text eine englische Übersetzung hat (Exit 0 = gut)
#
# Gesammelt wird mit dem Swift-Compiler (-emit-localized-strings): Text("…"), Button("…"), .help("…"),
# String(localized: "…") und alle anderen Stellen, die einen LocalizedStringKey nehmen.
set -euo pipefail
here=${0:A:h:h}
katalog="$here/Localization/Localizable.xcstrings"
daten=$(mktemp -d)
trap 'rm -rf "$daten"' EXIT

swift build -c debug --package-path "$here" --scratch-path "$HOME/Library/Developer/Tagwerk/loc-build" \
  -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$daten" > /dev/null 2>&1 \
  || { echo "strings: build failed"; exit 1; }
# Der Selbsttest, die Klickprobe und die Bilder sprechen nie mit der Person: ihre Texte bleiben draußen.
for f in "$daten"/SelfTest*.stringsdata "$daten"/ClickProbe.stringsdata "$daten"/Snapshot.stringsdata "$daten"/TestDaten.stringsdata; do
  rm -f "$f"
done

if [[ " $* " == *" --check "* ]]; then
  pruef=$(mktemp -d)
  cp "$katalog" "$pruef/Localizable.xcstrings"
  xcrun xcstringstool sync "$pruef/Localizable.xcstrings" --stringsdata "$daten"/*.stringsdata
  python3 - "$pruef/Localizable.xcstrings" <<'EOF'
import json, sys
d = json.load(open(sys.argv[1]))
fehlt = []
for key, eintrag in d["strings"].items():
    if eintrag.get("extractionState") == "stale" or key.strip() == "" or eintrag.get("shouldTranslate") is False:
        continue
    en = eintrag.get("localizations", {}).get("en", {})
    if not (en.get("stringUnit", {}).get("value") or en.get("variations")):
        fehlt.append(key)
for k in fehlt[:40]:
    print("MISSING en:", k)
print(f"STRINGS {'PASS' if not fehlt else 'FAIL'} {len(d['strings'])} keys, {len(fehlt)} without English")
sys.exit(1 if fehlt else 0)
EOF
  rc=$?
  rm -rf "$pruef"
  exit $rc
fi

[[ -f "$katalog" ]] || { mkdir -p "${katalog:h}"; echo '{"sourceLanguage":"de","strings":{},"version":"1.0"}' > "$katalog"; }
xcrun xcstringstool sync "$katalog" --stringsdata "$daten"/*.stringsdata
python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print('strings:', len(d['strings']), 'keys')" "$katalog"
