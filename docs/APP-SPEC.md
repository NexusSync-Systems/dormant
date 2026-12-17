# Zadání: aplikace Dormant v liště (macOS, SwiftUI)

Verze zadání 1.0 · 11. 11. 2026 · CLI `dormant` 1.1.0 (tehdy `spanek`, přejmenováno ve verzi 1.2)

## 1. Cíl

Aplikace v horní liště Macu, která ukazuje stav projektů v `~/Projects` a umožňuje je jedním
kliknutím uspat, probudit nebo chránit. Upozorní předem, než automat něco uspí, a při
probuzení ukáže AI shrnutí „kde jsem skončil“.

**Aplikace je jen obal nad příkazem `dormant`.** Veškerá logika (kontroly, trezor, karanténa,
mazání, AI shrnutí) zůstává v `dormant` a je pokrytá testy (`tests/test_cli.sh`). Aplikace nesmí
sama mazat ani přesouvat soubory projektů, nesmí volat git a nesmí znovu implementovat pravidla.

## 2. Mimo rozsah

- Mac App Store (sandbox by zakázal spouštět `git` a sahat do `~/Projects`).
- Úprava logiky uspávání ve Swiftu.
- Více počítačů, synchronizace, účty.
- Vlastní plánovač: denní automat dál běží přes launchd (`dormant auto --z-planovace`), i když aplikace neběží.

## 3. Technické rozhodnutí

| Oblast | Rozhodnutí |
|---|---|
| Systém | macOS 14+ (Observation, `MenuBarExtra`, `SMAppService`) |
| Jazyk / UI | Swift 5.10+, SwiftUI, `MenuBarExtra` se stylem `.window` |
| Projekt | XcodeGen (`app/project.yml`), ať jde projekt generovat a sestavit z příkazové řádky |
| Typ aplikace | `LSUIElement = YES` (bez ikony v Docku) |
| Bundle ID | `eu.nexusstack.dormant` |
| Podpis | Developer ID Application (NexusSync Systems), Hardened Runtime, notarizace, bez App Sandboxu |
| Spouštění po přihlášení | `SMAppService.mainApp` |
| Notifikace | `UserNotifications` s akcemi |
| Jazyk UI | čeština (`cs`), texty v `Localizable.xcstrings` |
| Závislosti | žádné externí balíčky |

## 4. Rozhraní k `dormant`

### 4.1 Nalezení příkazu

1. `~/.local/bin/dormant` (výchozí instalace).
2. Jinak hledat v `PATH` přihlašovacího shellu (`/bin/zsh -lc 'command -v dormant'`).
3. Aplikace má v `Resources/` přibalenou kopii `dormant` (build fáze kopíruje soubor z kořene repa).
   Když příkaz chybí nebo je starší (`dormant verze`), nabídne „Nainstalovat / aktualizovat příkaz“,
   který spustí přibalený `install.sh` s `--bez-planovace`, pokud plánovač už existuje.

### 4.2 Spouštění

- Vždy `Process` s **polem argumentů**, nikdy přes shell řetězec. Cesty projektů jako argumenty.
- Prostředí: `HOME`, `PATH=/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin`, `LANG=cs_CZ.UTF-8`.
  Pro testy musí jít přepsat `HOME` (viz 9.2).
- stdin je `/dev/null` (žádné interaktivní dotazy; uspávání vždy s `--ano` až po potvrzení v aplikaci).
- Čtení stdout a stderr zvlášť, časový limit podle příkazu (tabulka níže).
- Všechny **měnící** příkazy (`uspi`, `probud`, `chran`, `odchran`, `auto --apply`) běží přes jednu
  sériovou frontu (`actor`). Čtecí příkazy mohou běžet souběžně.
- Pokud existuje složka `~/.dormant/.zamek` (běží automat), měnící akce počkají a v UI je
  „Probíhá automatická kontrola…“.

### 4.3 Používané příkazy

| Účel | Příkaz | Limit | Výsledek |
|---|---|---|---|
| Rychlý stav (otevření menu) | `dormant stav --json --rychle` | 30 s | JSON, `sizeKB` u bdělých `null` |
| Plný stav s velikostmi | `dormant stav --json` | 5 min | JSON |
| Plán uspání | `dormant uspi <cesta> --zkouska` | 2 min | text; kód 0 = jde, 2 = blokováno |
| Uspání | `dormant uspi <cesta> --ano` | 10 min | text; 0 = uspáno, 2 = blokováno, 1 = chyba |
| Probuzení | `dormant probud <cesta>` | 15 min | text (obsahuje shrnutí a tip na závislosti) |
| Ochrana | `dormant chran <cesta>` / `dormant odchran <cesta>` | 10 s | text |
| Kontrola teď | `dormant auto` (bez `--apply`) | 10 min | text přehledu |
| Shrnutí bdělého projektu | `dormant shrnuti <cesta>` | 6 min | Markdown |
| Verze | `dormant verze` | 5 s | `dormant 1.1.0` |

Pozor: AI shrnutí při uspání může trvat až `AI_TIMEOUT` (výchozí 300 s).

### 4.4 JSON `dormant stav --json`

```json
{
  "version": "1.1.0",
  "generatedAt": 1794394818,
  "settings": { "staleDays": 30, "warnDays": 3, "quarantineDays": 7, "aiSummary": true,
                "roots": ["/Users/jana/Projects"] },
  "quarantineKB": 4,
  "projects": [
    { "name": "trainer-app", "path": "/Users/…/Projects/trainer-app",
      "state": "active", "idleDays": 2, "sleepsInDays": null, "sizeKB": 1843200,
      "url": "https://github.com/Zdenekdi/trainer-app.git", "lastActivity": 1794200000,
      "sleptAt": null, "inQuarantine": false, "quarantineUntil": null, "summaryPath": null }
  ]
}
```

- `state`: `active` | `soon` (uspí se za `sleepsInDays` dní) | `stale` (při příštím běhu automatu,
  pokud projde kontrolami a uplynula varovací lhůta) | `protected` | `asleep`.
- Časy jsou unixové sekundy. Neznámé `state` a chybějící pole musí aplikace snést (dekódovat
  tolerantně, neznámý stav zobrazit jako „neznámý“).
- U `asleep` je `summaryPath` cesta k Markdownu se shrnutím nebo `null`.
- Ukázkové soubory pro testy: vygenerovat z `tests/test_cli.sh` (`KEEP=1`) a uložit do
  `app/Tests/Fixtures/`.

## 5. Obrazovky

### 5.1 Ikona v liště

- Vlastní ikona `MenuBarIcon` (šablona). Když existují projekty ve stavu `soon` nebo `stale`, vedle ikony jejich počet.
- Při běžící akci ikona pulzuje průhledností.
- Popisek pro VoiceOver: „Dormant, 2 brzy k uspání“.

### 5.2 Okno menu (šířka ~360 bodů)

**Hlavička:** „Projekty“ a pod tím souhrn: „12 bdělých · 4 spí · karanténa 1,2 GB“.
Když chybí `dormant`, místo všeho jen karta s tlačítkem „Nainstalovat příkaz“.

**Sekce v tomto pořadí** (prázdné se nezobrazují):

1. **Brzy uspím** (`soon`, `stale`): název, „uspím za 2 dny“ / „při příští kontrole“, velikost.
   Akce: **Nechat** (= `chran`), **Uspat teď**.
2. **Spí** (`asleep`): název, „spí od 3. 11.“, štítek „v karanténě do 10. 11.“, pokud platí.
   Hlavní tlačítko **Probudit**. V menu: Zobrazit shrnutí, Otevřít na GitHubu, Ukázat ve Finderu.
3. **Aktivní** (`active`): název, „nečinný 5 dní“, velikost. Sbalené, když je jich víc než 8.
   V menu řádku: Uspat…, Chránit, Shrnutí (AI), Otevřít ve VS Code, Ukázat ve Finderu.
4. **Chráněné** (`protected`): sbalené. V menu: Zrušit ochranu.

**Patička:** Obnovit · Zkontrolovat teď · Nastavení… · Ukončit.

Každý řádek během akce ukazuje průběh („Probouzím…“) a jeho tlačítka jsou neaktivní.

### 5.3 Uspání (sheet / samostatné okno)

1. Spustit `uspi <cesta> --zkouska` a ukázat výstup ve čitelné podobě:
   velikosti, co se smaže hned, co jde do trezoru, **seznam klíčů** zvýrazněný.
2. Kód 2 (blokováno): titulek „Nejde bezpečně uspat“, seznam důvodů (řádky s „•“),
   tlačítka **Otevřít v Terminálu**, **Otevřít ve VS Code**, **Zavřít**. Žádné „uspat i tak“.
3. Kód 0: tlačítka **Uspat** a **Zrušit**. Po potvrzení `uspi --ano`, průběh, výsledek
   („Uvolněno 1,8 GB, dalších 200 MB po 7 dnech karantény“), obnovit stav.

### 5.4 Probuzení

- Průběh s textem „Stahuji z GitHubu…“ / „Vracím z karantény…“ (podle `inQuarantine`).
- Po dokončení okno **„Kde jsi skončil“**: shrnutí jako Markdown (z `summaryPath`, načtené
  před probuzením, protože po probuzení už cedulka neexistuje), tip na závislosti
  (řádek „Závislosti obnovíš: …“ s tlačítkem Kopírovat), tlačítka **Otevřít ve VS Code**,
  **Ve Finderu**, **V Terminálu**.
- Chyba (např. cizí soubor ve složce, klon selhal): zobrazit text chyby a nechat projekt uspaný.

### 5.5 Nastavení (okno `Settings`)

| Záložka | Obsah | Klíč v `~/.dormant/config` |
|---|---|---|
| Obecné | Uspat po N dnech nečinnosti (7–365) | `STALE_DAYS` |
| | Upozornit N dní předem (1–14) | `WARN_DAYS` |
| | Karanténa N dní (0–60, 0 = mazat hned) | `QUARANTINE_DAYS` |
| | Automat opravdu uspává (vypnuto = jen upozorní) | `AUTO_APPLY` |
| | Spouštět po přihlášení | (SMAppService) |
| Složky | Seznam složek s projekty (+/−, výběr přes `NSOpenPanel`) | `ROOTS` |
| | Vynechat složky | `EXCLUDE` |
| | Limit lokálních souborů mimo git (MB) | `PRECIOUS_MAX_MB` |
| Ochrana | Seznam chráněných projektů s tlačítkem Zrušit | `~/.dormant/chranene.txt` přes `chran`/`odchran` |
| AI | Shrnutí při uspání (zap/vyp) | `AI_SUMMARY` |
| | Model: výběr z `dormant modely` s velikostí a varováním u modelu nad polovinu paměti, „automaticky (model)“ = prázdné; doporučené modely podle paměti Macu a poznámka u Macu pod 12 GB | `OLLAMA_MODEL` |
| | Stav Ollamy: běží / neběží (kontrola `/api/tags`, limit 2 s) | |
| | Složka pro poznámky v Obsidianu (výběr, prázdné = vypnuto) | `OBSIDIAN_DIR` |
| | Tlačítko „Vyzkoušet shrnutí“ na vybraném projektu | `dormant shrnuti` |
| Notifikace | Notifikace z aplikace (zap/vyp) | aplikace + `NOTIFY` |

**Zápis configu** (je to shell skript, který `dormant` načítá přes `.`):

- Zachovat komentáře a pořadí. Pro klíč: nahradit poslední nezakomentovaný řádek `KLIC=…`,
  jinak připojit na konec.
- Hodnoty: čísla jen ověřená celá čísla; text vždy v jednoduchých uvozovkách s escapováním `'` → `'\''`.
  Nikdy nezapisovat `$(…)`, zpětné apostrofy ani nové řádky.
- Zapisovat atomicky (dočasný soubor + přejmenování), pak ověřit `dormant stav --json --rychle`.
  Když selže, vrátit původní soubor a ukázat chybu.

## 6. Notifikace

Aplikace notifikace přebírá od `dormant`: při prvním spuštění (se souhlasem v úvodní obrazovce)
nastaví `NOTIFY=0`, aby nepřicházely dvakrát. Bez aplikace zůstává `NOTIFY=1`.

| Událost | Text | Akce |
|---|---|---|
| Projekt přešel do `soon` | „trainer-app se uspí za 3 dny“ | **Nechat** (`chran`) · **Ukázat** |
| Automat uspal projekty (změna `~/.dormant/posledni-auto.txt` s řádkem „Uspáno:“) | „Uspáno: a, b“ | **Ukázat** |
| Automat nemohl uspat („Nejde uspat:“) | „velky nejde uspat — zobrazit proč“ | **Ukázat** |

- Každý projekt upozornit jen jednou za období `soon` (pamatovat si cestu + `lastActivity` v `UserDefaults`).
- Z notifikace se nikdy neuspává přímo. **Ukázat** otevře okno menu, u `stale` rovnou plán uspání (5.3).

## 7. Obnovování stavu

- Při otevření menu: rychlý stav (`--rychle`), zobrazit hned poslední známá data, pak aktualizovat.
- Každých 6 hodin na pozadí plný stav (s velikostmi), s nízkou prioritou.
- Sledovat `~/.dormant/` přes `DispatchSource`/FSEvents (`registr.tsv`, `posledni-auto.txt`,
  `chranene.txt`) a po změně obnovit stav (s 2 s zpožděním, sloučit opakované změny).
- Po každé akci aplikace obnovit stav.

## 8. Stavy a chyby

| Situace | Chování |
|---|---|
| `dormant` nenalezen | karta „Nainstalovat příkaz“ (4.1) |
| `dormant` starší než přibalený | nenápadný proužek „Aktualizovat příkaz“ |
| Neplatný JSON / chyba příkazu | zachovat poslední data, proužek „Stav se nepodařilo načíst“ + Podrobnosti (stderr) |
| `ROOTS` neexistuje | prázdný stav s odkazem do Nastavení → Složky |
| Žádné projekty | „V ~/Projects nejsou žádné git repozitáře.“ |
| Ollama neběží | v AI záložce červený stav; uspávání funguje dál (bez shrnutí) |
| Probíhá automat (`.zamek`) | měnící akce čekají, text v hlavičce |
| Akce trvá dlouho | žádný časový limit kratší než v 4.3; UI se nesmí zablokovat |

## 9. Testy

### 9.1 Před začátkem: CLI na skutečném Macu

`dormant` byl zatím testován jen na Linuxu. **První úkol:** `bash tests/test_cli.sh` na macOS
(bash 3.2, BSD nástroje). Všechny testy musí projít; každou opravu udělat v `dormant` tak, aby
dál fungoval i na Linuxu.

### 9.2 Automatické testy aplikace (XCTest)

- **Dekódování JSON:** fixtures pro každý `state`, chybějící pole, neznámý stav, prázdný seznam.
- **Zápis configu:** zachování komentářů, nahrazení vs. připojení, escapování `'`, odmítnutí
  nebezpečných hodnot, návrat při chybě ověření.
- **Spouštění příkazů:** falešný skript místo `dormant` (vrací daný kód, stdout, stderr, zpoždění):
  časový limit, kódy 0/1/2, velký výstup, sériová fronta měnících akcí.
- **Integrace:** test, který s dočasným `HOME` založí dva projekty s lokálním bare repem
  (stejně jako `tests/test_cli.sh`), pak přes skutečný `dormant` uspí a probudí jeden projekt
  a ověří stavy v JSON.
- **Notifikace:** logika „upozornit jednou“ (bez skutečného doručení).

### 9.3 Ruční kontrola před vydáním

| # | Scénář | Očekáváno |
|---|---|---|
| 1 | První spuštění bez `dormant` | karta instalace, po instalaci se načtou projekty |
| 2 | Otevření menu se 30 projekty | data do 1 s z mezipaměti, aktualizace do 30 s |
| 3 | Uspat projekt s necommitnutou změnou | „Nejde bezpečně uspat“ s důvodem, nic se nestane |
| 4 | Uspat čistý projekt s `.env` a `*.jks` | plán ukazuje klíče, po uspání je ve Finderu jen cedulka |
| 5 | Probudit z karantény bez internetu | projekt zpět, shrnutí se zobrazí |
| 6 | Probudit po smazání karantény | klon z GitHubu, `.env` a klíče zpět |
| 7 | Cizí soubor v uspané složce | chybová hláška, projekt zůstane uspaný |
| 8 | Notifikace „Brzy uspím“ → Nechat | projekt je chráněný, další notifikace nepřijde |
| 9 | Změna STALE_DAYS v Nastavení | config obsahuje novou hodnotu, komentáře zůstaly, stav se přepočítá |
| 10 | Ollama vypnutá, uspání | proběhne bez shrnutí, AI záložka ukazuje „neběží“ |
| 11 | Spouštění po přihlášení | po restartu je ikona v liště |
| 12 | VoiceOver projde menu | všechny ovládací prvky mají popisky |
| 13 | Tmavý a světlý režim | čitelné v obou |

## 10. Sestavení a vydání

```
brew install xcodegen
cd app
xcodegen generate
xcodebuild -project Dormant.xcodeproj -scheme Dormant -configuration Release -derivedDataPath build
```

- Podpis: Developer ID Application, Hardened Runtime; Team ID z účtu NexusSync Systems.
- Notarizace: jednou `xcrun notarytool store-credentials dormant-notary …` (provede Zdeněk),
  pak `xcrun notarytool submit Dormant.zip --keychain-profile dormant-notary --wait`
  a `xcrun stapler staple Dormant.app`.
- Výstup: `Dormant.dmg` (přes `hdiutil`) v GitHub Release repozitáře `Zdenekdi/dormant`.
- Verze aplikace = verze CLI, kterou přibaluje (1.1.0 → aplikace 1.1.0 build N).

## 11. Postup po etapách

Každá etapa končí zelenými testy a commitem.

| Etapa | Obsah | Hotovo, když |
|---|---|---|
| M0 | `tests/test_cli.sh` na macOS, opravy v `dormant` | všechny testy CLI zelené na Macu (11. 11. 2026: 57/57, bez úprav `dormant`) |
| M1 | XcodeGen projekt, ikona v liště, jen čtení `stav --json` | seznam projektů v sekcích, testy dekódování |
| M2 | Akce: uspat (s plánem), probudit (se shrnutím), chránit | ruční scénáře 3–7 projdou |
| M3 | Notifikace a sledování `~/.dormant` | scénář 8 projde |
| M4 | Nastavení včetně zápisu configu | scénář 9 projde, testy zápisu configu |
| M5 | AI záložka (Ollama, model, Obsidian, vyzkoušet) | scénář 10 projde |
| M6 | Spouštění po přihlášení, podpis, notarizace, DMG | scénáře 11–13 projdou, notarizovaný DMG |

## 12. Akceptační kritéria

- Aplikace nikdy nesmaže ani nepřesune soubor projektu sama; vše přes `dormant`.
- Blokovaný projekt nejde uspat žádnou cestou z UI.
- Uspání i probuzení jdou celé provést bez Terminálu.
- Automat funguje dál bez spuštěné aplikace.
- Žádné tajemství v repozitáři; notarizace přes profil v klíčence.
- `bash tests/test_cli.sh` i testy aplikace jsou zelené.
