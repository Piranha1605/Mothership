#!/bin/zsh
# Veröffentlicht den committeten Stand auf GitHub (Piranha1605/Mothership, öffentlich) und füllt das Wiki.
#
#   tools/github.sh "Nachricht"      Quelltext, README, Lizenz und Bilder aus github/ hochladen, Wiki abgleichen
#
# Ins Repo kommen nur: Sources, Tests, Icon, Localization, Testbilder, tools, Package.swift, build.sh, Info.plist.in,
# ARCHITECTURE.md und docs/CHANGELOG.md, dazu github/README.md, github/LICENSE und github/bilder (als docs/bilder).
# Interne Planungsnotizen (docs/ sonst, CLAUDE.md) bleiben auf dem Mac. Die öffentliche Geschichte ist eine eigene,
# ohne die lokalen Commits.
#
# Sperrliste: ~/Library/Developer/Tagwerk/github/sperrliste.txt (eine Regex je Zeile, liegt nur auf dem Mac). Kommt
# ein Muster im Inhalt vor, bricht das Skript vor dem Hochladen ab.
set -euo pipefail
cd "$(dirname "$0")/.."
nachricht=${1:?"Aufruf: tools/github.sh \"Nachricht\""}
repo=Piranha1605/Mothership
ablage=$HOME/Library/Developer/Tagwerk/github
sperrliste=$ablage/sperrliste.txt

if [[ -n "$(git status --porcelain -- github Sources Tests Icon Localization Testbilder tools Package.swift build.sh Info.plist.in ARCHITECTURE.md docs/CHANGELOG.md)" ]]; then
  echo "STOP: nicht committete Änderungen; erst committen, veröffentlicht wird nur der committete Stand" >&2; exit 2
fi

# GitHub-Kennung statt der privaten Mail-Adresse in den öffentlichen Commits.
login=$(gh api user -q .login); kennung=$(gh api user -q .id)
autor=(-c "user.name=$login" -c "user.email=$kennung+$login@users.noreply.github.com")

abgleichen() { # $1 Ziel-Ordner (Klon), $2 Adresse
  # Immer frisch klonen: so baut jeder Lauf auf dem Stand von GitHub auf.
  rm -rf "$1"
  git clone -q "$2" "$1" 2>/dev/null || { mkdir -p "$1"; git -C "$1" init -q -b main; git -C "$1" remote add origin "$2"; }
  find "$1" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
}

pruefen() { # $1 Ordner
  [[ -f "$sperrliste" ]] || { echo "STOP: Sperrliste fehlt: $sperrliste" >&2; exit 3; }
  local treffer
  treffer=$(grep -rIilE -f "$sperrliste" --exclude-dir=.git "$1" || true)
  if [[ -n "$treffer" ]]; then echo "STOP: Muster aus der Sperrliste gefunden in:" >&2; echo "$treffer" >&2; exit 4; fi
}

hochladen() { # $1 Ordner
  git -C "$1" add -A
  if ! git -C "$1" diff --cached --quiet; then
    git "${autor[@]}" -C "$1" commit -q -m "$nachricht" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
  fi
  git -C "$1" push -q -u origin HEAD || return 1
  echo "auf GitHub: $1"
}

# 1. Repo
code=$ablage/repo
abgleichen "$code" "https://github.com/$repo.git"
git archive HEAD Sources Tests Icon Localization Testbilder tools Package.swift build.sh Info.plist.in ARCHITECTURE.md \
  docs/CHANGELOG.md | tar -x -C "$code"
rm -rf "$ablage/github" "$ablage/quelle.tmp"
git archive HEAD github | tar -x -C "$ablage" && mv "$ablage/github" "$ablage/quelle.tmp"
cp "$ablage/quelle.tmp/README.md" "$ablage/quelle.tmp/LICENSE" "$code/"
cp "$ablage/quelle.tmp/gitignore" "$code/.gitignore"
mkdir -p "$code/docs/bilder" && cp "$ablage/quelle.tmp/bilder/"* "$code/docs/bilder/"
pruefen "$code"
hochladen "$code"

# 2. Wiki (GitHub legt es erst an, wenn die erste Seite im Browser gesichert wurde)
wiki=$ablage/wiki
abgleichen "$wiki" "https://github.com/$repo.wiki.git"
cp "$ablage/quelle.tmp/wiki/"*.md "$wiki/"
rm -rf "$ablage/quelle.tmp"
pruefen "$wiki"
hochladen "$wiki" || echo "Wiki nicht hochgeladen: im Browser unter $repo/wiki einmal die erste Seite sichern, dann erneut" >&2
