#!/bin/bash
# Pískoviště pro ruční zkoušení aplikace (scénáře 3–7 z docs/APP-SPEC.md).
# Založí dočasné HOME s projekty v různých stavech a spustí v něm aplikaci,
# takže se skutečných projektů v ~/Projects nic nedotkne.
#
#   bash tests/pisek.sh            založí pískoviště a spustí aplikaci
#   bash tests/pisek.sh --bez-app  jen založí pískoviště a vypíše cestu
#   bash tests/pisek.sh --github   navíc falešný GitHub na tomhle počítači: přihlášení
#                                  v aplikaci projde bez skutečného účtu i bez Klíčenky
#
# Pískoviště zůstane na disku, dokud ho sám nesmažeš (cesta se vypíše).

set -u
HERE="$(cd "$(dirname "$0")" && pwd -P)"
REPO="$(cd "$HERE/.." && pwd -P)"
S="$REPO/dormant"
APP="${DORMANT_APP:-$REPO/app/build/Build/Products/Debug/Dormant.app}"

T=$(mktemp -d "${TMPDIR:-/tmp}/dormant-pisek.XXXXXX"); T=$(cd "$T" && pwd -P)
export HOME="$T/home"
export GIT_CONFIG_NOSYSTEM=1
mkdir -p "$HOME/Projects" "$HOME/.dormant" "$T/gh"
git config --global user.email test@example.com
git config --global user.name Test
git config --global init.defaultBranch main

# Ollama použijeme, jen když opravdu běží — jinak se uspává bez shrnutí.
OLLAMA_URL="${OLLAMA_URL:-http://127.0.0.1:11434}"
if curl -fsS --max-time 2 "$OLLAMA_URL/api/tags" >/dev/null 2>&1; then
  printf '%s\n' "OLLAMA_URL=\"$OLLAMA_URL\"" 'AI_SUMMARY=1' 'NOTIFY=0' > "$HOME/.dormant/config"
  AI="ano ($OLLAMA_URL)"
else
  printf '%s\n' 'AI_SUMMARY=0' 'NOTIFY=0' > "$HOME/.dormant/config"
  AI="ne (Ollama neběží)"
fi

mk() {
  git init -q --bare "$T/gh/$1.git"
  git clone -q "$T/gh/$1.git" "$HOME/Projects/$1" 2>/dev/null
  ( cd "$HOME/Projects/$1" \
    && printf 'build/\nnode_modules/\n.env\n*.jks\n' > .gitignore \
    && echo '- [ ] dopsat testy pro platby' > TASKS.md \
    && echo '{"name":"ukazka"}' > package.json \
    && echo 'print(1)' > app.py \
    && git add -A && git commit -qm "Založení" && git push -q -u origin main 2>/dev/null )
}

stary() { # posune aktivitu o $2 dní do minulosti
  local d="$HOME/Projects/$1" e
  e=$(( $(date +%s) - $2 * 86400 ))
  ( cd "$d" && GIT_COMMITTER_DATE="$e +0000" GIT_AUTHOR_DATE="$e +0000" \
      git commit -q --allow-empty -m starsi && git push -q 2>/dev/null )
  find "$d" -exec touch -h -t "$(date -d "@$e" +%Y%m%d%H%M.%S 2>/dev/null \
      || date -r "$e" +%Y%m%d%H%M.%S)" {} + 2>/dev/null
}

echo "Zakládám pískoviště…"

# scénář 4: čistý projekt s .env a klíčem → plán musí klíče vypsat
mk klice
( cd "$HOME/Projects/klice" && echo 'TOKEN=tajne' > .env && echo 'podpis' > podpis.jks \
  && mkdir -p build && dd if=/dev/zero of=build/velky bs=1k count=400 2>/dev/null )
stary klice 40

# scénář 3: necommitnutá změna → „Nejde bezpečně uspat“
mk rozdelany
( cd "$HOME/Projects/rozdelany" && echo 'rozdelana zmena' >> app.py )
stary rozdelany 40

# scénář 5 a 7: projekt, který už spí a je v karanténě
mk uspany
( cd "$HOME/Projects/uspany" && echo 'KEY=1' > .env )
stary uspany 40
"$S" uspi uspany --ano >/dev/null 2>&1

# projekt, který se uspí brzy (sekce „Brzy uspím“) a jeden aktivní
mk brzy; stary brzy 28
mk aktivni

# příkaz „nainstalovaný“ v pískovišti, ať aplikace nenabízí instalaci (ta by sahala na launchd)
mkdir -p "$HOME/.local/bin" && ln -s "$S" "$HOME/.local/bin/dormant"

GH_INFO=""
if [ "${1:-}" = "--github" ]; then
  PORT=$(( 20000 + RANDOM % 20000 )); H="127.0.0.1:$PORT"
  export DORMANT_TEST=1 DORMANT_TEST_TOKEN_FILE="$T/tokeny.tsv" DORMANT_TEST_GITHUB="$H"
  mkdir -p "$T/gh/repos/ja"
  # G3: soukromy jde uspat, nepushnuty → Pushnout a uspat, zaloha → záložní větev,
  # tajemstvi → push se zastaví na falešném klíči AWS
  for p in soukromy nepushnuty zaloha tajemstvi; do
    mk $p; stary $p 40
    mv "$T/gh/$p.git" "$T/gh/repos/ja/$p.git"
    git -C "$HOME/Projects/$p" remote set-url origin "http://$H/ja/$p.git"
  done
  ( cd "$HOME/Projects/nepushnuty" && echo 'print(2)' >> app.py && git commit -qam "Nepushnutá práce" \
    && git tag v1.0 && git checkout -qb pokus && echo x > pokus.txt && git add pokus.txt \
    && git commit -qm "Pokus" && git checkout -q main )
  ( cd "$HOME/Projects/zaloha" && echo 'print(3)' >> app.py && echo 'nove' > novy_soubor.py )
  # G5: repa jen na GitHubu → sekce Na GitHubu → Stáhnout
  for p in jen-na-githubu firemni-web; do
    git init -q --bare "$T/gh/repos/ja/$p.git"
    git clone -q "$T/gh/repos/ja/$p.git" "$T/zal-$p" 2>/dev/null
    ( cd "$T/zal-$p" && echo "# $p" > README.md && git add -A && git commit -qm "Začátek" && git push -q origin HEAD 2>/dev/null )
    rm -rf "$T/zal-$p"
  done
  mv "$T/gh/repos/ja/firemni-web.git" "$T/gh/repos/spolek-firemni-web.git" 2>/dev/null
  mkdir -p "$T/gh/repos/spolek" && mv "$T/gh/repos/spolek-firemni-web.git" "$T/gh/repos/spolek/web.git"
  # G4: Můj nápad nemá remote → Vytvořit repo na GitHubu
  mk "Můj nápad"; stary "Můj nápad" 40; git -C "$HOME/Projects/Můj nápad" remote remove origin
  ( cd "$HOME/Projects/tajemstvi" && printf 'AWS = "AKIA%s"\n' QQQQQQQQQQQQQQQQ > nastaveni.py \
    && git add nastaveni.py && git commit -qm "Nastavení s klíčem" )
  cat > "$T/gh/stav.json" <<JSON
{"limit": false, "prihlaseni": "ghp_pisek",
 "tokeny": {"ghp_pisek": {"login": "ja", "orgs": ["spolek", "parta"],
   "repos": ["ja/soukromy", "ja/nepushnuty", "ja/zaloha", "ja/tajemstvi", "ja/jen-na-githubu", "spolek/web"]}},
 "archivovane": []}
JSON
  python3 "$HERE/fake_github.py" "$PORT" "$T/gh" > /dev/null 2>&1 &
  GH_INFO="
Falešný GitHub: http://$H (PID $!, ukončíš: kill $!)
  Přihlášení potvrdí otevření stránky z okna „Připojit GitHub“. Odvolaný token (scénář 8)
  napodobíš přepsáním ghp_pisek v $T/gh/stav.json. Projekty: soukromy, nepushnuty
  (Pushnout a uspat), zaloha (záložní větev), tajemstvi (push se zastaví),
  Můj nápad (bez remote → Vytvořit repo na GitHubu; organizace spolek a parta).
  Na GitHubu: ja/jen-na-githubu a spolek/web nejsou na disku → sekce Na GitHubu → Stáhnout.
  Co dorazilo na GitHub: git --git-dir=$T/gh/repos/ja/<projekt>.git log --all --oneline
"
fi

cat <<ZPRAVA

Pískoviště: $T
HOME:       $HOME
AI shrnutí: $AI

Projekty:
  klice      čistý, 40 dní nečinný, má .env a podpis.jks  → scénář 4 (Uspat teď)
  rozdelany  necommitnutá změna                            → scénář 3 (nejde uspat)
  uspany     už spí, v karanténě                           → scénář 5 (Probudit)
  brzy       28 dní nečinný                                → sekce „Brzy uspím“
  aktivni    dnes použitý                                  → sekce „Aktivní“

Další ruční zkoušky:
  scénář 6  smaž karanténu a probuď:
            rm -rf "$HOME/.dormant/karantena" && otevři menu → Probudit
  scénář 7  dej do uspané složky cizí soubor:
            echo cizi > "$HOME/Projects/uspany/cizi.txt" → Probudit musí hlásit chybu

$GH_INFO
V Terminálu se stejným HOME:
  HOME="$HOME" "$S" stav

Až budeš hotový:
  rm -rf "$T"

ZPRAVA

if [ "${1:-}" = "--bez-app" ]; then exit 0; fi
if [ ! -d "$APP" ]; then
  echo "Aplikace není sestavená. Spusť:"
  echo "  cd $REPO/app && xcodegen generate && xcodebuild -project Dormant.xcodeproj -scheme Dormant -configuration Debug -derivedDataPath build build"
  exit 1
fi
echo "Spouštím aplikaci v pískovišti (ikona složky s měsícem v liště)…"
HOME="$HOME" "$APP/Contents/MacOS/Dormant" &
echo "PID: $!  (ukončíš tlačítkem Ukončit v menu, nebo: kill $!)"
