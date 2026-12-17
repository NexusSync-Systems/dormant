# Anglická verze (etapy E0–E5)

Cíl: Dormant (aplikace i příkaz `dormant`) mluví anglicky, když má Mac jako
preferovaný jazyk něco jiného než češtinu. Čeština zůstává zdrojovým jazykem
a pro české uživatele se nic nemění.

## 1. Co je dnes česky

| Kde | Kolik zhruba | Poznámka |
|---|---|---|
| Pohledy (`app/Dormant/Pohledy`) | ~230 textů | `Text("…")`, `Button`, `Toggle`, `.help`, `accessibilityLabel` |
| Jádro (`app/Jadro`) | ~80 textů | sestavované věty (`Prihlaseni.vzhled`, `Formatovani`, `RadaKBlokaci`, chyby) |
| Příkaz `dormant` | ~250 hlášek | 29 blokací (23 kódů), 44× `die`, výpis `stav`, nápověda, hlášení automatu, notifikace, cedulka ve spící složce |
| `Localizable.xcstrings` | 0 klíčů | katalog existuje, ale je prázdný |

Aplikace navíc ukazuje texty, které vyrobí CLI: důvody blokací (`blockers[].text`),
chybový výstup příkazů, výsledek „Zkontrolovat teď“ a hlášení automatu
(`~/.dormant/posledni-auto.txt`). Proto **anglická musí být i CLI**: kdyby byla jen
aplikace, uživatel by viděl anglické okno s českými důvody.

## 2. Pravidla

- **Jazyk se vybírá stejně v aplikaci i v CLI:** jako to macOS dělá u aplikací — první
  jazyk ze seznamu preferovaných (`defaults read -g AppleLanguages`), který Dormant umí
  (`cs`, `en`); když neumí žádný, angličtina. Aplikaci jde jazyk přepnout v Nastavení
  systému → Obecné → Jazyk a oblast → Aplikace. Přebít jde `DORMANT_LANG=cs|en` (prostředí) nebo `UI_LANGUAGE=cs|en`
  v `~/.dormant/config` (ne `LANGUAGE`: tu jako proměnnou prostředí používá gettext). Aplikace předává CLI svůj jazyk přes `DORMANT_LANG`, takže se nikdy
  nerozejdou. Proměnná `LANG` terminálu se nepoužívá: na Macu bývá `en_US.UTF-8`
  i u českých uživatelů a po aktualizaci by jim CLI nečekaně přešlo do angličtiny.
- **JSON se nemění.** Kódy, stavy a pole zůstávají; mění se jen texty (`text`, `message`).
  Aplikace dál rozhoduje podle kódů a návratových kódů, nikdy podle textu.
- **CLI:** hlášky přes jednu funkci `t "český text" "English text"` (bash 3.2, žádné
  asociativní pole). Obě varianty stojí vedle sebe, takže se nedá zapomenout na jednu.
  Test hlídá, že každé volání `t` má dva neprázdné argumenty.
- **Aplikace:** String Catalog, čeština jako zdroj, angličtina jako překlad. Texty v jádře
  přes `String(localized:)`. Množná čísla (dní/dny/den, commit(ů)) přes plurály katalogu,
  ne ručně. Data a velikosti přes `Formatter` podle jazyka.
- Test aplikace hlídá, že **každý klíč katalogu má anglický překlad** a žádný není
  `needs_review`. Druhý test vykreslí hlavní pohledy s `Locale(identifier: "en")`.
- Soubory, které CLI zapisuje na disk (cedulka spícího projektu, hlášení automatu), jsou
  v jazyce v době zápisu. Cedulka je dvojjazyčná vždy (může ji otevřít kdokoli).

## 3. Etapy

**Slovníček** (drží ho CLI, aplikace i web): uspat → *sleep / put to sleep*, probudit → *wake*,
spící → *asleep*, trezor → *vault*, karanténa → *quarantine*, cedulka → *placeholder*,
automat → *scheduler*, záložní větev → *backup branch*, zkouška → *dry run*.
Názvy příkazů a přepínačů (`uspi`, `--zkouska`) se nepřekládají.

**E0 — základ.** ✓ Výběr jazyka v CLI (`jazyk`, `t`, `DORMANT_LANG`, `LANGUAGE` v configu,
`settings.language` ve `stav --json`) a v aplikaci (`Jazyk` v jádře, předání do `DormantCLI`).
Projekt s `knownRegions: [cs, en]`, testy hlídající katalog. Bez překladů textů.

**E1 — CLI: blokace a chyby.** ✓ Všech 29 blokací, `die`, chyby GitHubu a Klíčenky. To je
to, co aplikace ukazuje v okně uspání. Testy `test_cli` a `test_github` dostanou
anglický průchod pro blokace (kódy stejné, text anglicky).

**E2 — CLI: zbytek.** ✓ `stav`, `napoveda`, výpisy `uspi`/`probud`/`auto`, hlášení automatu,
notifikace, cedulka (dvojjazyčná), `install.sh`.

**E3 — aplikace: pohledy.** ✓ Všechny texty v `app/Dormant`, přístupnost, nápovědy
(290 klíčů v katalogu). Věty se neskládají z kusů (`"a" + "b"`), ale jsou celé, aby šly
přeložit i jiným slovosledem. Texty v parametrech typu `String` jdou přes
`String(localized:)`. `CFBundleDevelopmentRegion` je `en`: když macOS nemá v preferencích
češtinu ani angličtinu, aplikace mluví anglicky, stejně jako CLI.

**E4 — aplikace: jádro.** ✓ Sestavované věty, plurály, data a velikosti, fixtures
s anglickými výstupy CLI. Texty jádra jdou přes `String(localized: …, bundle:
Lokalizace.balicek, locale: Lokalizace.locale)`: v aplikaci jazyk vybírá macOS, v testech
je výchozí čeština a `JadroAnglickyTests` přepíná `Lokalizace.vynucenyJazyk`. Množná čísla
(dny, položky, commity, bdělé projekty) jsou varianty v katalogu. Krátké datum anglicky
„Nov 3“, velikost „1.8 GB“. Výjimka: `Klicenka.swift` se kompiluje i do
`dormant-credential`, proto bere texty z hlavního balíčku.

**E5 — kolem.** ✓ Anglické snímky na `nexusstack.eu/en/dormant` (`public/dormant/en/`, české
přefocené), FAQ „V jakém jazyce je aplikace?“, README. Poznámky k vydání anglicky
v `RELEASE-NOTES.md`; Sparkle je ukáže podle jazyka (`xml:lang` v appcastu). Ve vydání 1.5.0
navíc zmizel starý název `spanek` (RENAME-SPEC). Snímek odhalil smrsknuté tlačítko Probudit
u delšího anglického štítku karantény: tlačítka v řádku mají teď pevnou šířku.

## 4. Mimo rozsah

- Další jazyky (struktura je pro ně připravená, ale překlady ne).
- Překlad dokumentace v `docs/` a CHANGELOGu (zůstávají česky; anglické jsou poznámky k vydání).
- Volba jazyka uvnitř aplikace: macOS ji má v Nastavení systému → Obecné → Jazyk a oblast
  → Aplikace, Dormant ji jen respektuje.
