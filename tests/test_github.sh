#!/bin/bash
# Testy GitHub účtů (docs/GITHUB-SPEC.md, 8.1) proti falešnému GitHubu na tomhle počítači.
# Dočasné HOME, tokeny ze souboru místo Klíčenky; na skutečný GitHub ani do Klíčenky se nesahá.
#
#   bash tests/test_github.sh          KEEP=1 nechá dočasnou složku

set -u
HERE="$(cd "$(dirname "$0")" && pwd -P)"
S="$(cd "$HERE/.." && pwd -P)/dormant"
T=$(mktemp -d "${TMPDIR:-/tmp}/dormant-ghtest.XXXXXX") || exit 1
T=$(cd "$T" && pwd -P) || exit 1
PORT=$(( 20000 + RANDOM % 20000 )); H="127.0.0.1:$PORT"
PID=""
cleanup() {
  [ -n "$PID" ] && kill "$PID" 2>/dev/null
  if [ "${KEEP:-0}" = 1 ]; then echo "Dočasná složka: $T"; return; fi
  case "$T" in */dormant-ghtest.*) rm -rf "${T:?}";; esac
}
trap cleanup EXIT

export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1
export DORMANT_LANG=cs   # testy kontrolují české hlášky
# vlastní TMPDIR, ať jde na konci ověřit, že po dormantu nic nezbylo
mkdir -p "$T/tmp"; export TMPDIR="$T/tmp"
unset DORMANT_HOME SPANEK_HOME GIT_ASKPASS SSH_ASKPASS
export DORMANT_TEST=1 DORMANT_TEST_TOKEN_FILE="$T/tokeny.tsv"
mkdir -p "$HOME/Projects" "$HOME/.dormant" "$T/gh/repos" "$T/bin" "$T/ven" "$T/zalozeni"
printf '%s\n' 'AI_SUMMARY=0' 'NOTIFY=0' 'OBSIDIAN_DIR=""' > "$HOME/.dormant/config"
git config --global user.email test@example.com
git config --global user.name Test
git config --global init.defaultBranch main

# Past: kdyby git použil přihlášení nebo SSH uživatele, pozná se to.
git config --global credential.helper "!touch $T/cizi-helper; :"
git config --global "credential.http://$H.helper" "!touch $T/cizi-helper; :"
export GIT_SSH_COMMAND="touch $T/ssh-pouzito; false"
# Zápis argumentů curl a git, aby šlo ověřit, že v nich token není.
for p in curl git; do
  printf '#!/bin/bash\nprintf "%%s\\n" "%s $*" >> "%s/argumenty.log"\nexec "%s" "$@"\n' \
    "$p" "$T" "$(command -v $p)" > "$T/bin/$p"
done
chmod +x "$T/bin/curl" "$T/bin/git"

PASS=0; FAIL=0; FAILED=""
check() {
  if eval "$2"; then PASS=$((PASS + 1)); printf '  ✓ %s\n' "$1"
  else FAIL=$((FAIL + 1)); FAILED="$FAILED\n  - $1"; printf '  ✗ %s\n' "$1"; fi
}
section() { printf '\n== %s\n' "$1"; }
# Spustí dormant a výstup si nechá i pro závěrečné hledání tokenu.
d() {
  local f rc; f=$(mktemp "$T/ven/XXXXXX")
  PATH="$T/bin:$PATH" "$S" "$@" > "$f" 2>&1; rc=$?
  cat "$f"; return $rc
}
# Odpověď správce přihlášení (obsahuje token, takže se neukládá).
cred() { printf 'protocol=%s\nhost=%s\npath=%s\n\n' "${3:-http}" "$1" "$2" | "$S" credential get; }
ucty() { # "login stav automat"…
  local u l s a
  : > "$HOME/.dormant/ucty.tsv"
  for u in "$@"; do
    read -r l s a <<< "$u"
    printf '%s\t%s\t%s\t%s\n' "$H" "$l" "$s" "$a" >> "$HOME/.dormant/ucty.tsv"
  done
}
dotazy() { grep -c "$1" "$T/gh/dotazy.log" 2>/dev/null; }

TJA=ghp_tokenJA1111111111; TFIRMA=ghp_tokenFIRMA22222222
printf '%s\t%s\n' "$H/ja" "$TJA" "$H/firemni" "$TFIRMA" > "$DORMANT_TEST_TOKEN_FILE"
stav() { # $1 = limit, $2 = token účtu ja
  cat > "$T/gh/stav.json" <<JSON
{"limit": ${1:-false}, "jen_cteni": ["ja/g3f"], "zakazany_push": ["ja/g3g"],
 "omezene_org": ["zamcena"], "sso_org": ["ssofirma"], "tokeny": {
  "${2:-$TJA}": {"login": "ja", "orgs": ["spolek", "parta"], "repos": ["ja/soukrome", "cizi/sdilene", "spolek/lib", "ja/g3a", "ja/g3b", "ja/g3c", "ja/g3d", "ja/g3e", "ja/g3f", "ja/g3g"]},
  "$TFIRMA": {"login": "firemni", "orgs": ["spolek"], "repos": ["firma/tajne"]}}}
JSON
}
stav
python3 "$HERE/fake_github.py" "$PORT" "$T/gh" & PID=$!
for i in 1 2 3 4 5 6 7 8 9 10; do curl -q -s "http://$H/" -o /dev/null && break; sleep 0.3; done

repo() { # vlastník/repo: bare repozitář s jedním commitem
  git init -q --bare "$T/gh/repos/$1.git"
  git clone -q "$T/gh/repos/$1.git" "$T/zalozeni/$1" 2>/dev/null
  ( cd "$T/zalozeni/$1" && echo '.env' > .gitignore && git add -A \
    && git commit -qm "Založení" && git push -q -u origin main 2>/dev/null )
}
projekt() { # složka vlastník/repo adresa
  git clone -q "$T/gh/repos/$2.git" "$HOME/Projects/$1" 2>/dev/null
  git -C "$HOME/Projects/$1" remote set-url origin "$3"
  echo "T=$1" > "$HOME/Projects/$1/.env"
}
for r in ja/soukrome cizi/sdilene firma/tajne spolek/lib nikdo/zavrene; do repo $r; done
projekt soukrome ja/soukrome "http://$H/ja/soukrome.git"
projekt tajne firma/tajne "http://$H/firma/tajne.git"
projekt zavrene nikdo/zavrene "http://$H/nikdo/zavrene.git"
projekt sdilene cizi/sdilene "http://$H/cizi/sdilene.git"
projekt lib spolek/lib "http://$H/spolek/lib.git"
PRIR="$HOME/.dormant/prirazeni.tsv"

echo "dormant testy GitHubu — $(uname -s), falešný GitHub $H, dočasná složka $T"

# ------------------------------------------------------------------
section "Bez účtů"
check "ucty --json je prázdný seznam" '[ "$(d ucty --json)" = "{\"accounts\": []}" ]'
check "stav nemá u projektu účet" 'd stav --json --rychle | grep -q "\"account\":null" && ! d stav --json --rychle | grep -q "\"account\":\""'
check "pristup pozná, že bez účtu to nejde" '[ "$(d pristup --json)" = "{\"checked\":3,\"reachable\":0}" ]'
check "credential mlčí" '[ -z "$(cred "$H" ja/soukrome.git)" ]'
check "použije se nastavení uživatele" 'd kontrola soukrome | grep -q "nepodařilo se spojit" && [ -e "$T/cizi-helper" ]'
rm -f "$T/cizi-helper"

# ------------------------------------------------------------------
section "Správce přihlášení"
ucty "ja ok 1" "firemni ok 1"
check "token podle vlastníka" 'cred "$H" ja/soukrome.git | grep -qx "password=$TJA" && cred "$H" JA/Soukrome | grep -qx "username=x-access-token"'
check "druhý účet podle přístupu" 'cred "$H" firma/tajne.git | grep -qx "password=$TFIRMA"'
check "cizí hostitel nedostane nic" '[ -z "$(cred example.com ja/soukrome.git https)" ]'
check "token nejde poslat jiným protokolem" '[ "$(cred "$H" ja/soukrome.git https)" = "quit=1" ]'
check "bez přístupu git skončí bez dotazu" '[ "$(cred "$H" nikdo/zavrene.git)" = "quit=1" ]'
check "store a erase se ignorují" '[ -z "$(printf "host=$H\npassword=x\n\n" | "$S" credential store)" ] && [ -z "$("$S" credential erase < /dev/null)" ]'
check "testovací tokeny platí jen s DORMANT_TEST=1" '! DORMANT_TEST=0 cred "$H" ja/soukrome.git | grep -q password'

# ------------------------------------------------------------------
section "Účty"
u() { python3 -c "import json,sys; a={x['login']: x for x in json.load(open(sys.argv[1]))['accounts']}; v=a[sys.argv[2]][sys.argv[3]]; print(' '.join(v) if isinstance(v, list) else v)" "$T/u.json" "$1" "$2"; }
d ucty --json > "$T/u.json"
check "stav, jméno a všechny stránky organizací" '[ "$(u ja state)" = ok ] && [ "$(u ja name)" = Ja ] && [ "$(u ja orgs)" = "spolek parta" ]'
check "organizace se uloží pro výběr účtu" 'grep -q "ja	parta" "$HOME/.dormant/organizace.tsv"'
check "textový výpis" 'd ucty | grep -q "firemni  v pořádku  organizace: spolek"'
stav false jiny; d ucty --json > "$T/u.json"
check "odvolaný token = nové přihlášení" '[ "$(u ja state)" = login_required ] && [ "$(u firemni state)" = ok ]'
check "organizace odhlášeného účtu zůstaly" 'grep -q "ja	parta" "$HOME/.dormant/organizace.tsv"'
check "odvolaný token kontrola pojmenuje" 'd kontrola soukrome | grep -q "účet ja vyžaduje nové přihlášení"'
stav true; d ucty --json > "$T/u.json"
check "vyčerpaný limit" '[ "$(u ja state)" = rate_limited ]'
check "limit se nevydává za chybějící přístup" 'd kontrola tajne | grep -q "nejde ověřit"'
stav
cp "$HOME/.dormant/ucty.tsv" "$T/ucty-zal"
sed "s/$H/127.0.0.1:1/" "$T/ucty-zal" > "$HOME/.dormant/ucty.tsv"
sed "s/$H/127.0.0.1:1/" "$T/tokeny.tsv" > "$T/tokeny-mimo"
DORMANT_TEST_TOKEN_FILE="$T/tokeny-mimo" d ucty --json > "$T/u.json"
check "bez spojení" '[ "$(u ja state)" = offline ]'
: > "$T/tokeny-nic"; cp "$T/ucty-zal" "$HOME/.dormant/ucty.tsv"
DORMANT_TEST_TOKEN_FILE="$T/tokeny-nic" d ucty --json > "$T/u.json"
check "nečitelná Klíčenka" '[ "$(u ja state)" = no_token ]'

# ------------------------------------------------------------------
section "Výběr účtu a čtení repozitářů"
rm -f "$HOME/.dormant/organizace.tsv" "$PRIR"
check "soukromé repo vlastníka projde" 'd kontrola soukrome | grep -q "jde bezpečně uspat"'
check "druhý účet projde a zapamatuje se" 'd kontrola tajne | grep -q "jde bezpečně uspat" && grep -q "Projects/tajne	$H/firemni	auto" "$PRIR"'
P0=$(dotazy "/repos/firma/tajne"); d kontrola tajne >/dev/null
check "podruhé se na přístup neptá" '[ "$(dotazy "/repos/firma/tajne")" = "$P0" ]'
check "žádný účet nemá přístup" 'd kontrola zavrene | grep -q "žádný připojený účet nemá přístup k nikdo/zavrene"'
check "bez přístupu se nic neuspí" '! d uspi zavrene --ano >/dev/null && [ -d "$HOME/Projects/zavrene/.git" ]'
printf '%s\t%s\trucne\n' "$HOME/Projects/sdilene" "$H/firemni" >> "$PRIR"
check "ruční přiřazení má přednost a nepřepíše se" 'd kontrola sdilene | grep -q "nepodařilo se spojit" && grep -q "sdilene	$H/firemni	rucne" "$PRIR"'
sed 's/rucne$/auto/' "$PRIR" > "$T/x"; cp "$T/x" "$PRIR"
d kontrola sdilene >/dev/null
check "zastaralé automatické přiřazení se opraví" 'd kontrola sdilene | grep -q "jde bezpečně uspat" && grep -q "sdilene	$H/ja	auto" "$PRIR"'
d ucty >/dev/null
check "v organizaci se dvěma účty rozhodne přístup" 'd kontrola lib | grep -q "jde bezpečně uspat" && grep -q "lib	$H/ja" "$PRIR"'
ucet_v_stavu() { d stav --json --rychle | python3 -c "import json,sys; print({p['name']: p['account'] for p in json.load(sys.stdin)['projects']}[sys.argv[1]])" "$1"; }
check "stav ukáže účet každého projektu" '[ "$(ucet_v_stavu soukrome)" = "$H/ja" ] && [ "$(ucet_v_stavu tajne)" = "$H/firemni" ] && [ "$(ucet_v_stavu zavrene)" = None ]'
ucty "ja ok 1" "firemni ok 0"
check "účet vypnutý pro automat automat nepoužije" '! DORMANT_AUTOMAT=1 cred "$H" firma/tajne.git | grep -q password && cred "$H" firma/tajne.git | grep -q password'
ucty "ja login_required 1"
check "účet čekající na přihlášení se nenahradí nastavením uživatele" 'd kontrola soukrome | grep -q "vyžaduje nové přihlášení"'
ucty "ja ok 1" "firemni ok 1"
check "přihlášení uživatele se s účtem nepoužilo" '[ ! -e "$T/cizi-helper" ]'

# ------------------------------------------------------------------
section "Adresy"
# jen samotná funkce z dormantu, bez spuštění příkazu
eval "$(sed -n '/^male()/p;/^rozeber_url()/,/^}/p' "$S")"
roz() { rozeber_url "$1" && [ "$U_HOST $U_REPO" = "$2" ]; }
check "git@, ssh:// i https s údaji" 'roz git@GitHub.com:A/b.git "github.com A/b" && roz ssh://git@github.com:22/A/b.git "github.com A/b" && roz https://u:p@github.com/A/b/ "github.com A/b" && roz ssh://git@ssh.github.com:443/A/b "github.com A/b"'
check "místní cesty se neřeší" '! rozeber_url /tmp/a.git && ! rozeber_url ../a.git && ! rozeber_url file:///tmp/a@b:c'
git config --global "url.ssh://git@jinde.example/.insteadOf" "http://$H/"
check "uživatelovo insteadOf nepřesměruje na SSH" 'd kontrola soukrome | grep -q "jde bezpečně uspat" && [ ! -e "$T/ssh-pouzito" ]'
git config --global --unset-all "url.ssh://git@jinde.example/.insteadOf"
# Převod SSH → HTTPS pro github.com: git se zastaví u fetch, takže se ven nikdo nepřipojí.
printf 'github.com\tja\tok\t1\n' > "$HOME/.dormant/ucty.tsv"
projekt ssh ja/soukrome "git@github.com:ja/soukrome.git"
mkdir -p "$T/bin2"
cat > "$T/bin2/git" <<GIT
#!/bin/bash
for a in "\$@"; do [ "\$a" = fetch ] && { printf '%s\n' "\$@" > "$T/fetch-arg"; exit 1; }; done
exec "$(command -v git)" "\$@"
GIT
printf '#!/bin/bash\nexit 7\n' > "$T/bin2/curl"
chmod +x "$T/bin2/git" "$T/bin2/curl"
PATH="$T/bin2:$PATH" "$S" kontrola ssh >/dev/null 2>&1
P=(); while IFS= read -r a; do [ "$a" = fetch ] && break; P+=( "$a" ); done < "$T/fetch-arg"
check "SSH adresa se pro příkaz převede na HTTPS" '[ "$(git "${P[@]}" ls-remote --get-url origin)" = "https://github.com/ja/soukrome.git" ]'
check "do .git/config projektu se nic nezapsalo" '[ "$(git -C "$HOME/Projects/ssh" config remote.origin.url)" = "git@github.com:ja/soukrome.git" ] && ! grep -q credential "$HOME/Projects/ssh/.git/config"'
ucty "ja ok 1" "firemni ok 1"

# ------------------------------------------------------------------
section "Uspání a probuzení soukromého repozitáře"
echo 'QUARANTINE_DAYS=0' >> "$HOME/.dormant/config"
check "uspání" 'd uspi tajne --ano | grep -q "uspán" && [ -f "$HOME/Projects/tajne/.dormant" ]'
check "účet je vidět i u spícího projektu" '[ "$(ucet_v_stavu tajne)" = "$H/firemni" ]'
check "probuzení z GitHubu pod druhým účtem" 'd probud tajne | grep -q "z GitHubu" && [ "$(cat "$HOME/Projects/tajne/.env")" = "T=tajne" ]'
check "v klonu nezůstalo naše nastavení" '! grep -qE "ghp_|insteadOf|credential" "$HOME/Projects/tajne/.git/config"'
d uspi tajne --ano >/dev/null; ucty "ja login_required 1"; rm -f "$PRIR"
check "nepovedené probuzení nic nesmaže" '! d probud tajne >/dev/null && [ -f "$HOME/Projects/tajne/.dormant" ]'
ucty "ja ok 1" "firemni ok 1"
check "po přihlášení probuzení projde" 'd probud tajne >/dev/null && [ -d "$HOME/Projects/tajne/.git" ]'
d auto >/dev/null

# ------------------------------------------------------------------
section "Vyřešení blokací: pushnout a záložní větev"
for r in g3a g3b g3c g3d g3e; do repo ja/$r; projekt $r ja/$r "http://$H/ja/$r.git"; done
# hodnota z JSON na stdin jako text bez apostrofů: j 'd["canSleep"]'
j() { python3 -c "import json,sys; d=json.load(sys.stdin); print(str(eval(sys.argv[1])).replace(chr(39), ''))" "$1"; }
na_gh() { git --git-dir="$T/gh/repos/ja/$1.git" "${@:2}"; }
# anglický průchod (docs/EN-SPEC.md, E1): texty blokací z JSON na stdin, 1 = je v nich čeština
bez_cestiny() { python3 -c "import json,sys,re; d=json.load(sys.stdin); t=' '.join(b['text'] for b in d['blockers']); print(t); sys.exit(1 if re.search('[áčďéěíňóřšťúůýžÁČĎÉĚÍŇÓŘŠŤÚŮÝŽ]', t) else 0)"; }
# g3a: nepushnutá větev a tag
( cd "$HOME/Projects/g3a" && echo a > a.txt && git add a.txt && git commit -qm "Práce A" && git tag v1 \
  && git checkout -qb nova && echo b > b.txt && git add b.txt && git commit -qm "Práce B" && git checkout -q main )
d uspi g3a --zkouska --json > "$T/p.json"; rc=$?
check "plán v JSON: kód 2 a blokace s kódy" '[ $rc = 2 ] && [ "$(j "sorted(b[\"code\"] for b in d[\"blockers\"])" < "$T/p.json")" = "[unpushed_branch, unpushed_branch, unpushed_tag]" ]'
check "data blokace: větev a počet commitů" '[ "$(j "[(b[\"data\"][\"branch\"], b[\"data\"][\"commits\"]) for b in d[\"blockers\"] if b[\"code\"] == \"unpushed_branch\"]" < "$T/p.json")" = "[(main, 1), (nova, 2)]" ]'
d uspi g3a --zkouska --json --pushnout > "$T/p.json"; rc=$?
check "zkouška pushnutí říká, co odejde, a nic nepošle" '[ $rc = 0 ] && [ "$(j "d[\"canSleep\"], [b[\"name\"] for b in d[\"push\"][\"branches\"]], d[\"push\"][\"tags\"]" < "$T/p.json")" = "(True, [main, nova], [v1])" ] && ! na_gh g3a rev-parse -q --verify nova >/dev/null'
check "pushnout a uspat" 'd uspi g3a --pushnout --ano | grep -q "uspán" && [ -f "$HOME/Projects/g3a/.dormant" ] && na_gh g3a rev-parse -q --verify refs/heads/nova >/dev/null && na_gh g3a rev-parse -q --verify refs/tags/v1 >/dev/null && [ "$(na_gh g3a log -1 --format=%s main)" = "Práce A" ]'
check "probuzení vrátí obě větve" 'd probud g3a >/dev/null && git -C "$HOME/Projects/g3a" rev-parse -q --verify nova >/dev/null'

# g3b: rozdělaná práce
( cd "$HOME/Projects/g3b" && echo zmena >> .gitignore && echo novy > novy.txt && echo "T=jine" > .env )
puvodni=$(na_gh g3b rev-parse main)
d uspi g3b --zkouska --json > "$T/p.json"
check "rozdělaná práce má kód dirty se seznamem souborů" '[ "$(j "[(b[\"code\"], sorted(b[\"data\"][\"files\"])) for b in d[\"blockers\"]]" < "$T/p.json")" = "[(dirty, [ M .gitignore, ?? novy.txt])]" ]'
check "pushnout rozdělanou práci nevyřeší" '! d uspi g3b --pushnout --ano >/dev/null && [ -d "$HOME/Projects/g3b/.git" ] && [ -z "$(na_gh g3b branch --list "dormant/*")" ]'
d uspi g3b --zkouska --json --zalozni-vetev > "$T/p.json"
check "zkouška záložní větve ukáže soubory a nic nezmění" '[ "$(j "d[\"push\"][\"backupFiles\"]" < "$T/p.json")" = "[M .gitignore, A novy.txt]" ] && [ -z "$(na_gh g3b branch --list "dormant/*")" ] && [ "$(git -C "$HOME/Projects/g3b" status --porcelain | wc -l | tr -d " ")" = 2 ]'
check "uložit do záložní větve a uspat" 'd uspi g3b --zalozni-vetev --ano | grep -q "ve větvi dormant/zaloha-" && [ -f "$HOME/Projects/g3b/.dormant" ]'
zal=$(na_gh g3b for-each-ref --format="%(refname:short)" "refs/heads/dormant/")
check "záložní větev je na GitHubu, hlavní větev beze změny" '[ -n "$zal" ] && [ "$(na_gh g3b rev-parse main)" = "$puvodni" ] && [ "$(na_gh g3b show "$zal:novy.txt")" = novy ]'
check "ignorovaný soubor v záložní větvi není" '! na_gh g3b cat-file -e "$zal:.env" 2>/dev/null'
check "cedulka říká, kde práce je" 'grep -q "$zal" "$HOME/Projects/g3b/DORMANT.md"'
check "probuzení řekne, kde práce je, kód zůstane na původní větvi" 'd probud g3b | grep -q "Rozdělaná práce je ve větvi $zal: git merge origin/$zal" && [ "$(git -C "$HOME/Projects/g3b" symbolic-ref --short HEAD)" = main ] && [ ! -e "$HOME/Projects/g3b/novy.txt" ] && [ "$(cat "$HOME/Projects/g3b/.env")" = "T=jine" ]'

echo 'QUARANTINE_DAYS=7' >> "$HOME/.dormant/config"
echo dalsi > "$HOME/Projects/g3b/dalsi.txt"
d uspi g3b --zalozni-vetev --ano >/dev/null
check "z karantény se práce vrátí do složky a řekne se, kde je kopie" 'd probud g3b | grep -q "zpátky ve složce; kopie je i ve větvi dormant/zaloha-" && [ "$(cat "$HOME/Projects/g3b/dalsi.txt")" = dalsi ]'
echo 'QUARANTINE_DAYS=0' >> "$HOME/.dormant/config"

# g3c: tajemství a velký soubor
klic="AKIA$(printf 'Q%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16)"
( cd "$HOME/Projects/g3c" && printf 'x = 1\naws = "%s"\n' "$klic" > nastaveni.py && git add nastaveni.py && git commit -qm "Nastavení" )
d uspi g3c --pushnout --ano > "$T/v.txt"; rc=$?
check "tajemství v commitu push zastaví" '[ $rc = 2 ] && grep -q "tajemství v nastaveni.py:2 (AKIA… (20 znaků))" "$T/v.txt" && [ "$(na_gh g3c log -1 --format=%s main)" = "Založení" ] && [ -d "$HOME/Projects/g3c/.git" ]'
check "hodnota tajemství se nevypíše" '! grep -q "$klic" "$T/v.txt"'
d uspi g3c --zkouska --json --pushnout > "$T/p.json"; rc=$?
check "nález v JSON: kód secret, soubor a řádek, bez možnosti uspat" '[ $rc = 2 ] && [ "$(j "d[\"canSleep\"], [(b[\"code\"], b[\"data\"][\"file\"], b[\"data\"][\"line\"]) for b in d[\"blockers\"]]" < "$T/p.json")" = "(False, [(secret, nastaveni.py, 2)])" ]'
DORMANT_LANG=en d uspi g3c --zkouska --json --pushnout > "$T/p-en.json"
check "anglicky: stejný kód, text bez češtiny, hodnota zamaskovaná" '[ "$(j "[b[\"code\"] for b in d[\"blockers\"]]" < "$T/p-en.json")" = "[secret]" ] && bez_cestiny < "$T/p-en.json" | grep -q "secret in nastaveni.py:2 (AKIA… (20 characters))"'
( cd "$HOME/Projects/g3c" && git reset -q --hard HEAD~1 && touch klic.pem && git add -f klic.pem && git commit -qm "Klíč" )
check "soubor s klíčem push zastaví" '[ "$(d uspi g3c --zkouska --json --pushnout | j "[b[\"code\"] for b in d[\"blockers\"]]")" = "[secret_file]" ]'
( cd "$HOME/Projects/g3c" && git reset -q --hard HEAD~1 && dd if=/dev/zero of=velky.bin bs=1048576 count=51 2>/dev/null )
check "velký soubor v rozdělané práci zastaví zálohu dřív, než se přidá do gitu" '[ "$(d uspi g3c --zkouska --json --zalozni-vetev | j "[(b[\"code\"], b[\"data\"][\"file\"]) for b in d[\"blockers\"]]")" = "[(large_file, velky.bin)]" ] && [ -z "$(git -C "$HOME/Projects/g3c" count-objects | grep -v "^0 objects")" -o "$(git -C "$HOME/Projects/g3c" count-objects -v | awk "/^size:/ {print \$2}")" -lt 1000 ]'
( cd "$HOME/Projects/g3c" && git add velky.bin && git commit -qm "Velký" )
check "velký soubor v commitu push zastaví" 'd uspi g3c --pushnout --ano | grep -q "velky.bin má 51 MB" && [ "$(na_gh g3c log -1 --format=%s main)" = "Založení" ]'

# g3d: GitHub mezitím utekl
( cd "$T/zalozeni/ja/g3d" && echo jinde > jinde.txt && git add jinde.txt && git commit -qm "Odjinud" && git push -q origin main 2>/dev/null )
( cd "$HOME/Projects/g3d" && git checkout -qb dalsi && echo d > d.txt && git add d.txt && git commit -qm "Další" \
  && git checkout -q main && echo m > m.txt && git add m.txt && git commit -qm "Moje" )
d uspi g3d --pushnout --ano > "$T/v.txt"; rc=$?
check "non-fast-forward: nic nepřepíše a vysvětlí to" '[ $rc = 2 ] && grep -q "novější commity" "$T/v.txt" && [ "$(na_gh g3d log -1 --format=%s main)" = "Odjinud" ] && [ -d "$HOME/Projects/g3d/.git" ]'
check "anglicky: novější commity na GitHubu" 'DORMANT_LANG=en d uspi g3d --pushnout --ano | grep -q "GitHub has newer commits in the meantime"'
check "push je atomický: ani druhá větev neodešla" '! na_gh g3d rev-parse -q --verify refs/heads/dalsi >/dev/null'
check "push nikdy s --force" '! grep -E "^git .*push.*(--force|-f |\+refs)" "$T/argumenty.log"'

# g3f/g3g: do repa nejde zapisovat
for r in g3f g3g; do repo ja/$r; projekt $r ja/$r "http://$H/ja/$r.git"
  ( cd "$HOME/Projects/$r" && echo f > f.txt && git add f.txt && git commit -qm "F" ); done
d uspi g3f --zkouska --json --pushnout > "$T/p.json"; rc=$?
check "cizí repo bez práva zápisu se pozná předem" '[ $rc = 2 ] && [ "$(j "[b[\"code\"] for b in d[\"blockers\"]]" < "$T/p.json")" = "[no_push_access]" ] && grep -q "nemá právo zapisovat do ja/g3f" "$T/p.json"'
DORMANT_LANG=en d uspi g3f --zkouska --json --pushnout > "$T/p-en.json"
check "anglicky: bez práva zápisu" '[ "$(j "[b[\"code\"] for b in d[\"blockers\"]]" < "$T/p-en.json")" = "[no_push_access]" ] && bez_cestiny < "$T/p-en.json" | grep -q "can.t write to ja/g3f"'
d uspi g3g --pushnout --ano > "$T/v.txt"; rc=$?
check "odmítnutý push je blokace s vysvětlením, ne chyba" '[ $rc = 2 ] && grep -q "nemáš právo zapisovat" "$T/v.txt" && [ -d "$HOME/Projects/g3g/.git" ] && [ "$(na_gh g3g log -1 --format=%s main)" = "Založení" ]'

# g3e: blokace, kterou pushnutí nevyřeší
( cd "$HOME/Projects/g3e" && echo s > s.txt && git add s.txt && git stash -q && echo a > a.txt && git add a.txt && git commit -qm "A" )
check "se stashem se nic nepošle" '[ "$(d uspi g3e --pushnout --ano; echo $?)" != 0 ] && [ "$(na_gh g3e log -1 --format=%s main)" = "Založení" ]'
check "automat nikdy nepushuje" '! d auto --pushnout >/dev/null 2>&1 && ! d uspi g3e --auto --pushnout >/dev/null 2>&1 && ! DORMANT_AUTOMAT=1 d uspi g3e --zalozni-vetev --ano >/dev/null 2>&1 && [ "$(na_gh g3e log -1 --format=%s main)" = "Založení" ]'
check "--json jen se zkouškou" '! d uspi g3e --json --ano >/dev/null 2>&1'
check "anglicky: chyba přepínačů" '[ "$(DORMANT_LANG=en d uspi g3e --json --ano 2>&1)" = "❌ --json only works with --zkouska and a single project" ]'
check "anglicky: stash a hlavička blokací" 'DORMANT_LANG=en d uspi g3e --zkouska > "$T/v.txt"; grep -q "g3e can.t be put to sleep safely:" "$T/v.txt" && grep -q "you have a saved git stash (1×)" "$T/v.txt"'
d uspi soukrome --zkouska --json > "$T/p.json"
check "projekt, který jde uspat: velikosti v JSON" '[ "$(j "d[\"canSleep\"], d[\"push\"], d[\"localItems\"], d[\"blockers\"], d[\"keys\"]" < "$T/p.json")" = "(True, None, 1, [], [.env])" ]'

# ------------------------------------------------------------------
section "Založení repozitáře (zaloz-repo)"
ucty "ja ok 1" "firemni ok 1"
printf '%s\t%s\n' "$H/ja" spolek "$H/ja" parta "$H/firemni" spolek > "$HOME/.dormant/organizace.tsv"
novy() { # složka: nový repozitář bez remote s jedním commitem
  mkdir -p "$HOME/Projects/$1" && ( cd "$HOME/Projects/$1" && git init -q -b main && echo '.env' > .gitignore \
    && echo "T=1" > .env && echo x > x.txt && git add -A && git commit -qm "Začátek" )
}
zalozena() { python3 -c 'import json,sys; print([(z["repo"], z["private"]) for z in json.load(open(sys.argv[1])).get("zalozene", [])])' "$T/gh/stav.json" | tr -d "\047"; }
novy "Kůň nový"; ( cd "$HOME/Projects/Kůň nový" && git branch pokus && git tag v1 )
d zaloz-repo "Kůň nový" --vlastnik ja --zkouska --json > "$T/z.json"; rc=$?
check "zkouška: název bez diakritiky, soukromé, účet" '[ $rc = 0 ] && [ "$(j "d[\"repo\"], d[\"owner\"], d[\"private\"], d[\"canCreate\"], d[\"branches\"], d[\"tags\"]" < "$T/z.json")" = "(Kun-novy, ja, True, True, [main, pokus], [v1])" ]'
check "zkouška nic nezaloží" '[ "$(zalozena)" = "[]" ] && [ -z "$(git -C "$HOME/Projects/Kůň nový" remote)" ]'
d zaloz-repo "Kůň nový" --vlastnik ja --ano > "$T/z.txt"; rc=$?
check "založí soukromé repo, nastaví origin a pošle větve i tagy" '[ $rc = 0 ] && [ "$(zalozena)" = "[(ja/Kun-novy, True)]" ] && [ "$(git -C "$T/gh/repos/ja/Kun-novy.git" for-each-ref --format="%(refname:short)" | tr "\n" " ")" = "main pokus v1 " ] && git -C "$HOME/Projects/Kůň nový" remote get-url origin | grep -q "/ja/Kun-novy.git$"'
check "větev sleduje origin a projekt má přiřazený účet" '[ "$(git -C "$HOME/Projects/Kůň nový" rev-parse --abbrev-ref main@{u})" = origin/main ] && grep -q "Kůň nový	$H/ja" "$HOME/.dormant/prirazeni.tsv"'
check "ignorovaný .env na GitHub neodešel" '! git -C "$T/gh/repos/ja/Kun-novy.git" cat-file -e main:.env 2>/dev/null'
check "pak jde projekt uspat" 'd uspi "Kůň nový" --zkouska >/dev/null'
check "projekt s remote odmítne" '! d zaloz-repo "Kůň nový" --vlastnik ja --ano >/dev/null 2>&1 && [ "$(zalozena)" = "[(ja/Kun-novy, True)]" ]'
novy druhy
d zaloz-repo druhy --vlastnik ja --nazev Kun-novy --zkouska --json > "$T/z.json"; rc=$?
check "existující repo na GitHubu je blokace" '[ $rc = 2 ] && [ "$(j "[b[\"code\"] for b in d[\"blockers\"]], d[\"canCreate\"]" < "$T/z.json")" = "([repo_exists], False)" ]'
check "nepovolený název se odmítne" '! d zaloz-repo druhy --vlastnik ja --nazev "a b" --zkouska >/dev/null 2>&1'
d zaloz-repo druhy --vlastnik nikdo --zkouska --json > "$T/z.json"; rc=$?
DORMANT_LANG=en d zaloz-repo druhy --vlastnik ja --nazev Kun-novy --zkouska --json > "$T/z-en.json"
check "anglicky: repo už existuje" '[ "$(j "[b[\"code\"] for b in d[\"blockers\"]]" < "$T/z-en.json")" = "[repo_exists]" ] && bez_cestiny < "$T/z-en.json" | grep -q "already exists on GitHub"'
check "cizí vlastník: žádný účet" '[ $rc = 2 ] && [ "$(j "[b[\"code\"] for b in d[\"blockers\"]], d[\"account\"]" < "$T/z.json")" = "([no_account], None)" ]'
d zaloz-repo druhy --vlastnik spolek --verejne --ano > "$T/z.txt"; rc=$?
check "veřejné repo v organizaci" '[ $rc = 0 ] && [ "$(zalozena)" = "[(ja/Kun-novy, True), (spolek/druhy, False)]" ] && grep -q "veřejné" "$T/z.txt"'
novy tajny; ( cd "$HOME/Projects/tajny" && echo "k = AKIAABCDEFGHIJKLMNOP" > k.py && git add k.py && git commit -qm K )
d zaloz-repo tajny --vlastnik ja --ano > "$T/z.txt"; rc=$?
check "tajemství v historii: nic se nezaloží" '[ $rc = 2 ] && grep -q "k.py" "$T/z.txt" && ! grep -q ABCDEFGHIJKLMNOP "$T/z.txt" && [ ! -d "$T/gh/repos/ja/tajny.git" ]'
mkdir -p "$HOME/Projects/prazdny" && git -C "$HOME/Projects/prazdny" init -q
d zaloz-repo prazdny --vlastnik ja --zkouska --json > "$T/z.json"; rc=$?
check "bez commitu: blokace no_commits" '[ $rc = 2 ] && grep -q no_commits "$T/z.json"'
check "automat repozitáře nezakládá" '! DORMANT_AUTOMAT=1 d zaloz-repo druhy --vlastnik ja --ano >/dev/null 2>&1 && [ ! -d "$T/gh/repos/ja/druhy.git" ]'
python3 -c 'import json,sys; s=json.load(open(sys.argv[1])); s["zakaz_zakladani"]=["parta"]; json.dump(s, open(sys.argv[1], "w"))' "$T/gh/stav.json"
novy treti
d zaloz-repo treti --vlastnik parta --ano > "$T/z.txt"; rc=$?
check "organizace zakládání zakazuje: srozumitelné odmítnutí" '[ $rc = 2 ] && grep -q "odmítl" "$T/z.txt" && [ -z "$(git -C "$HOME/Projects/treti" remote)" ]'

# ------------------------------------------------------------------
section "Repozitáře na GitHubu a naklonování"
for r in g5spi g5stahni g5archiv; do repo ja/$r; done
python3 -c 'import json,sys
s = json.load(open(sys.argv[1])); t = s["tokeny"][sys.argv[2]]
t["repos"] += ["ja/g5spi", "ja/g5stahni", "ja/g5archiv"]; s["archivovane"] = ["ja/g5archiv"]
json.dump(s, open(sys.argv[1], "w"))' "$T/gh/stav.json" "$TJA"
projekt g5spi ja/g5spi "http://$H/ja/g5spi.git"; d uspi g5spi --ano >/dev/null
d repozitare --json > "$T/r.json"; rc=$?
rr() { python3 -c 'import json,sys
d = json.load(open(sys.argv[1])); r = {x["fullName"]: x for x in d["repos"]}
print(eval(sys.argv[2]))' "$T/r.json" "$1" | tr -d "\047"; }
check "repozitáře obou účtů, všechny stránky" '[ $rc = 0 ] && [ "$(rr "[u[\"state\"] for u in d[\"accounts\"]]")" = "[ok, ok]" ] && [ "$(rr "all(k in r for k in [\"ja/g5stahni\", \"ja/g3g\", \"firma/tajne\", \"spolek/lib\"])")" = True ]'
check "každé repo jen jednou" '[ "$(rr "len(d[\"repos\"]) == len(r)")" = True ] && [ "$(rr "r[\"spolek/druhy\"][\"account\"]")" = "$H/ja" ]'
check "na disku: bdělý i spící projekt, cesta" '[ "$(rr "r[\"ja/soukrome\"][\"localState\"], r[\"ja/soukrome\"][\"localPath\"].endswith(\"/Projects/soukrome\")")" = "(active, True)" ] && [ "$(rr "r[\"ja/g5spi\"][\"localState\"]")" = asleep ]'
check "co na disku není, má null; archiv je označený" '[ "$(rr "r[\"ja/g5stahni\"][\"localPath\"], r[\"ja/g5archiv\"][\"archived\"], r[\"ja/g5stahni\"][\"private\"]")" = "(None, True, True)" ]'
check "řazení podle posledního pushe" '[ "$(rr "[x[\"pushedAt\"] for x in d[\"repos\"]] == sorted([x[\"pushedAt\"] for x in d[\"repos\"]], reverse=True)")" = True ]'
check "textový výpis" 'd repozitare | grep -q "ja/g5stahni" && ! d repozitare | grep -q g5archiv'
d naklonuj ja/g5stahni --hostitel "$H" > "$T/k.txt"; rc=$?
check "naklonuje do první složky s projekty" '[ $rc = 0 ] && [ "$(git -C "$HOME/Projects/g5stahni" log -1 --format=%s)" = "Založení" ] && grep -q "Staženo" "$T/k.txt"'
check "naklonovaný projekt má účet a remote bez tokenu" 'grep -q "g5stahni	$H/ja" "$HOME/.dormant/prirazeni.tsv" && [ "$(git -C "$HOME/Projects/g5stahni" remote get-url origin)" = "http://$H/ja/g5stahni.git" ]'
check "pak je v repozitare na disku" 'd repozitare --json > "$T/r.json" && [ "$(rr "r[\"ja/g5stahni\"][\"localState\"]")" = active ]'
echo puvodni > "$HOME/Projects/g5stahni/x.txt"
check "kolize složky: chyba, nic nepřepíše" '! d naklonuj ja/g5stahni --hostitel "$H" >/dev/null 2>&1 && [ "$(cat "$HOME/Projects/g5stahni/x.txt")" = puvodni ]'
check "vlastní složka" 'd naklonuj ja/g5stahni --hostitel "$H" --slozka "$HOME/Projects/jinde/kopie" >/dev/null && [ -d "$HOME/Projects/jinde/kopie/.git" ]'
check "repo bez přístupu: chyba a žádná rozpracovaná složka" '! d naklonuj nikdo/zavrene --hostitel "$H" >/dev/null 2>&1 && [ ! -e "$HOME/Projects/zavrene2" ] && ! d naklonuj nikdo/zavrene --hostitel "$H" --slozka "$HOME/Projects/zavrene2" >/dev/null 2>&1 && [ ! -e "$HOME/Projects/zavrene2" ]'
check "neplatný název" '! d naklonuj "../x" >/dev/null 2>&1 && ! d naklonuj "a/b/c" >/dev/null 2>&1 && ! d naklonuj jen >/dev/null 2>&1'
ucty "ja ok 1"; cp "$DORMANT_TEST_TOKEN_FILE" "$T/tokeny-zal"
printf '%s\t%s\n' "$H/ja" ghp_odvolany0000000000 > "$DORMANT_TEST_TOKEN_FILE"
d repozitare --json > "$T/r.json"; rc=$?; cp "$T/tokeny-zal" "$DORMANT_TEST_TOKEN_FILE"
check "odvolaný token: stav účtu, ne chyba" '[ $rc = 0 ] && [ "$(rr "d[\"accounts\"], len(d[\"repos\"])")" = "([{account: $H/ja, state: login_required}], 0)" ]'
ucty "ja ok 1" "firemni ok 1"

# ------------------------------------------------------------------
section "Organizace s omezením OAuth aplikací a SSO"
for r in zamcena/app ssofirma/app; do repo $r; done
projekt zam zamcena/app "http://$H/zamcena/app.git"
projekt sso ssofirma/app "http://$H/ssofirma/app.git"
printf '%s\t%s\n' "$H/ja" spolek "$H/ja" ssofirma "$H/ja" zamcena > "$HOME/.dormant/organizace.tsv"
rm -f "$HOME/.dormant/prirazeni.tsv"
d uspi zam --zkouska --json > "$T/o.json"; rc=$?
check "omezení OAuth aplikací: kód, odkaz pro správce i žádost" '[ $rc = 2 ] && [ "$(j "[b[\"code\"] for b in d[\"blockers\"]]" < "$T/o.json")" = "[org_restricted]" ] && [ "$(j "[b[\"data\"][\"adminUrl\"] for b in d[\"blockers\"]]" < "$T/o.json")" = "[http://$H/orgs/zamcena/policies/applications]" ] && grep -q "Správce ho povolí" "$T/o.json"'
d uspi sso --zkouska --json > "$T/o.json"; rc=$?
check "SSO: kód a adresa pro autorizaci" '[ $rc = 2 ] && [ "$(j "[b[\"code\"] for b in d[\"blockers\"]]" < "$T/o.json")" = "[sso_required]" ] && [ "$(j "d[\"blockers\"][0][\"data\"][\"url\"]" < "$T/o.json")" = "http://$H/orgs/ssofirma/sso?authorization_request=ABC" ]'
printf '%s\t%s\n' "$H/ja" spolek > "$HOME/.dormant/organizace.tsv"
d uspi sso --zkouska --json > "$T/o.json"
check "SSO se pozná i při výběru účtu přes API" '[ "$(j "[b[\"code\"] for b in d[\"blockers\"]]" < "$T/o.json")" = "[sso_required]" ]'
check "textová kontrola řekne, co dělat" 'd kontrola zam | grep -q "omezuje přístup aplikací"'
check "projekty zůstaly, nic se neuspalo" '[ -d "$HOME/Projects/zam/.git" ] && [ -d "$HOME/Projects/sso/.git" ]'
printf '%s\t%s\n' "$H/ja" zamcena > "$HOME/.dormant/organizace.tsv"
novy ctvrty
d zaloz-repo ctvrty --vlastnik zamcena --zkouska --json > "$T/o.json"; rc=$?
check "zaloz-repo v omezené organizaci: vysvětlení, nic se nezaloží" '[ $rc = 2 ] && grep -q org_restricted "$T/o.json" && [ ! -d "$T/gh/repos/zamcena/ctvrty.git" ]'
printf '%s\t%s\n' "$H/ja" spolek "$H/ja" parta "$H/firemni" spolek > "$HOME/.dormant/organizace.tsv"

# ------------------------------------------------------------------
section "Token nikde neunikl"
check "záznam argumentů není prázdný" 'grep -q "^curl .*api/v3" "$T/argumenty.log" && grep -q "^git .*fetch" "$T/argumenty.log"'
check "není v argumentech procesů" '! grep -q ghp_ "$T/argumenty.log"'
check "není ve výstupech" '! grep -rq ghp_ "$T/ven"'
check "není v ~/.dormant ani v projektech" '! grep -rq ghp_ "$HOME"'
check "nezůstaly dočasné soubory" '[ -z "$(ls -A "$TMPDIR")" ]'

# ------------------------------------------------------------------
printf '\nVýsledek: %d prošlo, %d selhalo\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ] || { printf "Selhalo:$FAILED\n"; exit 1; }
