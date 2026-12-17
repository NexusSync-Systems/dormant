# dormant

Repozitář: `NexusSync-Systems/dormant` (**veřejný** od 17. 12. 2026, MIT), jediná větev `main`; každá vydaná verze
má tag `vX.Y.Z` (zakládá ho `app/vydej.sh` u ostrého vydání z čistého stromu). Vydání (DMG) jdou do veřejného
`NexusSync-Systems/dormant-releases`. OAuth aplikace „Dormant“ patří organizaci NexusSync-Systems.

Historie do zveřejnění je v soukromém archivu `NexusSync-Systems/dormant-historie`: jeho commity
ani tagy se do veřejného repa nikdy nepushují (je v nich osobní e-mail). Commity tady mají
`user.email` noreply adresu GitHubu (lokální config repa).

Nástroj, který z disku odstraní neaktivní projekty z GitHubu, ale jejich složku nechá
jako rezervaci a umí je vrátit přesně na místo. Autor: Zdeněk (NexusSync Systems).

## Struktura

| Cesta | Co to je |
|---|---|
| `dormant` | příkazový řádek (bash). **Jediné místo s logikou** uspávání, ochran a mazání. |
| `install.sh` | instalace příkazu, `~/.dormant/config`, launchd plánovače a zsh bloku |
| `config.example` | popsané nastavení |
| `tests/test_cli.sh` | 157 testů CLI v dočasném HOME s lokálním „GitHubem“ a napodobeninou Ollamy |
| `tests/test_github.sh` | 120 testů GitHub účtů proti falešnému GitHubu (`tests/fake_github.py`) |
| `tests/spanek-1.1/` | verze 1.1 (`spanek`) pro testy převodu, beze změn kromě příkladu v configu |
| `tests/pisek.sh` | pískoviště pro ruční zkoušení aplikace (projekty v různých stavech, dočasné HOME) |
| `docs/APP-SPEC.md` | zadání aplikace v liště (SwiftUI) |
| `docs/RENAME-SPEC.md` | přejmenování spanek → dormant a převod instalace (verze 1.2) |
| `docs/GITHUB-SPEC.md` | zadání GitHub účtů (etapy G0–G6) |
| `docs/DISK-SPEC.md` | zadání uspání na externí disk (etapy D0–D5, zatím neimplementováno) |
| `branding/` | zdroje loga; katalog pro aplikaci je v `app/Dormant/Resources/Assets.xcassets` |
| `app/` | aplikace v liště (vzniká podle zadání) |

## Příkazy

```
bash tests/test_cli.sh
bash tests/test_github.sh
./dormant stav --json --rychle
```

## Pravidla

- **Logika patří do `dormant`, ne do aplikace.** Aplikace jen volá příkazy a čte `dormant stav --json`.
  Když aplikace potřebuje něco nového, přidej to do CLI (s testem) a aplikace to zavolá.
- `dormant stav --json` je rozhraní: pole jen přidávej, nikdy je nepřejmenovávej ani nemaž.
- `dormant` musí běžet v **bash 3.2** (výchozí na macOS): žádné `declare -A`, `mapfile`, `${x,,}`,
  `|&`; prázdná pole pod `set -u` nerozbalovat. Kód musí fungovat s BSD i GNU `date`, `stat`, `tar`.
- Po každé změně `dormant` spusť `bash tests/test_cli.sh` a `bash tests/test_github.sh`; nový chování = nový test.
- **Nikdy nespouštěj `uspi`, `probud`, `auto --apply` ani `chran` na skutečných projektech v `~/Projects`**
  bez výslovného souhlasu. Pro zkoušky vždy dočasné `HOME` (viz `tests/test_cli.sh`).
- Příkazy pro Zdeňkův Terminál: zsh, bez komentářů `# …` na stejném řádku.
- Tajemství (Apple ID, hesla, notarizační údaje) nikdy do repa ani do souborů; notarizace přes
  profil v klíčence (`xcrun notarytool store-credentials`).

## Převod z verze 1.1 (`spanek`)

- Převod dělá `dormant` sám při každém spuštění (kromě `verze` a `napoveda`) a `install.sh`
  přes `dormant prevod`. **I čtecí `dormant stav` ve skutečném HOME tedy přejmenuje
  `~/.spanek`** — pro zkoušky vždy dočasné `HOME`.
- Pořadí: značka `.prevod` → přesun složky → symlink → metadata → cedulky → smazat značku.
  Každý krok musí jít zopakovat, přerušený převod dokončí další spuštění.
- Cedulku spícího projektu hledej vždy přes `cedulka` / `spi` a cesty z ní čti přes
  `meta_cesta`: nepřevedená `.spanek` musí jít přečíst i probudit.
- Testy nikdy nevolají skutečný `launchctl` (v `PATH` je napodobenina).
- Starý název smí být jen v převodu, jeho testech, CHANGELOGu a zpětné kompatibilitě.
  Od verze 1.5 se starý název nezakládá: `install.sh` příkaz `spanek` nevytvoří a `uklid_stary_nazev`
  smaže odkaz `~/.local/bin/spanek → dormant` i symlink `~/.spanek`. Symlink `~/.spanek` vzniká
  a zůstává jen, dokud je nainstalovaná verze 1.1 (`stara_instalace`: její plánovač nebo skutečný
  příkaz `spanek`), jinak by si starý automat založil prázdnou `~/.spanek`. Maže se jen náš symlink.

## GitHub účty (v `dormant`)

- Každý git příkaz, který mluví se vzdáleným repem, jde přes `gvzd` po `priprav_pristup`
  (nebo `priprav_pristup_projektu`). Přidává přepínače `-c` jen pro ten příkaz; do `.git/config`
  projektu ani do globálního gitu se nic nezapisuje.
- Bez účtu pro daného hostitele se nesmí změnit nic: platí nastavení uživatele.
- Token čte jen `token_uctu` přes `dormant-credential`, nikdy přes `security` (proč: GITHUB-SPEC 3.4).
  Do `curl` jde přes stdin (`-K -`), nikdy v argumentech, logu ani souboru.
- `DORMANT_TEST_TOKEN_FILE` a nešifrované http platí jen s `DORMANT_TEST=1`.
- Blokace z `kontrola` mají kód (`block kód "text" [data]`); `uspi --zkouska --json` je vydá
  v `blockers` a aplikace podle kódů nabízí akce. Nové blokace = nový kód, nikdy nemazat starý.
- `--pushnout` a `--zalozni-vetev` řeší jen blokace `unpushed_branch`, `unpushed_tag` a `dirty`;
  když je jiná, nepošle se nic. Před pushem `kontrola_odeslani` (tajemství, soubory nad 50 MB)
  a push jde jedním `--atomic`, nikdy s `--force` ani `+refspec`. Záložní commit vzniká
  přes dočasný index (`strom_pracovni`), pracovní složky ani indexu uživatele se nedotkne.
  Z automatu (`auto`, `--auto`, `DORMANT_AUTOMAT=1`) jsou oba přepínače chyba.
- `zaloz-repo` (G4) jen pro projekt bez remote: název ze složky bez diakritiky (`nazev_repa`),
  vlastník = login účtu nebo organizace z `organizace.tsv`, předem kontrola, že repo neexistuje,
  a `kontrola_odeslani` celé historie. Výchozí **soukromé**. POST jde přes `api_get` (tělo
  souborem, token stdinem). Po založení `origin`, přiřazení účtu a jeden `--atomic` push všech
  větví a tagů. Z automatu chyba. V aplikaci se po založení plán načte znovu a uspání
  potvrzuje uživatel zvlášť (vidí, co půjde do trezoru).
- `repozitare --json` (G5) čte `/user/repos` všech účtů (stránkování přes `api_stranky`),
  každé repo jednou, a podle adres projektů (i spících z cedulky) doplní `localPath`/`localState`.
  Účet s chybou je jen `state` v `accounts`, ne chyba příkazu. `naklonuj` nikdy nepřepíše
  existující složku; po chybě nenechá rozpracovaný klon. Aplikace drží seznam v mezipaměti
  1 h (`RepozitareNaGitHubu`) a načítá ho až po rozbalení sekce Na GitHubu.
- Omezení organizace (G6): `api_get` vrací 7 (OAuth App access restrictions, podle textu
  odpovědi) a 8 (SAML SSO, hlavička `X-GitHub-SSO`, adresa v `API_SSO_URL`). Blokace
  `org_restricted` (`data.adminUrl`, `requestUrl`) a `sso_required` (`data.url`) vzniknou při
  výběru účtu přes API i po selhaném fetch (`omezeni_projektu`). Aplikace otevírá jen http(s)
  odkazy z `data` (`RadaKBlokaci.odkaz`).
- GitHub Enterprise Server: `dormant` je na hostiteli nezávislý (API `https://H/api/v3`).
  Aplikace drží Client ID serverů v `~/.dormant/servery.tsv` (`SeznamServeru`, jen aplikace)
  a nové přihlášení k účtu jde vždy na jeho server.
- „Nejde ověřit“ (síť, limit, Klíčenka) není „nemá přístup“: obojí uspání zablokuje, ale hláška
  musí říct pravdu. Ruční přiřazení v `prirazeni.tsv` (`rucne`) `dormant` nikdy nepřepíše.

### Účty v aplikaci

- `~/.dormant/ucty.tsv` píše jen aplikace (`SeznamUctu`), `dormant` ho čte. Skutečný stav účtů dává
  `dormant ucty --json`; do souboru se ukládá jen jisté `ok` a `login_required`, ne výpadek sítě.
- Token zná aplikace jen během přihlášení a hned ho předá Klíčence (`Klicenka`). Číst ho umí jen
  `dormant-credential`. Jeho identifikátor `eu.nexusstack.dormant.credential` ani tým se
  **nesmí změnit**, jinak automat uložené tokeny nepřečte; hlídá to `vydej.sh`.
- Ladicí sestavení (ad hoc podpis) token z Klíčenky přes nástroj nepřečte. Přihlášení zkoušej
  `bash tests/pisek.sh --github` (falešný GitHub, tokeny v souboru), se skutečným účtem jen
  podepsanou aplikaci z `app/vydej.sh`.
- `install.sh` z aplikace kopíruje `dormant-credential` do `~/.local/bin`, z repa ne.

## Jazyk (`docs/EN-SPEC.md`)

- Jazyk hlášek `dormant`: `DORMANT_LANG` → `UI_LANGUAGE` v configu → první podporovaný jazyk
  z `defaults read -g AppleLanguages` (jako macOS u aplikací), jinak angličtina. **`LANG` jazyk
  neřídí** (na Macu bývá `en_US` i u Čechů). Aplikace předává `DORMANT_LANG` podle
  `Bundle.preferredLocalizations` (`Jazyk.aplikace()`), takže okno a hlášky CLI mluví stejně.
- Každá hláška CLI pro uživatele: `t "česky" "English"`, vždy obě varianty (hlídá test).
  JSON se nepřekládá: kódy a pole zůstávají, aplikace rozhoduje podle kódů.
- Testy (`test_cli`, `test_github`) běží s `DORMANT_LANG=cs`; jazykové testy podstrkují
  napodobeninu `defaults`.
- Aplikace čte některé textové výstupy podle předpon (`PlanUspani`, `VysledekProbuzeni`,
  `HlaseniAutomatu`). Automat píše v jazyce svého prostředí, ne aplikace, takže **předpony
  musí parser znát česky i anglicky**; když se změní text s předponou v `dormant`, uprav
  parser i `AnglickyVystupTests`. Cedulka DORMANT.md je vždy dvojjazyčná.
- Aplikace: String Catalog `Localizable.xcstrings`, zdroj čeština. Nové texty z kódu doplní
  `app/preklady.sh` (`--kontrola` skončí 1, když chybí anglický překlad). `JazykTests`
  hlídá, že každý klíč katalogu má hotový anglický překlad se stejnými značkami (`%@`, `%lld`).
- Do katalogu se dostane jen literál v `Text`/`Button`/`.help`/`.accessibilityLabel`
  (`LocalizedStringKey`). Text v parametru typu `String` (titulek okna, `ceka`, `prubeh`,
  `nazev` sekce…) piš jako `String(localized: "…")`. **Věty nespojuj přes `+`** a neskládej
  z kusů: piš celé věty (i dvě větve ternáru), angličtina má jiný slovosled.
- V jádře (`app/Jadro`) vždy `String(localized: "…", bundle: Lokalizace.balicek, locale:
  Lokalizace.locale)` — jádro běží i v testech, kde hlavní balíček katalog nemá. Testy jsou
  česky, anglicky jen s `Lokalizace.vynucenyJazyk = .en` (vrátit v `tearDown`). Množná čísla
  jako varianty v katalogu, ne `switch` v kódu. Předpony pro čtení výstupu CLI zůstávají
  literály; `JazykTests` hlídá, že jinde v jádře český text mimo `String(localized:)` není.

## Aplikace v liště (`app/`)

Projekt se generuje z `app/project.yml`, `Dormant.xcodeproj` se do repa necommituje.

```
cd app && xcodegen generate
xcodebuild -project Dormant.xcodeproj -scheme Dormant -configuration Debug -derivedDataPath build test
```

- `app/Jadro/` se kompiluje do aplikace **i do testů**, takže testy jádra běží bez
  hostitelské aplikace. UI je v `app/Dormant/`, testy v `app/Tests/`.
- Fixtures v `app/Tests/Fixtures/` jsou skutečné výstupy `dormant stav --json`
  z `KEEP=1 bash tests/test_cli.sh` (cesty nahrazené za `/Users/test/...`) plus ručně
  zkažené případy. Když se do JSON přidá pole, přidej ho i do fixtures.
- Aplikace volá `dormant` jen přes `DormantCLI` — polem argumentů, nikdy shell řetězcem.
- Měnící akce (`uspi`, `probud`, `chran`, `odchran`) jdou přes `SerialovaFronta` a čekají,
  dokud existuje `~/.dormant/.zamek`. O tom, co se smí, rozhoduje **návratový kód**
  (0 jde, 2 blokováno, 1 chyba), nikdy text výstupu.
- `HOME` se čte z prostředí (`DormantCLI.vychoziDomov()`), ne z `NSHomeDirectory()`,
  aby šlo aplikaci spustit v pískovišti. Mezipaměť stavu jde za tímhle domovem.
- Ruční zkoušení: `bash tests/pisek.sh` — založí dočasné HOME s projekty ve všech
  stavech a spustí v něm aplikaci. **Nikdy nezkoušej akce na `~/Projects`.**
- Do `~/.dormant/config` se zapisuje jen přes `ZapisConfigu`: nahradí **poslední
  nezakomentovaný** řádek `KLIC=…`, text dá do jednoduchých uvozovek, odmítne `$(…)`,
  zpětné apostrofy a nové řádky, zapíše atomicky a pak ověří `dormant stav --json --rychle`
  — když to selže, vrátí původní soubor.
- Notifikace: rozhodování je v `PlanovacOznameni` (jádro, otestované), doručení
  v `SystemoveOznameni` (aplikace). Z notifikace se nikdy neuspává — jen `chran`
  a zobrazení. Každý projekt jen jednou za období, klíč je cesta + `lastActivity`.
- Nastavení se otevírá **vlastním oknem přes `Okna`**, ne scénou `Settings`
  a `SettingsLink`. Aplikace je LSUIElement, takže okno ze scény `Settings`
  zůstane za ostatními a kliknutí vypadá, jako by se nic nestalo. Každé okno
  aplikace musí po otevření zavolat `NSApp.activate` (to `Okna` dělá).
- Každá `Image(systemName:)` v UI musí mít `.accessibilityLabel(…)`, nebo
  `.accessibilityHidden(true)`, když je to jen ozdoba vedle textu — jinak
  VoiceOver přečte „image“. Hlídá to `PristupnostTests` čtením zdrojů:
  vykreslený strom pro VoiceOver se z testu přečíst nedá, SwiftUI ho postaví
  teprve pro odečítač obrazovky.
- Ikona v liště je `MenuBarIcon` z katalogu a kreslí ji `IkonaListy` (pulzuje průhledností).
  Zdrojové SVG nesmí používat masky: macOS je rastruje v nízkém rozlišení.
- Do menu (šířka 360 px, odsazení 12 px) se musí vejít řádky tlačítek —
  `PatickaMenu` i `TlacitkaInstalace` mají na šířku test, jinak se popisky
  usekávají. Když se tam tlačítka nevejdou, patří na druhý řádek.
- `Sledovac` hlídá složku i jednotlivé soubory v `~/.dormant` (soubory se přepisují
  na místě i přes `mv`) a slučuje změny do jednoho obnovení.
- Nastavení aplikace **nečte config**, bere hodnoty ze `dormant stav --json` (`settings`)
  a zapisuje je přes `ZapisConfigu`. Když Nastavení potřebuje novou hodnotu, přidej
  ji do `settings` v `cmd_stav_json` (s testem), ne do rozboru configu v aplikaci.
- `ROOTS`, `EXCLUDE` a `PROTECT` dělí `dormant` podle mezer, takže **cesta s mezerou
  se do nich uložit nedá** — `ZapisConfigu.seznam` ji odmítne s vysvětlením.
  Kdyby to bylo potřeba, je to změna v CLI (jiný oddělovač), ne v aplikaci.
- `protectedBy` v JSON říká, čím je projekt chráněný (`list`/`keep`/`pattern`).
  Zrušit z aplikace jde jen `list`.
- Stav Ollamy a seznam modelů dává `dormant modely` (JSON). Pravidla jsou **jen v CLI**
  (`VYBER_PY`), aplikace se Ollamy neptá sama: embedding modely (`embed` v názvu, rodina
  `*bert`) se přeskočí; „automaticky“ = doporučený nainstalovaný model, jinak první, který
  zabere nejvýš polovinu paměti Macu, jinak nejmenší. Paměť (`memoryGB`), doporučené modely
  (`recommended`, podle paměti) a velikosti (`modelInfo`) dává CLI, věty k nim `RadyAI` v jádře. `dormant modely` vrací kód 0 i když Ollama neběží,
  aby to šlo v UI ukázat jako stav, ne jako chybu.
- Spouštění po přihlášení: rozhodování je v `Prihlaseni` (jádro, otestované),
  registrace přes `SMAppService.mainApp` v `SystemovePrihlaseni` (aplikace).
  **Testy nikdy nevolají skutečné `SMAppService`** — jen `FalesnePrihlaseni`,
  aby se uživateli nepřehrabovaly položky při přihlášení. Stav se po přepnutí
  vždy znovu přečte od systému, ne z toho, co jsme chtěli nastavit.
- Vydání dělá `app/vydej.sh`: podpis Developer ID (identitu si najde v klíčence,
  jde přebít `DORMANT_IDENTITA`), Hardened Runtime, notarizace, pak DMG.
  K notarizaci se přihlašuje buď **API klíčem** z App Store Connect
  (`DORMANT_NOTARY_KLIC` = cesta k `.p8`, `DORMANT_NOTARY_KLIC_ID`, u týmového
  klíče i `DORMANT_NOTARY_ISSUER`), nebo **profilem v klíčence**
  (`DORMANT_NOTARY_PROFIL`, výchozí `dormant-notary`). Hodnoty smí být v prostředí
  nebo v `~/.dormant/vydej.conf`, **nikdy v repozitáři** — skript cestu do repa
  odmítne a práva volnější než 600 vytkne. Přístup se ověřuje **před sestavením**;
  když chybí, skript skončí kódem 2 a vypíše oba způsoby, jak ho založit.
  Zkouška bez notarizace: `./vydej.sh --bez-notarizace`.
- `vydej.sh` běží se `set -o pipefail`: `notarytool submit --wait` skončí kódem 0
  i při `status: Invalid`, takže se **čte stav**, ne návratový kód, a při zamítnutí
  si skript stáhne od Applu log s důvodem. Release se staví
  s `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO` — jinak Xcode přibalí ladicí
  `com.apple.security.get-task-allow` a Apple aplikaci nenotarizuje; skript to
  kontroluje ještě před odesláním.
- `MARKETING_VERSION` v `app/project.yml` se musí rovnat verzi přibaleného
  `dormant` (zadání 10); `vydej.sh` to kontroluje a jinak vydání nedovolí.
- Aktualizace: **Sparkle** (pevná verze v `project.yml`). Stav a texty jsou v jádře
  (`Aktualizace`, otestované s `FalesnyAktualizator`), Sparkle jen v `SparkleAktualizator`.
  **Testy Sparkle nikdy nespouštějí.** Nalezenou aktualizaci z kontroly na pozadí aplikace
  neukazuje oknem, ale proužkem v menu (gentle reminders); okno Sparklu jde přes
  `Okna.cizeOknoOtevreno`, aby nezůstalo za ostatními.
- `CFBundleVersion` = `MARKETING_VERSION` (Sparkle podle ní porovnává). Seznam verzí
  `appcast.xml` je asset každého vydání v `dormant-releases` (`…/releases/latest/download/appcast.xml`),
  vyrábí ho `vydej.sh` přes `app/appcast.py` z CHANGELOGu a podepisuje klíčem EdDSA
  z Klíčenky (účet `eu.nexusstack.dormant`). Poznámky jsou česky (CHANGELOG) i anglicky
  (`RELEASE-NOTES.md`, `xml:lang`); `vydej.sh` bez obou sekcí verze nezačne. `appcast.py`
  běží pod `/usr/bin/python3` (3.9): žádné vnořené f-řetězce. Aplikace chce podepsaný seznam i DMG
  (`SURequireSignedFeed`, `SUVerifyUpdateBeforeExtraction`). **Klíč se nesmí ztratit ani
  vyměnit** (veřejná část je `SUPublicEDKey`), jinak stávající instalace nic nového nepřijmou;
  `vydej.sh` jeho shodu ověřuje před sestavením. Do vydání se nahrávají `Dormant.dmg`
  a `appcast.xml` z `app/vydej/vydani-<verze>/` beze změny.
- `vydej.sh` přepodepisuje části Sparklu (XPC, Autoupdate, Updater.app) identitou
  Developer ID s Hardened Runtime a pak znovu aplikaci; jinak by notarizace neprošla.
- Zkouška aktualizace naostro: `DORMANT_TEST=1 DORMANT_FEED_URL=http://127.0.0.1:…/appcast.xml`
  přesměruje Sparkle na lokální server (`DORMANT_STAHOVANI` ve `vydej.sh` dá do appcastu
  lokální adresu DMG). Předvolby Sparklu (`SU*` v `eu.nexusstack.dormant`) po zkoušce smaž.
