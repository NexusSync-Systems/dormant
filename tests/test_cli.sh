#!/bin/bash
# Testy příkazu dormant. Běží na macOS (bash 3.2, BSD nástroje) i Linuxu.
# Vše probíhá v dočasné složce s vlastním HOME a lokálními „GitHub“ repozitáři;
# skutečné projekty ani ~/.dormant se nedotknou.
#
#   bash tests/test_cli.sh          spustí vše
#   KEEP=1 bash tests/test_cli.sh   nechá dočasnou složku pro prohlídku

set -u
HERE="$(cd "$(dirname "$0")" && pwd -P)"
S="$HERE/../dormant"
T=$(mktemp -d "${TMPDIR:-/tmp}/dormant-test.XXXXXX")
T=$(cd "$T" && pwd -P)
PORT=$(( 20000 + RANDOM % 20000 ))
FAKE_PID=""

cleanup() {
  [ -n "$FAKE_PID" ] && kill "$FAKE_PID" 2>/dev/null
  if [ "${KEEP:-0}" = 1 ]; then echo "Dočasná složka: $T"; return; fi
  case "$T" in */dormant-test.*) rm -rf "$T";; esac
}
trap cleanup EXIT

export HOME="$T/home"
export GIT_CONFIG_NOSYSTEM=1
# Testy kontrolují české hlášky; jazyk se proto nesmí řídit nastavením Macu.
export DORMANT_LANG=cs
mkdir -p "$HOME/Projects" "$HOME/Vault" "$T/gh"
git config --global user.email test@example.com
git config --global user.name Test
git config --global init.defaultBranch main
git config --global advice.detachedHead false

PASS=0; FAIL=0; FAILED=""
ok()   { PASS=$((PASS + 1)); printf '  ✓ %s\n' "$1"; }
bad()  { FAIL=$((FAIL + 1)); FAILED="$FAILED\n  - $1"; printf '  ✗ %s\n' "$1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }
section() { printf '\n== %s\n' "$1"; }

# --- přenosné práce s časem (GNU i BSD) ---
now() { date +%s; }
ts_touch() { date -d "@$1" +%Y%m%d%H%M.%S 2>/dev/null || date -r "$1" +%Y%m%d%H%M.%S; }

# Založí projekt s „GitHubem“ (bare repo) a prvním commitem.
mk() {
  git init -q --bare "$T/gh/$1.git"
  git clone -q "$T/gh/$1.git" "$HOME/Projects/$1" 2>/dev/null
  ( cd "$HOME/Projects/$1" && printf 'build/\nnode_modules/\n.env\n*.jks\nkey.properties\nsecrets/\ndata/\n' > .gitignore \
    && echo "- [ ] dopsat testy" > TASKS.md && echo 'print(1)' > app.py \
    && git add -A && git commit -qm "Založení" && git push -q -u origin main 2>/dev/null )
}

# Posune veškerou aktivitu projektu o $2 dní do minulosti.
age() {
  local d="$HOME/Projects/$1" e
  e=$(( $(now) - $2 * 86400 ))
  ( cd "$d" && GIT_COMMITTER_DATE="$e +0000" GIT_AUTHOR_DATE="$e +0000" git commit -q --allow-empty -m stary && git push -q 2>/dev/null )
  find "$d" -exec touch -h -t "$(ts_touch "$e")" {} + 2>/dev/null
}

cfg() { printf '%s\n' "$@" > "$HOME/.dormant/config"; }
mkdir -p "$HOME/.dormant"; cfg 'AI_SUMMARY=0'

echo "dormant testy — $(uname -s), bash $BASH_VERSION, dočasná složka $T"

# ------------------------------------------------------------------
section "Kontroly, které musí uspání zablokovat"
mk app
cd "$HOME/Projects/app"
git checkout -qb feature; echo f > f.txt; git add f.txt; git commit -qm f; git checkout -q main
check "nepushnutá větev blokuje" '"$S" kontrola app | grep -q "větev .feature."'
git push -q origin feature 2>/dev/null; git tag v1
check "nepushnutý tag blokuje" '"$S" kontrola app | grep -q "tagy"'
git push -q --tags 2>/dev/null
echo zmena >> app.py
check "necommitnutá změna blokuje" '"$S" kontrola app | grep -q "necommitnuté"'
git stash -q
check "git stash blokuje" '"$S" kontrola app | grep -q "stash"'
git stash pop -q; git checkout -q app.py
git worktree add -q "$T/wt" 2>/dev/null
check "další worktree blokuje" '"$S" kontrola app | grep -q "worktree"'
git worktree remove "$T/wt"
mv "$T/gh/app.git" "$T/gh/pryc.git"
check "bez spojení s GitHubem se nic nemaže" '"$S" kontrola app | grep -q "nepodařilo se spojit"'
mv "$T/gh/pryc.git" "$T/gh/app.git"
check "chran vrací kód 0" '"$S" chran app >/dev/null 2>&1'
check "chráněný projekt blokuje" '"$S" kontrola app | grep -q "chráněný"'
check "odchran vrací kód 0" '"$S" odchran app >/dev/null 2>&1'
check "odchran ochranu opravdu zrušil" '! "$S" kontrola app | grep -q "chráněný"'
"$S" chran app >/dev/null 2>&1; touch .dormant-keep
check "odchran vrací kód 0 i s .dormant-keep" '"$S" odchran app >/dev/null 2>&1'
rm -f .dormant-keep
mkdir -p data; dd if=/dev/zero of=data/model.bin bs=1024 count=215000 2>/dev/null
check "víc než 200 MB lokálních souborů blokuje" '"$S" kontrola app | grep -q "limit 200 MB"'
# bash 3.2 v UTF-8 locale (aplikace má LANG=C.UTF-8) bere „—“ hned za $x za součást názvu proměnné.
check "hláška o velkých souborech projde v UTF-8 locale" '(for l in C.UTF-8 cs_CZ.UTF-8 C; do LC_ALL=$l "$S" kontrola app 2>&1 | grep -q "limit 200 MB" || exit 1; done)'
check "v dormant není \$proměnná těsně před ne-ASCII znakem" '! LC_ALL=C grep -nE "\\\$[A-Za-z_][A-Za-z0-9_]*[^ -~]" "$S"'
rm -rf data
check "čistý projekt projde" '"$S" kontrola app | grep -q "jde bezpečně uspat"'

# ------------------------------------------------------------------
section "Uspání do karantény a probuzení"
mkdir -p build node_modules/x secrets
dd if=/dev/zero of=node_modules/x/big bs=1024 count=3000 2>/dev/null
echo "API=1" > .env; echo klic > upload.jks; echo "storePassword=x" > key.properties; echo tajne > secrets/a.txt
printf '#!/bin/sh\nexit 0\n' > .git/hooks/pre-commit; chmod +x .git/hooks/pre-commit
cd "$HOME"
check "zkouška nic nemění" '"$S" uspi app --zkouska >/dev/null && [ -f "$HOME/Projects/app/.env" ] && [ ! -f "$HOME/Projects/app/.dormant" ]'
"$S" uspi app --ano > "$T/uspi.out" 2>&1
P="$HOME/Projects/app"
check "uspání proběhlo" 'grep -q "uspán" "$T/uspi.out"'
check "složka zůstala s cedulkou" '[ -f "$P/.dormant" ] && [ -f "$P/DORMANT.md" ] && [ -x "$P/Probudit.command" ]'
check "ve složce je jen cedulka" '[ "$(ls -A "$P" | wc -l | tr -d " ")" = 5 ]'
check "cedulka pro AI agenty (AGENTS.md, CLAUDE.md)" 'for a in AGENTS.md CLAUDE.md; do [ "$(sed -n 1p "$P/$a")" = "<!-- dormant: placeholder -->" ] && grep -q "dormant probud" "$P/$a" || exit 1; done'
check "klíče hlášené jménem" 'grep -q "upload.jks" "$T/uspi.out" && grep -q "key.properties" "$T/uspi.out"'
check "trezor má archiv lokálních souborů" 'ls "$HOME"/.dormant/trezor/app_*/mistni-soubory.tar.gz >/dev/null 2>&1'
check "karanténa existuje a node_modules v ní není" 'K=$(ls -d "$HOME"/.dormant/karantena/app_* | grep -v meta | head -1); [ -d "$K/.git" ] && [ ! -d "$K/node_modules" ]'
check "stav ukazuje spánek" '"$S" stav --rychle | grep app | grep -q "spí"'
check "seznam uvádí projekt" '"$S" seznam | grep -q app'
echo x > "$P/poznamka.txt"
check "probuzení odmítne cizí soubor v rezervované složce" '! "$S" probud app >/dev/null 2>&1 && [ -f "$P/.dormant" ]'
rm "$P/poznamka.txt"
cp "$P/CLAUDE.md" "$T/agent-cedulka"; echo "moje poznámka" > "$P/CLAUDE.md"
check "vlastní CLAUDE.md v rezervované složce probuzení odmítne" '! "$S" probud app >/dev/null 2>&1 && [ -f "$P/.dormant" ] && grep -q "moje poznámka" "$P/CLAUDE.md"'
cp "$T/agent-cedulka" "$P/CLAUDE.md"
check "probuzení z karantény" '"$S" probud app | grep -q "z karantény"'
check "lokální soubory jsou zpět" '[ "$(cat "$P/.env")" = "API=1" ] && [ -f "$P/upload.jks" ] && [ -f "$P/secrets/a.txt" ]'
check "cedulka zmizela" '[ ! -f "$P/.dormant" ] && [ ! -f "$P/DORMANT.md" ] && [ ! -f "$P/AGENTS.md" ] && [ ! -f "$P/CLAUDE.md" ]'

# ------------------------------------------------------------------
section "Probuzení z GitHubu (karanténa vypnutá)"
cfg 'AI_SUMMARY=0' 'QUARANTINE_DAYS=0'
"$S" uspi app --ano >/dev/null 2>&1
check "bez karantény zůstane jen cedulka" '[ -f "$P/.dormant" ] && [ -z "$(ls -d "$HOME"/.dormant/karantena/app_* 2>/dev/null | grep -v meta)" ]'
"$S" stav --json --rychle > "$T/uvolneno.json"
cat > "$T/uvolneno.py" <<'PY'
import json, sys
j = json.load(open(sys.argv[1]))
a = [p for p in j["projects"] if p["name"] == "app"][0]
assert a["state"] == "asleep" and a["originalKB"] > 0, a
assert j["freedKB"] == a["originalKB"] and j["quarantineKB"] == 0, j
PY
check "stav --json: velikost před uspáním a uvolněné místo" 'python3 "$T/uvolneno.py" "$T/uvolneno.json"'
git clone -q "$T/gh/app.git" "$T/jinde" 2>/dev/null
( cd "$T/jinde" && echo novinka >> app.py && git commit -qam "Novinka odjinud" && git push -q 2>/dev/null )
"$S" probud app > "$T/probud.out" 2>&1
check "klon z GitHubu" 'grep -q "z GitHubu" "$T/probud.out"'
check "hlásí novější GitHub" 'grep -q "GitHub je dál" "$T/probud.out"'
check "obsahuje novinku z GitHubu" 'grep -q novinka "$P/app.py"'
check "větev feature obnovena" 'git -C "$P" show-ref --verify --quiet refs/heads/feature'
check "hook obnoven" '[ -x "$P/.git/hooks/pre-commit" ]'
check "lokální soubory obnoveny" '[ -f "$P/.env" ] && [ -f "$P/key.properties" ] && [ -f "$P/secrets/a.txt" ]'
check "pracovní strom je čistý" '[ -z "$(git -C "$P" status --porcelain)" ]'

# ------------------------------------------------------------------
section "Automatické uspávání"
cfg 'AI_SUMMARY=0' 'NOTIFY=0'
mk aktivni; mk skoro; mk stary; mk velky; mk chraneny
echo "S=1" > "$HOME/Projects/stary/.env"
mkdir -p "$HOME/Projects/velky/data"; dd if=/dev/zero of="$HOME/Projects/velky/data/m.bin" bs=1024 count=215000 2>/dev/null
age skoro 28; age stary 45; age velky 50; age chraneny 60; age app 0
"$S" chran chraneny >/dev/null
"$S" auto --apply > "$T/auto1.out"
check "první běh jen varuje" 'grep -q "Brzy uspím" "$T/auto1.out" && ! grep -q "Uspáno" "$T/auto1.out"'
check "chráněný se nevaruje" '! grep -q chraneny "$T/auto1.out"'
check "aktivní se nevaruje" '! grep -q "aktivni" "$T/auto1.out"'
awk -F'\t' -v OFS='\t' '{ $2 = $2 - 4 * 86400; print }' "$HOME/.dormant/kandidati.tsv" > "$T/k" && mv "$T/k" "$HOME/.dormant/kandidati.tsv"
"$S" auto --apply > "$T/auto2.out"
check "po varovací lhůtě uspí starý projekt" 'grep -q "Uspáno: stary" "$T/auto2.out" && [ -f "$HOME/Projects/stary/.dormant" ]'
check "skoro neaktivní ještě nespí" '[ ! -f "$HOME/Projects/skoro/.dormant" ]'
check "velký projekt nejde uspat a je to nahlášeno" 'grep -q "Nejde uspat: velky" "$T/auto2.out"'
"$S" auto --apply > "$T/auto3.out"
check "hlášení o velkém se neopakuje" '! grep -q "Nejde uspat:" "$T/auto3.out"'
check "zámek je uvolněn" '[ ! -d "$HOME/.dormant/.zamek" ]'
check "bez --apply se nic nemění" '"$S" auto >/dev/null && [ ! -f "$HOME/Projects/velky/.dormant" ]'
for m in "$HOME"/.dormant/karantena/*.meta; do
  awk -F= -v OFS== '$1=="USPANO"{ $2 = $2 - 8 * 86400 } { print }' "$m" > "$T/m" && cp "$T/m" "$m"
done
"$S" auto --apply > "$T/auto4.out"
check "karanténa po lhůtě smazána" 'grep -q "Karanténa smazána: stary" "$T/auto4.out" && [ -z "$(ls -A "$HOME/.dormant/karantena" 2>/dev/null)" ]'
check "i po smazání karantény se probudí z GitHubu" '"$S" probud stary | grep -q "z GitHubu" && [ "$(cat "$HOME/Projects/stary/.env")" = "S=1" ]'

# ------------------------------------------------------------------
section "JSON pro aplikaci"
"$S" stav --json > "$T/stav.json"
check "platný JSON" 'python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$T/stav.json"'
st() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print({p['name']: p['state'] for p in d['projects']}[sys.argv[2]])" "$T/stav.json" "$1"; }
check "stavy projektů" '[ "$(st aktivni)" = active ] && [ "$(st chraneny)" = protected ] && [ "$(st skoro)" = soon ] && [ "$(st velky)" = stale ]'
set_() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(json.dumps(d['settings'][sys.argv[2]], ensure_ascii=False))" "$T/stav.json" "$1"; }
prot() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print({p['name']: p.get('protectedBy') for p in d['projects']}[sys.argv[2]])" "$T/stav.json" "$1"; }
check "settings má nastavení pro aplikaci" '[ "$(set_ autoApply)" = true ] && [ "$(set_ notify)" = false ] && [ "$(set_ preciousMaxMB)" = 200 ]'
check "settings má vynechané složky" '[ "$(set_ exclude)" = "[\"_archive\"]" ]'
check "protectedBy u projektu ze seznamu" '[ "$(prot chraneny)" = list ]'
touch "$HOME/Projects/aktivni/.dormant-keep"
"$S" stav --json > "$T/stav.json"
check "protectedBy u .dormant-keep" '[ "$(prot aktivni)" = keep ]'
rm -f "$HOME/Projects/aktivni/.dormant-keep"
cfg 'AI_SUMMARY=0' 'PRECIOUS_MAX_MB=neco'
"$S" stav --json > "$T/stav.json"
check "překlep v čísle nerozbije JSON" 'python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$T/stav.json" && [ "$(set_ preciousMaxMB)" = null ]'
cfg 'AI_SUMMARY=0'
"$S" uspi aktivni --ano >/dev/null 2>&1
"$S" stav --json --rychle > "$T/stav.json"
check "spící projekt v JSON" '[ "$(st aktivni)" = asleep ]'
check "protectedBy je u spícího null" '[ "$(prot aktivni)" = None ]'
"$S" probud aktivni >/dev/null 2>&1

# ------------------------------------------------------------------
section "AI shrnutí (napodobenina Ollamy)"
if command -v python3 >/dev/null 2>&1; then
  export DORMANT_TEST=1 DORMANT_TEST_RAM=8589934592   # Mac s 8 GB
  python3 "$HERE/fake_ollama.py" "$PORT" "$T/ollama-dotaz.json" & FAKE_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    curl -fsS --max-time 1 "http://127.0.0.1:$PORT/api/tags" >/dev/null 2>&1 && break
    sleep 0.5
  done
  cfg "OLLAMA_URL=\"http://127.0.0.1:$PORT\"" 'NOTIFY=0'
  check "shrnutí bdělého projektu" '"$S" shrnuti aktivni | grep -q "Testovací projekt"'
  check "model dostal commity i TASKS.md" '! "$S" shrnuti aktivni | grep -q CHYBI_KONTEXT'
  check "úvaha modelu je odstraněná" '! "$S" shrnuti aktivni | grep -q "interní úvaha"'
  check "automaticky: doporučený model má přednost (embedding i velký se přeskočí)" '"$S" shrnuti aktivni | grep -q "llama3.2:3b"'
  check "úvod modelu před první tučnou částí je pryč" '! "$S" shrnuti aktivni | grep -q "tady je poznámka"'
  check "nejvýš 5 odrážek v části" '"$S" shrnuti aktivni > "$T/shrnuti.txt"; grep -q "commit 5" "$T/shrnuti.txt" && ! grep -q "commit 6" "$T/shrnuti.txt"'
  check "prázdný nadpis na konci je pryč" '! "$S" shrnuti aktivni | grep -q "Prázdná část"'
  check "useknutý poslední řádek je pryč" '"$S" shrnuti aktivni > "$T/shrnuti.txt"; grep -q "dopsat testy" "$T/shrnuti.txt" && ! grep -q "useknutý" "$T/shrnuti.txt"'
  dotaz() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))" "$T/ollama-dotaz.json" "$1"; }
  check "model má limit délky a kontext" '[ "$(dotaz "d[\"options\"][\"num_predict\"]")" = 400 ] && [ "$(dotaz "d[\"options\"][\"num_ctx\"]")" = 4096 ]'
  check "AI_MAX_TOKENS z configu" 'printf "AI_MAX_TOKENS=250\n" >> "$HOME/.dormant/config"; "$S" shrnuti aktivni >/dev/null; [ "$(dotaz "d[\"options\"][\"num_predict\"]")" = 250 ]'
  cfg "OLLAMA_URL=\"http://127.0.0.1:$PORT\"" 'NOTIFY=0'
  echo "# Aktivní" > "$HOME/Projects/aktivni/README.md"
  check "README není v podkladech jako úkoly" '"$S" shrnuti aktivni >/dev/null; dotaz "d[\"prompt\"]" | grep -q "README.md (popis projektu, ne seznam úkolů)"'
  rm -f "$HOME/Projects/aktivni/README.md"
  mv "$HOME/Projects/skoro/TASKS.md" "$T/TASKS.skoro"
  check "bez TASKS i TODO to podklady řeknou" '"$S" shrnuti skoro >/dev/null; dotaz "d[\"prompt\"]" | grep -q "Projekt nemá TASKS.md ani TODO.md"'
  check "bez TASKS, TODO i CLAUDE.md vymyšlená rozdělaná práce zmizí" '"$S" shrnuti skoro > "$T/shrnuti.txt"; grep -q "Testovací projekt" "$T/shrnuti.txt" && ! grep -q "dopsat testy" "$T/shrnuti.txt"'
  echo "- dodělat export" > "$HOME/Projects/skoro/CLAUDE.md"
  check "s CLAUDE.md rozdělaná práce zůstane" '"$S" shrnuti skoro | grep -q "dopsat testy"'
  rm -f "$HOME/Projects/skoro/CLAUDE.md"
  mv "$T/TASKS.skoro" "$HOME/Projects/skoro/TASKS.md"
  m() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(json.dumps(d[sys.argv[2]], ensure_ascii=False))" "$T/modely.json" "$1"; }
  "$S" modely > "$T/modely.json"
  check "modely: platný JSON" 'python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$T/modely.json"'
  check "modely: Ollama běží" '[ "$(m running)" = true ] && [ "$(m error)" = null ]'
  check "modely: embedding modely (i rodina bert) v seznamu nejsou" '[ "$(m models)" = "[\"velky:70b\", \"testmodel:1b\", \"llama3.2:3b\"]" ]'
  check "modely: paměť Macu" '[ "$(m memoryGB)" = 8.0 ]'
  check "modely: automaticky = doporučený nainstalovaný" '[ "$(m auto)" = "\"llama3.2:3b\"" ]'
  check "modely: bez doporučeného první, který se vejde do paměti" '[ "$(DORMANT_TEST_RAM=137438953472 "$S" modely | python3 -c "import json,sys; print(json.load(sys.stdin)[\"auto\"])")" = velky:70b ] && [ "$(DORMANT_TEST_RAM=34359738368 "$S" modely | python3 -c "import json,sys; print(json.load(sys.stdin)[\"auto\"])")" = testmodel:1b ]'
  check "modely: velikost a vejde se" '[ "$(m modelInfo)" = "[{\"name\": \"velky:70b\", \"sizeGB\": 40.0, \"fits\": false}, {\"name\": \"testmodel:1b\", \"sizeGB\": 1.0, \"fits\": true}, {\"name\": \"llama3.2:3b\", \"sizeGB\": 2.0, \"fits\": true}]" ]'
  check "modely: doporučené pro 8 GB" '[ "$(m recommended)" = "[\"gemma3:4b\", \"llama3.2:3b\"]" ]'
  check "modely: doporučené pro 16 GB" '[ "$(DORMANT_TEST_RAM=17179869184 "$S" modely | python3 -c "import json,sys; print(json.load(sys.stdin)[\"recommended\"][1])")" = qwen2.5:7b ]'
  check "modely: hlásí adresu z configu" '[ "$(m url)" = "\"http://127.0.0.1:'"$PORT"'\"" ]'
  cfg "OLLAMA_URL=\"http://127.0.0.1:$PORT\"" 'NOTIFY=0' 'OLLAMA_MODEL="testmodel:1b"' 'OBSIDIAN_DIR="$HOME/Vault/Dormant"'
  "$S" stav --json > "$T/stav.json"
  check "settings má nastavení AI" '[ "$(set_ ollamaModel)" = "\"testmodel:1b\"" ] && [ "$(set_ ollamaUrl)" = "\"http://127.0.0.1:'"$PORT"'\"" ]'
  check "settings má složku pro Obsidian" 'printf "%s" "$(set_ obsidianDir)" | grep -q "Dormant"'
  cfg "OLLAMA_URL=\"http://127.0.0.1:$PORT\"" 'NOTIFY=0'
  "$S" uspi aktivni --ano >/dev/null 2>&1
  check "shrnutí v DORMANT.md" 'grep -q "Kde jsem skončil" "$HOME/Projects/aktivni/DORMANT.md"'
  check "poznámka v Obsidianu" 'grep -q "stav: spí" "$HOME/Vault/Dormant/aktivni.md"'
  check "probuzení vypíše shrnutí" '"$S" probud aktivni | grep -q "Kde jsi skončil"'
  check "Obsidian ví o probuzení" 'grep -q "stav: probuzen" "$HOME/Vault/Dormant/aktivni.md"'
  kill "$FAKE_PID" 2>/dev/null; wait "$FAKE_PID" 2>/dev/null; FAKE_PID=""
  check "bez Ollamy se uspí bez shrnutí" '"$S" uspi aktivni --ano 2>&1 | grep -q "bez AI shrnutí" && [ -f "$HOME/Projects/aktivni/.dormant" ]'
  check "chybějící shrnutí je v logu i s důvodem" 'grep "bez AI shrnutí" "$HOME/.dormant/dormant.log" | grep -q "aktivni: Ollama není dostupná"'
  "$S" probud aktivni >/dev/null 2>&1
  # Scénář 10: vypnutá Ollama se musí dát poznat, ale příkaz nesmí selhat.
  "$S" modely > "$T/modely.json"
  check "modely: vypnutá Ollama hlásí neběží" '[ "$(m running)" = false ] && [ "$(m error)" != null ]'
  check "modely: vypnutá Ollama je pořád kód 0" '"$S" modely >/dev/null 2>&1'
  check "modely: prázdný seznam modelů" '[ "$(m models)" = "[]" ]'
  check "modely: vypnutá Ollama má i nová pole" '[ "$(m modelInfo)" = "[]" ] && [ "$(m auto)" = null ] && [ "$(m memoryGB)" = 8.0 ]'
  unset DORMANT_TEST DORMANT_TEST_RAM
else
  echo "  (přeskočeno: chybí python3)"
fi

# ------------------------------------------------------------------
section "Převod z verze 1.1 (spanek → dormant)"
STARA=$HERE/spanek-1.1   # verze 1.1 z commitu c78ba61, poslední před přejmenováním
if [ -f "$STARA/spanek" ]; then
  PUVODNI_HOME=$HOME
  # skutečný launchctl by v testu sáhl na plánovač uživatele
  mkdir -p "$T/bin" "$T/stara"
  printf '#!/bin/sh\necho "$@" >> "%s/launchctl.log"\n' "$T" > "$T/bin/launchctl"; chmod +x "$T/bin/launchctl"
  PUVODNI_PATH=$PATH; export PATH="$T/bin:$PATH"
  for f in spanek install.sh config.example; do cp "$STARA/$f" "$T/stara/$f"; done
  chmod +x "$T/stara/spanek" "$T/stara/install.sh"

  novy_domov() { # čisté HOME s nainstalovanou verzí 1.1
    export HOME="$T/$1"; mkdir -p "$HOME/Projects" "$HOME/Vault/Spánek"
    git config --global user.email test@example.com; git config --global user.name Test
    git config --global init.defaultBranch main
    "$T/stara/install.sh" >/dev/null 2>&1
    printf '%s\n' 'AI_SUMMARY=0' 'NOTIFY=0' 'OBSIDIAN_DIR="$HOME/Vault/Spánek"' "# $HOME/.spanek/x ~/.spanek-jine" > "$HOME/.spanek/config"
    SP="$HOME/.local/bin/spanek"; D="$HOME/.local/bin/dormant"
  }
  uspi_stare() { # projekt, argumenty configu navíc
    mk "$1"; echo "TAJNE=$1" > "$HOME/Projects/$1/.env"
    ( [ -n "${2:-}" ] && printf '%s\n' "$2" >> "$HOME/.spanek/config"; "$SP" uspi "$1" --ano >/dev/null 2>&1 )
  }
  otisk() { ( cd "$HOME" && find .dormant .spanek Projects Vault -type f ! -name '*.log' -exec cksum {} + ; ls -l .spanek ) | sort; }

  novy_domov prevod
  uspi_stare vkarantene; uspi_stare bezkaranteny 'QUARANTINE_DAYS=0'
  "$SP" chran vkarantene >/dev/null 2>&1
  check "výchozí stav je verze 1.1" '[ "$("$SP" verze)" = "spanek 1.1.0" ] && [ -f "$HOME/Projects/vkarantene/.spanek" ] && [ -f "$HOME/Projects/bezkaranteny/SPANEK.md" ]'
  mkdir "$HOME/.spanek/.zamek"
  check "instalace počká na běžící automat" '! "$HERE/../install.sh" >/dev/null 2>&1 && [ ! -e "$D" ] && [ ! -e "$HOME/.dormant" ]'
  check "za běhu automatu se složka nepřesune, ale čte se" '"$S" seznam 2>/dev/null | grep -q vkarantene && [ ! -e "$HOME/.dormant" ]'
  rmdir "$HOME/.spanek/.zamek"
  check "verze sama nic nepřevádí" '"$S" verze >/dev/null && [ ! -e "$HOME/.dormant" ]'
  "$HERE/../install.sh" > "$T/prevod.out" 2>&1
  check "instalace proběhla" 'grep -q "Hotovo" "$T/prevod.out"'
  check "po instalaci zbyla jen ~/.dormant (bez symlinku ~/.spanek)" '[ -d "$HOME/.dormant" ] && [ ! -L "$HOME/.dormant" ] && [ ! -e "$HOME/.spanek" ] && [ ! -L "$HOME/.spanek" ]'
  check "v metadatech nezbyla stará cesta" '! grep -rF "$HOME/.spanek/" "$HOME/.dormant" "$HOME/Projects" --include="*.info" --include="*.meta" --include=.dormant --include="*.tsv" --include=config >/dev/null'
  check "metadata se jmenují dormant.info" '[ "$(ls "$HOME"/.dormant/trezor/*/dormant.info | wc -l | tr -d " ")" = 2 ] && ! ls "$HOME"/.dormant/trezor/*/spanek.info >/dev/null 2>&1'
  check "podobně pojmenované cesty zůstaly" 'grep -qF "~/.spanek-jine" "$HOME/.dormant/config"'
  check "spící složky mají nové cedulky" '( for p in vkarantene bezkaranteny; do q="$HOME/Projects/$p"; [ -f "$q/.dormant" ] && [ -f "$q/DORMANT.md" ] && [ ! -e "$q/.spanek" ] && [ ! -e "$q/SPANEK.md" ] && grep -qF "$D" "$q/Probudit.command" || exit 1; done )'
  check "Obsidian přejmenován i v configu" '[ -d "$HOME/Vault/Dormant" ] && [ ! -d "$HOME/Vault/Spánek" ] && grep -qF "\$HOME/Vault/Dormant" "$HOME/.dormant/config"'
  check "ochrana přežila" 'grep -qF "$HOME/Projects/vkarantene" "$HOME/.dormant/chranene.txt"'
  check "plánovač je jen nový" '[ -f "$HOME/Library/LaunchAgents/eu.nexusstack.dormant.plist" ] && [ ! -f "$HOME/Library/LaunchAgents/eu.nexusstack.spanek.plist" ]'
  check "zsh blok je jen nový" 'grep -q ">>> dormant >>>" "$HOME/.zshrc" && ! grep -q ">>> spanek >>>" "$HOME/.zshrc"'
  check "příkaz spanek po instalaci zmizel" '[ ! -e "$SP" ] && [ ! -L "$SP" ] && [ -x "$D" ]'
  otisk > "$T/o1"; "$D" prevod >/dev/null; "$D" stav >/dev/null 2>&1; otisk > "$T/o2"
  check "druhý převod nic nezmění" 'cmp -s "$T/o1" "$T/o2"'
  check "po převodu nezbyl zámek ani značka" '[ ! -e "$HOME/.dormant-prevod.zamek" ] && [ ! -e "$HOME/.dormant/.prevod" ]'
  check "probuzení z karantény po převodu" '"$D" probud vkarantene | grep -q "z karantény" && [ "$(cat "$HOME/Projects/vkarantene/.env")" = "TAJNE=vkarantene" ]'
  check "probuzení z GitHubu po převodu" '"$D" probud bezkaranteny | grep -q "z GitHubu" && [ "$(cat "$HOME/Projects/bezkaranteny/.env")" = "TAJNE=bezkaranteny" ]'
  touch "$HOME/Projects/vkarantene/.spanek-keep"; "$D" odchran vkarantene >/dev/null
  check "starý .spanek-keep dál chrání" '"$D" kontrola vkarantene | grep -q "chráněný"'
  rm "$HOME/Projects/vkarantene/.spanek-keep"
  echo modely > "$HOME/Projects/vkarantene/.spanek-regen"; mkdir -p "$HOME/Projects/vkarantene/modely"
  echo x > "$HOME/Projects/vkarantene/modely/a"; echo 'modely/' >> "$HOME/Projects/vkarantene/.git/info/exclude"
  ( cd "$HOME/Projects/vkarantene" && git add .spanek-regen && git commit -qm regen && git push -q 2>/dev/null )
  "$D" uspi vkarantene --ano >/dev/null 2>&1
  check "starý .spanek-regen dál platí" '[ -f "$HOME/Projects/vkarantene/.dormant" ] && ! ls -d "$HOME"/.dormant/karantena/vkarantene_*/modely >/dev/null 2>&1'

  novy_domov preruseny
  uspi_stare prvni; uspi_stare druhy
  cp "$HOME/Projects/prvni/.spanek" "$T/stara-cedulka"
  touch "$HOME/.spanek/.prevod"; mv "$HOME/.spanek" "$HOME/.dormant"   # spadlo hned po přesunu
  "$S" stav --json --rychle > "$T/j1" & P1=$!; "$S" stav --json --rychle > "$T/j2" & P2=$!; wait $P1 $P2
  check "přerušený převod dokončí i dva příkazy naráz" '[ -L "$HOME/.spanek" ] && [ ! -e "$HOME/.dormant/.prevod" ] && [ -f "$HOME/Projects/prvni/.dormant" ] && [ ! -e "$HOME/Projects/druhy/.spanek" ]'
  check "dokud je verze 1.1 nainstalovaná, symlink ~/.spanek zůstane" '"$S" seznam >/dev/null 2>&1; [ "$(readlink "$HOME/.spanek")" = "$HOME/.dormant" ]'
  rm -f "$HOME/Library/LaunchAgents/eu.nexusstack.spanek.plist" "$SP"; ln -s dormant "$SP"
  "$S" seznam >/dev/null 2>&1
  check "bez verze 1.1 symlink ~/.spanek i odkaz spanek → dormant zmizí" '[ ! -L "$HOME/.spanek" ] && [ ! -e "$HOME/.spanek" ] && [ ! -L "$SP" ] && [ -d "$HOME/.dormant" ]'
  echo cizi > "$SP"; ln -s "$T" "$HOME/.spanek"; "$S" seznam >/dev/null 2>&1
  check "cizí soubor spanek ani cizí symlink ~/.spanek se nemažou" '[ -f "$SP" ] && [ "$(readlink "$HOME/.spanek")" = "$T" ]'
  rm -f "$SP" "$HOME/.spanek"
  check "oba příkazy vrátily platný stav" '( for j in "$T/j1" "$T/j2"; do python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert [p[\"state\"] for p in d[\"projects\"]]==[\"asleep\"]*2" "$j" || exit 1; done )'
  rm -f "$HOME/Projects/prvni/.dormant" "$HOME/Projects/prvni/DORMANT.md"; cp "$T/stara-cedulka" "$HOME/Projects/prvni/.spanek"; : > "$HOME/Projects/prvni/SPANEK.md"
  check "nepřevedená .spanek se čte ve stavu" '"$S" stav --json --rychle | grep -q "\"inQuarantine\":true"'
  check "nepřevedená .spanek jde probudit" '"$S" probud prvni | grep -q "z karantény" && [ -f "$HOME/Projects/prvni/.env" ] && [ ! -e "$HOME/Projects/prvni/SPANEK.md" ]'

  novy_domov obe
  uspi_stare puvodni; mkdir "$HOME/.dormant"; echo 'AI_SUMMARY=0' > "$HOME/.dormant/config"
  check "dvě skutečné složky se neslučují" '"$S" stav --rychle 2>&1 | grep -q "nechávám být" && [ ! -L "$HOME/.spanek" ] && [ -d "$HOME/.spanek/trezor" ]'
  rm -rf "$HOME/.dormant"
  SPANEK_HOME="$T/vlastni" "$S" chran puvodni >/dev/null 2>&1
  check "SPANEK_HOME dál funguje a nic nepřevádí" '[ -f "$T/vlastni/chranene.txt" ] && [ ! -e "$HOME/.dormant" ] && [ ! -L "$HOME/.spanek" ]'

  export HOME=$PUVODNI_HOME PATH=$PUVODNI_PATH
else
  bad "převod: chybí verze 1.1 v $STARA"
fi

# ------------------------------------------------------------------
section "Jazyk hlášek (docs/EN-SPEC.md)"
mkdir -p "$T/jazyk-bin"
# Napodobenina `defaults`: preferované jazyky macOS z proměnné JAZYKY_MACU.
cat > "$T/jazyk-bin/defaults" <<'NAPODOBENINA'
#!/bin/sh
[ "$*" = "read -g AppleLanguages" ] || exit 1
[ -n "${JAZYKY_MACU:-}" ] || exit 1
echo "("; for j in $JAZYKY_MACU; do printf '    "%s",\n' "$j"; done; echo ")"
NAPODOBENINA
chmod +x "$T/jazyk-bin/defaults"
jazyk() { # jazyk_macu [config] [DORMANT_LANG] → "language languageSetting"
  local h="$T/jazyk-home"; rm -rf "$h"; mkdir -p "$h/.dormant"
  [ -z "$2" ] || echo "UI_LANGUAGE=$2" > "$h/.dormant/config"
  HOME="$h" PATH="$T/jazyk-bin:$PATH" JAZYKY_MACU="$1" DORMANT_LANG="$3" \
    "$S" stav --json --rychle 2>"$T/jazyk.err" \
    | python3 -c "import json,sys; s=json.load(sys.stdin)['settings']; print(s['language'], s['languageSetting'])"
}
check "čeština na prvním místě macOS → cs" '[ "$(jazyk "cs-CZ en-US" "" "")" = "cs auto" ]'
check "angličtina na prvním místě → en, i když je čeština druhá" '[ "$(jazyk "en-CZ cs-CZ" "" "")" = "en auto" ]'
check "nepodporovaný jazyk se přeskočí jako v macOS" '[ "$(jazyk "de-DE cs-CZ" "" "")" = "cs auto" ]'
check "bez podporovaného jazyka → en" '[ "$(jazyk "de-DE fr-FR" "" "")" = "en auto" ]'
check "bez údaje od macOS → en" '[ "$(jazyk "" "" "")" = "en auto" ]'
check "UI_LANGUAGE v configu přebije macOS" '[ "$(jazyk "en-US" "cs" "")" = "cs cs" ]'
check "DORMANT_LANG přebije config" '[ "$(jazyk "cs-CZ" "cs" "en")" = "en cs" ]'
check "neplatná hodnota: varování a dál podle macOS" '[ "$(jazyk "cs-CZ" "klingon" "")" = "cs auto" ] && grep -q "klingon" "$T/jazyk.err"'
check "JSON s varováním zůstává čistý (varování jde na stderr)" '[ "$(jazyk "cs-CZ" "" "xx")" = "cs auto" ]'
check "LANG terminálu jazyk neřídí" '[ "$(LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 jazyk "cs-CZ" "" "")" = "cs auto" ]'
# Každé t "…" "…" musí mít obě varianty, jinak by jeden jazyk dostal prázdnou hlášku.
check "každé t má českou i anglickou variantu" '! grep -nE "(^|[^A-Za-z_])t \"[^\"]*\"( *\)|$| *\"\")" "$S"'
check "hláška přes t je česky…" '[ "$(jazyk "cs-CZ" "" "xx")" = "cs auto" ] && grep -q "neznámý jazyk" "$T/jazyk.err"'
check "…nebo anglicky podle jazyka" '[ "$(jazyk "en-US" "" "xx")" = "en auto" ] && grep -q "unknown language" "$T/jazyk.err"' 
rm -rf "$T/jazyk-home" "$T/jazyk-bin"

# E1: blokace a chyby anglicky — stejné kódy, text bez češtiny
mk jazyk-app
( cd "$HOME/Projects/jazyk-app" && git checkout -qb vetev && echo v > v.txt && git add v.txt && git commit -qm v \
  && git checkout -q main && git tag t1 && echo z >> app.py && echo s > s.txt && git add s.txt && git stash -q && echo n > novy.txt )
kody() { python3 -c "import json,sys; print(' '.join(sorted(b['code'] for b in json.load(sys.stdin)['blockers'])))"; }
DORMANT_LANG=cs "$S" uspi jazyk-app --zkouska --json > "$T/bl-cs.json"
DORMANT_LANG=en "$S" uspi jazyk-app --zkouska --json > "$T/bl-en.json"
check "anglicky: stejné kódy blokací jako česky" '[ "$(kody < "$T/bl-cs.json")" = "$(kody < "$T/bl-en.json")" ] && [ "$(kody < "$T/bl-en.json")" = "dirty stash unpushed_branch unpushed_tag" ]'
check "anglicky: texty blokací bez češtiny" 'python3 -c "import json,re,sys; t=\" \".join(b[\"text\"] for b in json.load(open(sys.argv[1]))[\"blockers\"]); sys.exit(1 if re.search(\"[áčďéěíňóřšťúůýž]\", t) else 0)" "$T/bl-en.json"'
check "anglicky: text blokace" 'grep -q "branch .vetev. has 1 commit(s) that aren.t on GitHub" "$T/bl-en.json"'
check "anglicky: chyba projektu" '[ "$(DORMANT_LANG=en "$S" probud neexistuje 2>&1)" = "⚠️  project '"'neexistuje'"' not found" ]'
check "anglicky: nápověda k použití" 'DORMANT_LANG=en "$S" uspi 2>&1 | grep -q "^❌ usage: dormant uspi <project>"'
# Hláška bez t by v angličtině zůstala česky.
check "die, warn a block nemají holý text bez t" '! grep -nE "\b(die|warn) \"[^\$]|\bblock [^ ]+ \"[^\$]" "$S"'
rm -rf "$HOME/Projects/jazyk-app"

# E2: zbytek výpisů anglicky — předpony, které čte aplikace (AnglickyVystupTests)
mk en-cisty; ( cd "$HOME/Projects/en-cisty" && echo "T=1" > .env ); age en-cisty 40
E() { DORMANT_LANG=en "$S" "$@"; }
E uspi en-cisty --zkouska > "$T/en.txt"
check "anglicky: plán uspání" 'grep -q "^📦 en-cisty  (.*, branch main)$" "$T/en.txt" && grep -q "^   total on disk: " "$T/en.txt" && grep -q "^   local files: .* items, .*→ to the vault$" "$T/en.txt" && grep -q "^   quarantine: 7 days" "$T/en.txt" && grep -q "^      .env$" "$T/en.txt"'
check "anglicky: kontrola" 'E kontrola en-cisty | grep -q "can be put to sleep safely. Inactive for 40 days."'
check "anglicky: stav" 'E stav | grep -q "^PROJECT .*STATUS .*IDLE .*SIZE" && E stav | grep "en-cisty" | grep -q "ready to sleep.*40 days"'
E uspi en-cisty --ano > "$T/en.txt"
check "anglicky: uspáno" 'grep -q "^💤 en-cisty is asleep. Freed " "$T/en.txt"'
check "cedulka je vždy dvojjazyčná" 'grep -q "Tahle složka je rezervovaná" "$HOME/Projects/en-cisty/DORMANT.md" && grep -q "This folder is reserved" "$HOME/Projects/en-cisty/DORMANT.md" && grep -q "Do .* je v karanténě" "$HOME/Projects/en-cisty/DORMANT.md" && grep -q "Until .* it is in quarantine" "$HOME/Projects/en-cisty/DORMANT.md"'
check "anglicky: seznam a datum" 'E seznam | grep -qE "en-cisty .*\([A-Z][a-z]{2} [0-9]+, 20[0-9]{2} "'
E probud en-cisty > "$T/en.txt"
check "anglicky: probuzení" 'grep -q "^☀️  Waking en-cisty from quarantine…$" "$T/en.txt" && grep -q "^   🔑 restored: .env" "$T/en.txt" && grep -q "^✅ en-cisty is back in " "$T/en.txt"'
age en-cisty 40
E auto --apply > "$T/en.txt" 2>&1
check "anglicky: hlášení automatu" 'grep -qE "^(Slept|Sleeping soon):.* en-cisty" "$HOME/.dormant/posledni-auto.txt" && head -1 "$HOME/.dormant/posledni-auto.txt" | grep -qE "^dormant auto — [A-Z][a-z]{2} "'
check "anglicky: nápověda" 'E napoveda | grep -q "puts a project to sleep" && ! E napoveda | grep -q "uspí projekt"'
E probud en-cisty >/dev/null 2>&1; rm -rf "$HOME/Projects/en-cisty"
# Hláška s češtinou mimo t by v angličtině zůstala česky (výjimka: sklonění v dny).
check "say/echo/warn/die s češtinou jen přes t" '[ -z "$(LC_ALL=en_US.UTF-8 grep -nE "\b(say|echo|warn|die) \"[^\"]*[áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ]" "$S" | grep -v "\$(t \| t \"" | grep -v "echo \"1 den\"" | grep -v "používám ~/.dormant\|zkusím to příště")" ]'

# ------------------------------------------------------------------
section "Poznámky k vydání (app/appcast.py)"
AC="$HERE/../app/appcast.py"
PY=/usr/bin/python3   # stejný jako ve vydej.sh (starší Python)
printf '## 9.9.9\n\n- **Nové** `x`\n  pokračování\n\n## 9.9.8\n- staré\n' > "$T/zmeny-cs.md"
printf '## 9.9.9\n\n- **New** `x`\n' > "$T/zmeny-en.md"
"$PY" "$AC" "$T/zmeny-cs.md" 9.9.9 https://x.example/D.dmg 10 PODPIS 14.0 "$T/zmeny-en.md" > "$T/appcast.xml"
check "appcast: česky i anglicky s xml:lang" 'python3 -c "
import sys, xml.etree.ElementTree as E
i = E.parse(sys.argv[1]).find(\"channel/item\")
d = {x.get(\"{http://www.w3.org/XML/1998/namespace}lang\"): x.text for x in i.findall(\"description\")}
assert set(d) == {\"cs\", \"en\"}, d
assert \"<b>Nové</b> <code>x</code> pokračování\" in d[\"cs\"] and \"staré\" not in d[\"cs\"], d
assert \"<b>New</b>\" in d[\"en\"], d
" "$T/appcast.xml"'
check "appcast: bez anglické sekce vydání nevznikne" '! "$PY" "$AC" --kontrola "$T/zmeny-cs.md" "$T/zmeny-en.md" 9.9.8 2>/dev/null && "$PY" "$AC" --kontrola "$T/zmeny-cs.md" "$T/zmeny-en.md" 9.9.9'
check "appcast: poznámky k aktuální verzi jsou v repu" '"$PY" "$AC" --kontrola "$HERE/../CHANGELOG.md" "$HERE/../RELEASE-NOTES.md" "$("$S" verze | cut -d" " -f2)"'

# ------------------------------------------------------------------
printf '\nVýsledek: %d prošlo, %d selhalo\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ] || { printf "Selhalo:$FAILED\n"; exit 1; }
