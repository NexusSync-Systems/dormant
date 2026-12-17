<p align="center"><img src="branding/icon-1024.png" width="160" alt="Dormant"></p>

<h1 align="center">Dormant</h1>

**Dormant** — Free up disk space. Keep every project one click away.

Dormant puts inactive Git projects to sleep: it frees their disk space, keeps your secrets
and local files safe, and restores everything exactly where it was with a single click.

<p align="center"><img src="docs/img/menu.png" width="406" alt="Dormant menu: projects sleeping soon, asleep and active, 7.4 GB freed"></p>

---

Projekty, na kterých se dlouho nepracovalo, zmizí z disku, ale jejich složka zůstane
jako rezervace s cedulkou. Jedním příkazem (nebo dvojklikem ve Finderu) se vrátí
přesně na stejné místo, včetně lokálních souborů, které na GitHubu nejsou.

## Stažení

Podepsaná aplikace je ke stažení ve veřejném repozitáři
[NexusSync-Systems/dormant-releases](https://github.com/NexusSync-Systems/dormant-releases/releases/latest).
Tady je zdrojový kód; hotová aplikace a aktualizace jsou v `dormant-releases`.

## Instalace

```
cd ~/Downloads/dormant
chmod +x install.sh dormant
./install.sh
```

Pak otevři nový terminál a zkus `dormant stav`.

Dormant mluví česky nebo anglicky podle prvního z preferovaných jazyků Macu, který umí
(jinak anglicky). Příkaz jde přepnout `UI_LANGUAGE=cs|en` v `~/.dormant/config` nebo
proměnnou `DORMANT_LANG`; aplikace se řídí Nastavením systému → Obecné → Jazyk a oblast → Aplikace.

- `./install.sh --bez-planovace` nainstaluje bez automatického uspávání.
- `./install.sh --odinstalovat` vše odebere; trezor `~/.dormant` nechá.

### Přechod z verze 1.1 (`spanek`)

Stačí spustit `./install.sh`. Složka `~/.spanek` se přejmenuje na `~/.dormant`, spící projekty
dostanou nové cedulky, plánovač a zsh blok se vymění a nic se nesmaže. Od verze 1.5 příkaz `spanek`
po instalaci zmizí a symlink `~/.spanek` zůstane jen, dokud je verze 1.1 ještě nainstalovaná. Soubory `.spanek-keep`
a `.spanek-regen` v repozitářích platí dál.

## Příkazy

| Příkaz | Co dělá |
|---|---|
| `dormant stav` | přehled projektů v `~/Projects`: aktivní, brzy k uspání, spící, chráněné, velikosti |
| `dormant kontrola trainer-app` | jestli jde projekt bezpečně uspat a co tomu brání (nic nemění) |
| `dormant uspi trainer-app` | ukáže plán a po potvrzení uspí (`--zkouska` jen ukáže) |
| `dormant uspi trainer-app --pushnout` | pošle na GitHub nepushnuté větve a tagy a uspí (nikdy `--force`, po kontrole tajemství) |
| `dormant uspi trainer-app --zalozni-vetev` | rozdělanou práci uloží do větve `dormant/zaloha-…` na GitHubu a uspí |
| `dormant repozitare` | repozitáře připojených účtů a které z nich máš na disku |
| `dormant naklonuj NexusSync-Systems/nexus-backend` | stáhne repo do první složky s projekty (existující složku nepřepíše) |
| `dormant zaloz-repo napad --vlastnik muj-ucet` | projektu bez GitHubu založí soukromé repo (`--verejne`, `--nazev`) a pošle do něj větve |
| `dormant probud trainer-app` | vrátí projekt zpět |
| `dormant seznam` | všechny spící projekty a jejich GitHub |
| `dormant chran muj-projekt` | nikdy automaticky neuspávat (`dormant odchran` zruší) |
| `dormant shrnuti trainer-app` | AI shrnutí „kde jsem skončil“, i bez uspání |
| `dormant auto` | co by automat udělal (s `--apply` to opravdu provede) |

Projekt jde zadat názvem složky v `~/Projects` nebo cestou (`.`).

## Jak to chrání data

Projekt se uspí, jen když projde všemi kontrolami. Jinak ho nechá být a řekne proč:

1. Žádné necommitnuté ani nesledované soubory, žádný `git stash`.
2. Každá lokální větev i každý tag je na GitHubu (ověřeno čerstvým `git fetch`; bez internetu se nic nemaže).
3. Žádné další git worktree, vnořené repozitáře, nenahrané submoduly ani LFS soubory.
4. Lokální soubory mimo git (v `.gitignore`) se rozdělí na:
   - **build a závislosti** (`node_modules`, `build`, `.dart_tool`, `Pods`, `.gradle`, `.venv`…) → smažou se, jdou znovu vytvořit,
   - **všechno ostatní** (`.env`, `*.jks`, `key.properties`, `google-services.json`, `local.properties`…) → zabalí se do trezoru `~/.dormant/trezor` a ověří se, že archiv obsahuje stejný počet souborů. Klíče se navíc vypíšou jménem.
5. Pokud je lokálních souborů mimo git víc než 200 MB (modely, datasety), projekt se neuspí. Když jde o něco, co se dá znovu stáhnout, přidej název složky do `.dormant-regen` v repu.
6. Uložené git nastavení a vlastní hooky se při probuzení vrátí.
7. **Karanténa:** uspaný projekt se 7 dní jen přesune do `~/.dormant/karantena`. Do té doby je probuzení okamžité a bez internetu. Teprve potom se smaže. Build a závislosti se mažou hned, takže většina místa se uvolní okamžitě.

Ochrana před uspáním: `dormant chran <projekt>`, soubor `.dormant-keep` v repu (commitni ho) nebo `PROTECT` v nastavení.

## Automatické uspávání

Plánovač běží každý den v 10:07 (když Mac spí, proběhne po probuzení).

- Projekt bez jakékoli změny 27 dní dostane notifikaci „Brzy uspím“.
- Uspí se nejdřív po 30 dnech nečinnosti **a** aspoň 3 dny po upozornění. Po instalaci se tedy nic neuspí dřív než za 3 dny.
- Nečinnost = žádný commit, checkout, pull ani změna souboru (build složky se nepočítají).
- Projekt, který nejde uspat, ohlásí jednou a dál ho přeskakuje.
- Přehled posledního běhu: `~/.dormant/posledni-auto.txt`, historie: `~/.dormant/dormant.log`.

## AI shrnutí „kde jsem skončil“

Při uspání lokální model v Ollamě projde poslední commity, nejčastěji měněné soubory a `TASKS.md`, `TODO.md`, `CLAUDE.md` a `README.md`. Pak napíše krátkou poznámku ve třech částech: **Stav**, **Poslední práce** a **Rozdělané a další kroky**. Kód neopustí Mac.

Poznámka se uloží:
- do `DORMANT.md` v uspané složce,
- do trezoru, odkud se vypíše při probuzení,
- do Obsidianu jako `~/Vault/Dormant/<projekt>.md` se stavem spí/probuzen ve vlastnostech.

Když Ollama neběží, projekt se uspí normálně, jen bez poznámky. Model se dá vybrat v nastavení (`OLLAMA_MODEL`), jinak se použije první nainstalovaný.

## Uspaná složka

```
~/Projects/trainer-app/
  DORMANT.md          co tu bylo, odkud a jak to vrátit
  Probudit.command   dvojklik ve Finderu = probuzení
  .dormant            údaje pro probuzení (URL, větev, commit, trezor)
  AGENTS.md, CLAUDE.md  cedulka pro AI asistenty: projekt spí, nic tu neměň, jak ho probudit
```

V terminálu se po `cd` do spící složky ukáže připomínka. Do uspané složky nic neukládej; probuzení by jinak odmítlo cizí soubory přepsat.

## Nastavení

`~/.dormant/config`: počet dní, karanténa, limit, složky s projekty, ochrana. Všechny volby jsou v souboru popsané.

## Kde co je

| Cesta | Obsah |
|---|---|
| `~/.local/bin/dormant` | příkaz |
| `~/.dormant/config` | nastavení |
| `~/.dormant/trezor/` | zálohy lokálních souborů (oprávnění jen pro tebe) |
| `~/.dormant/karantena/` | uspané projekty před smazáním |
| `~/Library/LaunchAgents/eu.nexusstack.dormant.plist` | denní plánovač |

Trezor zálohuj (Time Machine). Obsahuje kopie `.env` a klíčů; podpisové klíče měj dál i v `~/.release-keys`.

## Pro vývoj

- `bash tests/test_cli.sh` spustí 157 testů v dočasné složce (skutečných projektů se nedotkne).
- `bash tests/test_github.sh` spustí 120 testů GitHub účtů proti falešnému GitHubu na tomhle počítači.
- Aplikace v liště: `cd app && xcodegen generate && xcodebuild -project Dormant.xcodeproj -scheme Dormant -configuration Debug -derivedDataPath build test` (268 testů).
- Vydání aplikace (podpis, notarizace, DMG, podepsaný `appcast.xml` pro aktualizace): `app/vydej.sh`.
  Poznámky k vydání: česky v `CHANGELOG.md`, anglicky v `RELEASE-NOTES.md` (bez obou sekcí
  `vydej.sh` nezačne).
- `dormant stav --json` je strojový výstup pro aplikace; pole se jen přidávají.
- Zadání aplikace v liště: `docs/APP-SPEC.md`, pravidla pro Claude Code: `CLAUDE.md`.

## Licence

MIT, viz [LICENSE](LICENSE). Název „Dormant“ a logo licence nepokrývá: odvozená verze
musí mít jiný název a ikonu.

MIT, see [LICENSE](LICENSE). The name “Dormant” and the logo (`branding/`, the app icon)
are not covered by the license: forks must use a different name and icon.
