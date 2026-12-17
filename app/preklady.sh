#!/bin/bash
# Překlady aplikace (docs/EN-SPEC.md).
#   ./preklady.sh            doplní do Localizable.xcstrings nové texty z kódu
#                            a vypíše, kolik jich nemá anglický překlad
#   ./preklady.sh --kontrola totéž, ale skončí kódem 1, když nějaký chybí
#                            (pro vydej.sh; katalog se při tom může doplnit)
#
# Texty z kódu vytáhne `xcodebuild -exportLocalizations`, který katalog
# zároveň synchronizuje (nové klíče přidá, zmizelé označí jako stale).
set -eu
set -o pipefail

HERE="$(cd "$(dirname "$0")" && pwd -P)"
KATALOG="$HERE/Dormant/Resources/Localizable.xcstrings"
KONTROLA=0
case "${1:-}" in
  --kontrola) KONTROLA=1 ;;
  "") ;;
  *) sed -n '2,6p' "$0"; exit 1 ;;
esac

cd "$HERE"
xcodegen generate >/dev/null
VYSTUP="$(mktemp -d "${TMPDIR:-/tmp}/dormant-preklady.XXXXXX")"
trap 'rm -rf "$VYSTUP"' EXIT
# CREATE_INFOPLIST_SECTION_IN_BINARY=NO: bez toho export spadne na dormant-credential
# (Info.plist v binárce se při exportu nevyrobí). Na vydání to vliv nemá.
if ! xcodebuild -exportLocalizations -project Dormant.xcodeproj \
     -localizationPath "$VYSTUP" -exportLanguage en \
     SWIFT_EMIT_LOC_STRINGS=YES CREATE_INFOPLIST_SECTION_IN_BINARY=NO \
     > "$VYSTUP/export.log" 2>&1; then
  grep -E "error" "$VYSTUP/export.log" | grep -v DVT | tail -5
  echo "✗ Texty z kódu nejde vytáhnout (xcodebuild -exportLocalizations)."
  exit 1
fi

/usr/bin/python3 - "$KATALOG" "$KONTROLA" <<'PY'
import json, sys
katalog, kontrola = sys.argv[1], sys.argv[2] == "1"
d = json.load(open(katalog, encoding="utf-8"))

def prelozeno(lok):
    """Má lokalizace hotový překlad (i u množných čísel)?"""
    if not lok:
        return False
    jednotky = []
    if "stringUnit" in lok:
        jednotky.append(lok["stringUnit"])
    for varianty in lok.get("variations", {}).values():
        for v in varianty.values():
            jednotky.append(v.get("stringUnit", {}))
    return bool(jednotky) and all(
        j.get("state") == "translated" and j.get("value", "").strip() for j in jednotky)

chybi = [k for k, v in d["strings"].items()
         if v.get("shouldTranslate", True) and v.get("extractionState") != "stale"
         and not prelozeno(v.get("localizations", {}).get("en"))]
zastarale = [k for k, v in d["strings"].items() if v.get("extractionState") == "stale"]
print(f"Textů v katalogu: {len(d['strings'])}, bez anglického překladu: {len(chybi)}, "
      f"už se nepoužívá: {len(zastarale)}")
for k in chybi[:20]:
    print("  –", k)
if len(chybi) > 20:
    print(f"  … a dalších {len(chybi) - 20}")
sys.exit(1 if kontrola and chybi else 0)
PY
