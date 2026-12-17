#!/bin/bash
# Vydání aplikace Dormant: sestavit, podepsat, notarizovat, zabalit do DMG.
#   ./vydej.sh                   celé vydání (podpis + notarizace + DMG)
#   ./vydej.sh --bez-notarizace  jen sestavit, podepsat a udělat DMG (zkouška)
#   ./vydej.sh --jen-podpis      sestavit a podepsat, bez DMG
#
# Nic tajného tady není a být nesmí. Podpisovou identitu si skript najde
# v klíčence sám (jde přebít DORMANT_IDENTITA), k notarizaci se přihlásí
# jedním ze dvou způsobů:
#
#   a) API klíč z App Store Connect (bez klíčenky, bez Apple ID):
#        DORMANT_NOTARY_KLIC     cesta k souboru AuthKey_XXXXXXXXXX.p8
#        DORMANT_NOTARY_KLIC_ID  ID klíče (když chybí, vezme se z názvu souboru)
#        DORMANT_NOTARY_ISSUER   issuer (UUID) — jen u týmového klíče
#   b) profil v klíčence:
#        DORMANT_NOTARY_PROFIL   jméno profilu (výchozí dormant-notary)
#        založí se jednou: xcrun notarytool store-credentials …
#
# Hodnoty můžou být v prostředí, nebo v souboru ~/.dormant/vydej.conf
# (prostředí má přednost). Soubor .p8 patří mimo repozitář, s chmod 600.
#
# Aktualizace (Sparkle): DMG a seznam verzí appcast.xml se podepisují klíčem
# EdDSA, který je jen v Klíčence (účet eu.nexusstack.dormant). Jeho veřejná
# část je SUPublicEDKey v project.yml. Bez stejného klíče stávající instalace
# aktualizaci odmítnou. Záloha: generate_keys --account eu.nexusstack.dormant -x
# do správce hesel, nikdy do repozitáře.
#   DORMANT_STAHOVANI  adresa DMG v appcast.xml (výchozí: asset vydání v<verze>
#                      v NexusSync-Systems/dormant-releases); jen pro zkoušky.
set -eu
set -o pipefail   # bez tohohle roura spolkne chybu a vydání ji zamlčí

HERE="$(cd "$(dirname "$0")" && pwd -P)"
REPO="$(cd "$HERE/.." && pwd -P)"
VYSTUP="$HERE/vydej"
KONFIG="$HOME/.dormant/vydej.conf"
[ -f "$KONFIG" ] || [ ! -f "$HOME/.spanek/vydej.conf" ] || KONFIG="$HOME/.spanek/vydej.conf"   # před převodem z 1.1
NOTARIZOVAT=1
DMG=1

case "${1:-}" in
  --bez-notarizace) NOTARIZOVAT=0 ;;
  --jen-podpis)     NOTARIZOVAT=0; DMG=0 ;;
  "")               ;;
  *) echo "Neznámá volba: $1"; sed -n '2,5p' "$0"; exit 1 ;;
esac

krok() { echo; echo "— $* —"; }
umrit() { echo "✗ $*" >&2; exit 1; }

# 1) nástroje
command -v xcodegen >/dev/null || umrit "Chybí xcodegen (brew install xcodegen)."
command -v xcodebuild >/dev/null || umrit "Chybí xcodebuild (nainstaluj Xcode)."

# 2) podpisová identita: Developer ID Application
IDENTITA="${DORMANT_IDENTITA:-}"
if [ -z "$IDENTITA" ]; then
  IDENTITA="$(security find-identity -v -p codesigning \
    | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | sed -n '1p')"
fi
[ -n "$IDENTITA" ] || umrit "V klíčence není žádná identita „Developer ID Application“.
   Stáhni ji z developer.apple.com (účet NexusSync Systems) a zkus to znovu."
TEAM="$(printf '%s' "$IDENTITA" | sed -n 's/.*(\([A-Z0-9]*\))$/\1/p')"
[ -n "$TEAM" ] || umrit "V identitě „$IDENTITA“ nejde najít Team ID."
echo "✓ identita: $IDENTITA"

# 3) verze aplikace musí být verze přibaleného příkazu (zadání 10)
VERZE_CLI="$(/bin/bash "$REPO/dormant" verze | awk '{print $2}')"
VERZE_APP="$(sed -n 's/^ *MARKETING_VERSION: *"\(.*\)"/\1/p' "$HERE/project.yml" | sed -n '1p')"
[ -n "$VERZE_CLI" ] || umrit "Nejde zjistit verzi příkazu dormant."
if [ "$VERZE_CLI" != "$VERZE_APP" ]; then
  umrit "Verze nesouhlasí: příkaz $VERZE_CLI, aplikace $VERZE_APP.
   Srovnej MARKETING_VERSION v app/project.yml s verzí v dormant."
fi
echo "✓ verze: $VERZE_APP"
# poznámky k vydání česky i anglicky — jinak by appcast spadl až po notarizaci
/usr/bin/python3 "$HERE/appcast.py" --kontrola "$REPO/CHANGELOG.md" "$REPO/RELEASE-NOTES.md" "$VERZE_APP" \
  || umrit "Doplň poznámky k vydání $VERZE_APP do CHANGELOG.md i RELEASE-NOTES.md."
echo "✓ poznámky k vydání: cs + en"

# 3b) podpisový klíč aktualizací — taky před sestavením. Nástroje Sparklu
#     přinese Swift Package Manager.
SPARKLE_UCET="eu.nexusstack.dormant"
SPARKLE_BIN="$HERE/build/SourcePackages/artifacts/sparkle/Sparkle/bin"
if [ "$DMG" = 1 ]; then
  krok "klíč pro aktualizace"
  cd "$HERE"
  xcodegen generate >/dev/null
  mkdir -p "$VYSTUP"
  xcodebuild -resolvePackageDependencies -project Dormant.xcodeproj -scheme Dormant \
    -derivedDataPath build > "$VYSTUP/resolve.log" 2>&1 \
    || { tail -5 "$VYSTUP/resolve.log"; umrit "Nejde stáhnout Sparkle (Swift Package Manager)."; }
  [ -x "$SPARKLE_BIN/sign_update" ] || umrit "Chybí nástroj Sparklu $SPARKLE_BIN/sign_update."
  VEREJNY="$(sed -n 's/^ *SUPublicEDKey: *//p' "$HERE/project.yml" | sed -n '1p')"
  [ -n "$VEREJNY" ] || umrit "V project.yml chybí SUPublicEDKey."
  V_KLICENCE="$("$SPARKLE_BIN/generate_keys" --account "$SPARKLE_UCET" -p 2>/dev/null || true)"
  if [ -z "$V_KLICENCE" ]; then
    echo "✗ V Klíčence není podpisový klíč aktualizací (účet $SPARKLE_UCET)."
    echo "  Bez něj by stávající instalace novou verzi nepřijaly. Obnov ho ze zálohy:"
    echo "    $SPARKLE_BIN/generate_keys --account $SPARKLE_UCET -f <soubor se zálohou>"
    exit 2
  fi
  [ "$V_KLICENCE" = "$VEREJNY" ] || umrit "Klíč v Klíčence ($V_KLICENCE) nepatří k SUPublicEDKey
   v project.yml ($VEREJNY). Aktualizace podepsané tímhle klíčem by aplikace odmítly."
  echo "✓ klíč EdDSA v Klíčence odpovídá SUPublicEDKey"
fi

# 4) přihlášení k notarizaci — kontroluje se PŘED sestavením, ať se nečeká
#    pár minut na build jen proto, aby vydání spadlo na chybějícím přístupu.
PRIHLASENI=""   # klic | profil
KLIC=""; KLIC_ID=""; ISSUER=""; PROFIL=""

nacti_pristup() {
  # Co je v prostředí, platí víc než soubor.
  local e_klic="${DORMANT_NOTARY_KLIC:-}"
  local e_id="${DORMANT_NOTARY_KLIC_ID:-}"
  local e_iss="${DORMANT_NOTARY_ISSUER:-}"
  local e_prof="${DORMANT_NOTARY_PROFIL:-}"

  if [ -f "$KONFIG" ]; then
    # shellcheck disable=SC1090
    . "$KONFIG"
  fi

  # SPANEK_* jsou názvy z verze 1.1, starý vydej.conf funguje dál.
  KLIC="${e_klic:-${DORMANT_NOTARY_KLIC:-${SPANEK_NOTARY_KLIC:-}}}"
  KLIC_ID="${e_id:-${DORMANT_NOTARY_KLIC_ID:-${SPANEK_NOTARY_KLIC_ID:-}}}"
  ISSUER="${e_iss:-${DORMANT_NOTARY_ISSUER:-${SPANEK_NOTARY_ISSUER:-}}}"
  PROFIL="${e_prof:-${DORMANT_NOTARY_PROFIL:-${SPANEK_NOTARY_PROFIL:-dormant-notary}}}"
}

# Argumenty, kterými se notarytool přihlašuje. Pole stačí, bash 3.2 ho umí.
PRISTUP=()
pristup_args() {
  if [ "$PRIHLASENI" = "klic" ]; then
    PRISTUP=(--key "$KLIC" --key-id "$KLIC_ID")
    # Issuer chce Apple jen u týmového klíče; u osobního se posílat nesmí.
    if [ -n "$ISSUER" ]; then PRISTUP=("${PRISTUP[@]}" --issuer "$ISSUER"); fi
  else
    PRISTUP=(--keychain-profile "$PROFIL")
  fi
}

notarizuj() {
  xcrun notarytool "$@" "${PRISTUP[@]}"
}

# Pošle soubor k notarizaci a **ověří, že ho Apple opravdu přijal**.
# `notarytool submit --wait` končí kódem 0 i když je výsledek Invalid,
# takže se musí číst stav; jinak by vydání tvrdilo, že je notarizované,
# a Gatekeeper by ho stejně odmítl.
posli_k_notarizaci() {
  local soubor="$1"
  local zaznam="$VYSTUP/notarizace-$(basename "$soubor").log"
  local kod=0
  notarizuj submit "$soubor" --wait > "$zaznam" 2>&1 || kod=$?
  sed 's/^/   /' "$zaznam"
  if [ "$kod" != 0 ] || ! grep -q "status: Accepted" "$zaznam"; then
    co_applu_vadilo "$zaznam"
    umrit "Apple $(basename "$soubor") nepřijal. Celý výpis: $zaznam"
  fi
}

# Stáhne od Applu, co přesně bylo špatně.
co_applu_vadilo() {
  local id
  id="$(sed -n 's/^ *id: \(.*\)$/\1/p' "$1" | sed -n '1p')"
  [ -n "$id" ] || return 0
  echo
  echo "   — co Applu vadilo —"
  notarizuj log "$id" 2>&1 | sed 's/^/   /' || true
}

poradna_k_pristupu() {
  echo
  echo "Notarizovat jde dvěma způsoby — stačí jeden a platí pro všechny tvoje aplikace:"
  echo
  echo "  a) API klíč z App Store Connect (bez klíčenky, bez hesla k Apple ID)."
  echo "     Vyrobí se v App Store Connect → Users and Access → Integrations"
  echo "     (role App Manager nebo Developer). Soubor AuthKey_…p8 se stahuje"
  echo "     jen jednou — ulož ho"
  echo "     mimo repozitář (chmod 600) a napiš do $KONFIG:"
  echo
  echo "       DORMANT_NOTARY_KLIC=\$HOME/.private/AuthKey_XXXXXXXXXX.p8"
  echo "       DORMANT_NOTARY_KLIC_ID=XXXXXXXXXX"
  echo "       DORMANT_NOTARY_ISSUER=<issuer UUID, jen u týmového klíče>"
  echo
  echo "  b) profil v klíčence (Apple ID + heslo pro aplikaci):"
  echo
  echo "       xcrun notarytool store-credentials $PROFIL --apple-id <Apple ID>" \
       "--team-id $TEAM --password <heslo pro aplikaci>"
  echo
  echo "Na zkoušku bez notarizace: ./vydej.sh --bez-notarizace"
}

if [ "$NOTARIZOVAT" = 1 ]; then
  krok "přihlášení k notarizaci"
  nacti_pristup

  if [ -n "$KLIC" ]; then
    case "$KLIC" in /*) ;; *) KLIC="$(cd "$(dirname "$KLIC")" 2>/dev/null && pwd -P)/$(basename "$KLIC")" ;; esac
    [ -f "$KLIC" ] || umrit "API klíč $KLIC neexistuje."
    case "$KLIC" in
      "$REPO"/*) umrit "API klíč leží v repozitáři ($KLIC). Tajemství tam nepatří —
   přesuň ho jinam, třeba do ~/.private/, a sprav cestu v $KONFIG." ;;
    esac
    if [ -z "$KLIC_ID" ]; then
      KLIC_ID="$(basename "$KLIC" | sed -n 's/^AuthKey_\(.*\)\.p8$/\1/p')"
    fi
    [ -n "$KLIC_ID" ] || umrit "Nevím ID klíče. Dopiš DORMANT_NOTARY_KLIC_ID do $KONFIG."
    PRAVA="$(stat -f '%OLp' "$KLIC")"
    case "$PRAVA" in
      600|400) ;;
      *) echo "   pozor: $KLIC má práva $PRAVA, čte ho i někdo jiný (chmod 600)" ;;
    esac
    PRIHLASENI="klic"
    echo "✓ API klíč $KLIC_ID ($KLIC)"
  else
    PRIHLASENI="profil"
    echo "✓ zkouším profil v klíčence: $PROFIL"
  fi

  pristup_args
  if ! CHYBA="$(notarizuj history --output-format json 2>&1 >/dev/null)"; then
    echo
    printf '%s\n' "$CHYBA" | sed 's/^/   notarytool: /'
    echo
    case "$CHYBA" in *[Aa]greement*)
      echo "✗ Přístup je v pořádku, ale Apple čeká na podpis smlouvy."
      echo "  Přijmout ji musí Account Holder týmu $TEAM na https://developer.apple.com/account"
      echo "  (případně App Store Connect → Business). Pak spusť vydání znovu."
      exit 2 ;;
    esac
    if [ "$PRIHLASENI" = "klic" ]; then
      echo "✗ Apple ten API klíč nevzal (špatné ID, issuer, nebo klíč nemá roli Developer)."
    else
      echo "✗ V klíčence není profil „$PROFIL“, takže notarizovat nejde."
    fi
    poradna_k_pristupu
    exit 2
  fi
  echo "✓ Apple přístup přijal"
fi

# 5) sestavení v Release s podpisem a Hardened Runtime
krok "sestavení"
cd "$HERE"
xcodegen generate >/dev/null
# Jen výstupy téhle verze — DMG starších vydání tu zůstávají.
mkdir -p "$VYSTUP"
rm -rf "$VYSTUP/stage" "$VYSTUP/svazek"
rm -f "$VYSTUP/rw.dmg" "$VYSTUP/Dormant-$VERZE_APP.dmg" "$VYSTUP/Dormant-$VERZE_APP.zip"
LOG="$VYSTUP/sestaveni.log"
if ! xcodebuild -project Dormant.xcodeproj -scheme Dormant -configuration Release \
  -derivedDataPath build \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$IDENTITA" \
  DEVELOPMENT_TEAM="$TEAM" \
  ENABLE_HARDENED_RUNTIME=YES \
  CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO \
  OTHER_CODE_SIGN_FLAGS="--timestamp" \
  clean build > "$LOG" 2>&1; then
  { grep -E "error:|Signing Identity|CodeSign" "$LOG" || true; } | tail -20
  umrit "Sestavení selhalo, celý výpis je v $LOG."
fi
tail -2 "$LOG"

APLIKACE="$HERE/build/Build/Products/Release/Dormant.app"
[ -d "$APLIKACE" ] || umrit "Sestavení neudělalo $APLIKACE."

# Přibalený příkaz musí v aplikaci opravdu být a být spustitelný.
for f in dormant install.sh; do
  [ -x "$APLIKACE/Contents/Resources/$f" ] \
    || umrit "V aplikaci chybí spustitelný $f."
done

# Sparkle má uvnitř vlastní spustitelné části (Autoupdate, Updater.app, XPC).
# Notarizace chce Developer ID, Hardened Runtime a časové razítko u každé
# z nich. Podepisuje se zevnitř ven a nakonec znovu aplikace, protože její
# podpis pokrývá i rámce.
SPARKLE="$APLIKACE/Contents/Frameworks/Sparkle.framework"
[ -d "$SPARKLE" ] || umrit "V aplikaci chybí Sparkle.framework."
podepis() { codesign --force --timestamp --options runtime --sign "$IDENTITA" "$@" > /dev/null; }
for x in "$SPARKLE"/Versions/B/XPCServices/*.xpc; do
  [ -e "$x" ] || continue
  podepis --preserve-metadata=entitlements "$x"
done
podepis "$SPARKLE/Versions/B/Autoupdate"
podepis "$SPARKLE/Versions/B/Updater.app"
podepis "$SPARKLE"
podepis --preserve-metadata=entitlements,requirements,flags "$APLIKACE"

BUILD_APP="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APLIKACE/Contents/Info.plist")"
[ "$BUILD_APP" = "$VERZE_APP" ] || umrit "CFBundleVersion je $BUILD_APP, má být $VERZE_APP.
   Sparkle podle ní pozná novou verzi."

# 6) kontrola podpisu
krok "kontrola podpisu"
codesign --verify --deep --strict --verbose=2 "$APLIKACE" 2>&1 | sed 's/^/   /'
PODPIS="$(codesign -d --verbose=4 "$APLIKACE" 2>&1)"
printf '%s\n' "$PODPIS" | grep -q "flags=.*runtime" \
  || umrit "Aplikace není podepsaná s Hardened Runtime."
printf '%s\n' "$PODPIS" | grep -q "Authority=Developer ID Application" \
  || umrit "Aplikace není podepsaná identitou Developer ID."
# Ladicí entitlement get-task-allow notarizaci spolehlivě zabije — radši
# se na něj zeptat tady než čekat pět minut na zamítnutí od Applu.
if codesign -d --entitlements - --xml "$APLIKACE" 2>/dev/null \
     | grep -q "get-task-allow"; then
  umrit "Aplikace má ladicí entitlement get-task-allow, Apple ji nenotarizuje.
   Sestavení musí běžet s CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO."
fi
# Na identifikátor a tým čtečky se váže přístup k tokenům v Klíčence. Kdyby se
# změnily, automat by po aktualizaci přestal uložená přihlášení číst.
CTECKA="$APLIKACE/Contents/MacOS/dormant-credential"
[ -x "$CTECKA" ] || umrit "V aplikaci chybí dormant-credential."
PODPIS="$(codesign -d --verbose=4 "$CTECKA" 2>&1)"
for cast in "Identifier=eu.nexusstack.dormant.credential" "TeamIdentifier=$TEAM" "Authority=Developer ID Application"; do
  printf '%s\n' "$PODPIS" | grep -q "^$cast" || umrit "dormant-credential nemá v podpisu „$cast“."
done
printf '%s\n' "$PODPIS" | grep -q "flags=.*runtime" || umrit "dormant-credential nemá Hardened Runtime."
if codesign -d --entitlements - --xml "$CTECKA" 2>/dev/null | grep -q "get-task-allow"; then
  umrit "dormant-credential má ladicí entitlement get-task-allow, Apple aplikaci nenotarizuje."
fi
for cast in "$SPARKLE" "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app" \
            "$SPARKLE"/Versions/B/XPCServices/*.xpc; do
  [ -e "$cast" ] || continue
  PODPIS="$(codesign -d --verbose=4 "$cast" 2>&1)"
  printf '%s\n' "$PODPIS" | grep -q "^TeamIdentifier=$TEAM" || umrit "$(basename "$cast") není podepsaný týmem $TEAM."
  printf '%s\n' "$PODPIS" | grep -q "flags=.*runtime" || umrit "$(basename "$cast") nemá Hardened Runtime."
done
echo "✓ Developer ID + Hardened Runtime, bez ladicích entitlementů (i Sparkle)"

# 7) notarizace aplikace
if [ "$NOTARIZOVAT" = 1 ]; then
  krok "notarizace aplikace"
  ZIP="$VYSTUP/Dormant-$VERZE_APP.zip"
  /usr/bin/ditto -c -k --keepParent "$APLIKACE" "$ZIP"
  posli_k_notarizaci "$ZIP"
  rm -f "$ZIP"
  xcrun stapler staple "$APLIKACE" | sed 's/^/   /'
  spctl -a -vvv -t exec "$APLIKACE" 2>&1 | sed 's/^/   /' \
    || umrit "Gatekeeper aplikaci nepustil ani po notarizaci."
  echo "✓ aplikace je notarizovaná a má přilepenou cedulku"
fi

# 8) DMG
if [ "$DMG" = 1 ]; then
  krok "DMG"
  STAGE="$VYSTUP/stage"
  rm -rf "$STAGE"; mkdir -p "$STAGE"
  /bin/cp -R "$APLIKACE" "$STAGE/"
  ln -s /Applications "$STAGE/Aplikace"
  CIL="$VYSTUP/Dormant-$VERZE_APP.dmg"
  # Ikona svazku: soubor .VolumeIcon.icns a příznak „vlastní ikona“ na kořeni.
  # Příznak jde nastavit jen na připojeném svazku, proto přes zapisovatelný obraz.
  /bin/cp "$APLIKACE/Contents/Resources/AppIcon.icns" "$STAGE/.VolumeIcon.icns" \
    || umrit "V aplikaci chybí AppIcon.icns."
  RW="$VYSTUP/rw.dmg"; SVAZEK="$VYSTUP/svazek"
  mkdir -p "$SVAZEK"
  hdiutil create -volname "Dormant $VERZE_APP" -srcfolder "$STAGE" \
    -ov -format UDRW -quiet "$RW"
  hdiutil attach "$RW" -nobrowse -noautoopen -mountpoint "$SVAZEK" -quiet
  priznak=0
  xattr -wx com.apple.FinderInfo \
    "0000000000000000040000000000000000000000000000000000000000000000" "$SVAZEK" || priznak=1
  hdiutil detach "$SVAZEK" -quiet || hdiutil detach "$SVAZEK" -force -quiet
  [ "$priznak" = 0 ] || umrit "Ikonu DMG se nepodařilo nastavit."
  hdiutil convert "$RW" -ov -format UDZO -quiet -o "$CIL"
  rm -rf "$STAGE" "$RW" "$SVAZEK"
  codesign --force --timestamp --sign "$IDENTITA" "$CIL"
  echo "✓ $CIL"

  if [ "$NOTARIZOVAT" = 1 ]; then
    krok "notarizace DMG"
    posli_k_notarizaci "$CIL"
    xcrun stapler staple "$CIL" | sed 's/^/   /'
    spctl -a -vvv -t open --context context:primary-signature "$CIL" 2>&1 | sed 's/^/   /' \
      || umrit "Gatekeeper DMG nepustil ani po notarizaci."
    echo "✓ DMG je notarizované a má přilepenou cedulku"
  else
    echo "   (bez notarizace — Gatekeeper tohle DMG na cizím Macu nepustí)"
  fi
fi

# 9) seznam verzí pro Sparkle. Podepisuje se až hotové (notarizované, se
#    stapled cedulkou) DMG: podpis a délka musí sedět bajt po bajtu.
if [ "$DMG" = 1 ]; then
  krok "appcast"
  BALIK="$VYSTUP/vydani-$VERZE_APP"
  rm -rf "$BALIK"; mkdir -p "$BALIK"
  /bin/cp "$CIL" "$BALIK/Dormant.dmg"
  STAHOVANI="${DORMANT_STAHOVANI:-https://github.com/NexusSync-Systems/dormant-releases/releases/download/v$VERZE_APP/Dormant.dmg}"
  PODPIS_DMG="$("$SPARKLE_BIN/sign_update" --account "$SPARKLE_UCET" "$BALIK/Dormant.dmg")" \
    || umrit "DMG nejde podepsat klíčem aktualizací."
  ED="$(printf '%s' "$PODPIS_DMG" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
  DELKA="$(printf '%s' "$PODPIS_DMG" | sed -n 's/.*length="\([0-9]*\)".*/\1/p')"
  [ -n "$ED" ] && [ "$DELKA" = "$(stat -f %z "$BALIK/Dormant.dmg")" ] \
    || umrit "sign_update vrátil nečekaný výstup: $PODPIS_DMG"
  MIN_MACOS="$(sed -n 's/^ *macOS: *"\(.*\)"/\1/p' "$HERE/project.yml" | sed -n '1p')"
  /usr/bin/python3 "$HERE/appcast.py" "$REPO/CHANGELOG.md" "$VERZE_APP" "$STAHOVANI" \
    "$DELKA" "$ED" "$MIN_MACOS" "$REPO/RELEASE-NOTES.md" > "$BALIK/appcast.xml" \
    || umrit "appcast.xml nejde vyrobit."
  # Aplikace vyžaduje podepsaný seznam verzí (SURequireSignedFeed).
  "$SPARKLE_BIN/sign_update" --account "$SPARKLE_UCET" "$BALIK/appcast.xml" > /dev/null \
    || umrit "appcast.xml nejde podepsat."
  "$SPARKLE_BIN/sign_update" --account "$SPARKLE_UCET" --verify "$BALIK/appcast.xml" > /dev/null 2>&1 \
    || umrit "Podpis appcast.xml nejde ověřit."
  "$SPARKLE_BIN/sign_update" --account "$SPARKLE_UCET" --verify "$BALIK/Dormant.dmg" "$ED" > /dev/null 2>&1 \
    || umrit "Podpis DMG nejde ověřit."
  echo "✓ $BALIK/appcast.xml (podepsaný, odkazuje na $STAHOVANI)"
fi

krok "hotovo"
echo "Aplikace: $APLIKACE"
if [ "$DMG" = 1 ]; then
  echo "DMG:      $VYSTUP/Dormant-$VERZE_APP.dmg"
  echo "Vydání:   $BALIK (Dormant.dmg + appcast.xml, nahrát oba beze změny)"
  echo
  # Tag verze ve zdrojovém repu: jaký kód je v které verzi. Jen u ostrého vydání
  # (notarizace, adresa z GitHubu) a jen z čistého stromu, jinak by tag neodpovídal DMG.
  if [ "$NOTARIZOVAT" = 1 ] && [ -z "${DORMANT_STAHOVANI:-}" ]; then
    if [ -n "$(git -C "$REPO" status --porcelain)" ]; then
      echo "⚠ Pracovní složka není čistá — tag v$VERZE_APP nevznikl. Commitni a založ ho ručně."
    elif git -C "$REPO" rev-parse -q --verify "refs/tags/v$VERZE_APP" > /dev/null; then
      [ "$(git -C "$REPO" rev-parse "v$VERZE_APP^{commit}")" = "$(git -C "$REPO" rev-parse HEAD)" ] \
        || echo "⚠ Tag v$VERZE_APP už existuje a ukazuje na jiný commit než HEAD."
    else
      git -C "$REPO" tag -a "v$VERZE_APP" -m "Dormant $VERZE_APP" && echo "✓ tag v$VERZE_APP (lokálně)"
    fi
    echo "  git push origin main v$VERZE_APP"
    echo
  fi
  echo "  gh release create v$VERZE_APP \"$BALIK/Dormant.dmg\" \"$BALIK/appcast.xml\" \\"
  echo "    -R NexusSync-Systems/dormant-releases --title \"Dormant $VERZE_APP\" --notes-file <poznámky>"
  echo
  echo "Stávající instalace si novou verzi najdou do 24 hodin (appcast.xml z posledního vydání)."
fi
