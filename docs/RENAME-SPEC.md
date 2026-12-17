# Zadání: přejmenování Spánek → Dormant (verze 1.2.0)

Verze zadání 1.0 · 14. 12. 2026 · dělá se **před** `docs/GITHUB-SPEC.md` (etapa R, pak G0–G6)

## 1. Cíl

Aplikace i příkaz se jmenují **Dormant**. Stávající instalace (Zdeňkův Mac) se převede
sama a nic se neztratí: spící projekty jdou probudit, nastavení, trezor a karanténa zůstanou.

UI zůstává zatím **česky** (slovesa „uspat“, „probudit“, „spí“ beze změny). Mění se jen název
produktu a technické identifikátory. Anglická lokalizace je samostatný krok později.

## 2. Názvy

| Co | Dnes | Nově |
|---|---|---|
| Název aplikace (Info.plist, menu, okna, notifikace, texty) | Spánek | **Dormant** |
| Příkaz | `spanek` | **`dormant`** (`spanek` zůstane jako symlink na jednu verzi) |
| Datová složka | `~/.spanek` | **`~/.dormant`** |
| Proměnná prostředí | `SPANEK_HOME` | `DORMANT_HOME` (`SPANEK_HOME` dál funguje jako záloha) |
| Cedulka ve spící složce | `.spanek`, `SPANEK.md` | `.dormant`, `DORMANT.md` (`Probudit.command` zůstává) |
| Metadata v trezoru | `spanek.info` | `dormant.info` |
| Soubor v repu proti uspání | `.spanek-keep`, `.spanek-regen` | `.dormant-keep`, `.dormant-regen` (staré se dál čtou) |
| launchd | `eu.nexusstack.spanek` | `eu.nexusstack.dormant` |
| zsh blok | `# >>> spanek >>>` | `# >>> dormant >>>` |
| Bundle ID aplikace / testů | `eu.nexusstack.spanek.app` / `.tests` | `eu.nexusstack.dormant` / `eu.nexusstack.dormant.tests` |
| Xcode projekt, cíle, složka | `Spanek`, `SpanekTests`, `app/Spanek` | `Dormant`, `DormantTests`, `app/Dormant` |
| Klíčenka (GitHub tokeny) | `eu.nexusstack.spanek.github` | `eu.nexusstack.dormant.github` |
| Obsidian | `~/Vault/Spánek` | `~/Vault/Dormant` |
| Vydání | `Spanek-1.1.0.dmg` | `Dormant-1.2.0.dmg` |
| GitHub OAuth App | – | **Dormant**, Client ID `Ov23liC5qMbmRjs55bMt` |

Interní názvy ve Swiftu a bashi (`SpanekCLI`, `cmd_uspi`, …) přejmenuj tam, kde jsou vidět
navenek nebo matou; české názvy funkcí a souborů v kódu mohou zůstat.

## 3. Převod stávající instalace

Provádí `dormant` při každém spuštění (rychlá kontrola) a `install.sh`. Musí být **idempotentní**
a bezpečný při přerušení.

1. Když existuje `~/.spanek` (skutečná složka) a neexistuje `~/.dormant`:
   - `mv ~/.spanek ~/.dormant`,
   - ve všech metadatech přepsat absolutní cesty `…/.spanek/` → `…/.dormant/`:
     `trezor/*/spanek.info` (a přejmenovat na `dormant.info`), `karantena/*.meta`,
     `registr.tsv`, `kandidati.tsv`, `config` (jen řádky s cestou do `.spanek`),
   - vytvořit symlink `~/.spanek → ~/.dormant` (odstraněn ve verzi 1.5: od ní vzniká jen tehdy, když
     je verze 1.1 ještě nainstalovaná, a smaže se, jakmile není; viz `uklid_stary_nazev`).
2. Spící projekty: pro každou složku v `ROOTS` s `.spanek`:
   - přepsat v ní cesty jako v bodě 1, uložit jako `.dormant`, smazat `.spanek`,
   - `SPANEK.md` přegenerovat jako `DORMANT.md`, `Probudit.command` přegenerovat
     (volá `dormant probud .`).
   - **Čtení musí fungovat i bez převodu:** `probud` a `stav` přijmou `.spanek` i `.dormant`
     a cesty do `~/.spanek` přeloží na `~/.dormant`.
3. `install.sh`: odregistrovat a smazat `eu.nexusstack.spanek.plist`, odstranit starý zsh blok,
   nainstalovat `~/.local/bin/dormant` + symlink `~/.local/bin/spanek → dormant`,
   zaregistrovat `eu.nexusstack.dormant`.
4. Obsidian: když existuje `~/Vault/Spánek` a ne `~/Vault/Dormant`, přejmenovat;
   `OBSIDIAN_DIR` v configu, který ukazuje na starou složku, upravit.
5. Aplikace (jiné bundle ID = jiné `UserDefaults`, přihlášení i oznámení):
   - při prvním spuštění jednou přenést klíče z `UserDefaults(suiteName: "eu.nexusstack.spanek.app")`,
   - zaregistrovat spouštění po přihlášení znovu, pokud ho stará aplikace měla zapnuté,
   - úvodní obrazovka znovu požádá o oznámení (nelze přenést),
   - když najde `/Applications/Spanek.app`, nabídne její odstranění (jen po kliknutí, přes Koš).

## 4. Logo

V repu je `branding/`:

- `icon.svg` – zdroj ikony aplikace, `icon-1024.png` pro web a README,
- `menubar.svg` – zdroj ikony do lišty (šablona, černá na průhledné),
- `Assets.xcassets/` – hotový katalog: `AppIcon` (všechny velikosti pro macOS) a
  `MenuBarIcon` (vektor, template).

Úkoly:

- přesunout `Assets.xcassets` do `app/Dormant/Resources/`, v `project.yml` nastavit
  `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`,
- ikona v liště: `Image("MenuBarIcon")` jako šablona (`.renderingMode(.template)`) místo
  SF Symbolu `moon.zzz`; počet projektů „brzy k uspání“ vedle ní zůstává, animace při běžící
  akci řešit průhledností ikony,
- ikonu použít i v DMG (`vydej.sh`) a v úvodní obrazovce,
- README: ikona nahoře, název Dormant a anglický popis:

  > **Dormant** — Free up disk space. Keep every project one click away.
  >
  > Dormant puts inactive Git projects to sleep: it frees their disk space, keeps your secrets
  > and local files safe, and restores everything exactly where it was with a single click.

## 5. GitHub zadání

V `docs/GITHUB-SPEC.md` platí nový název a Client ID z tabulky v kapitole 2.
OAuth App má **vypnuté** „Expire user access tokens“ a zapnutý Device Flow.

## 6. Testy

- Celá stávající sada `tests/test_cli.sh` projde po přejmenování (volá `dormant`).
- Nový test převodu: v dočasném HOME nainstalovat **verzi 1.1** (`git show 43bde02:spanek`
  nebo poslední commit před přejmenováním), uspat jeden projekt do karantény a jeden bez ní,
  pak spustit `install.sh` nové verze a ověřit:
  - `~/.dormant` existuje, `~/.spanek` je symlink, cesty v metadatech ukazují do `.dormant`,
  - obě spící složky mají `.dormant` a `DORMANT.md`, žádné `.spanek`,
  - oba projekty jdou probudit (z karantény i z GitHubu) včetně `.env`,
  - druhé spuštění převodu nic nezmění (idempotence),
  - příkaz `spanek` (symlink) funguje.
- Test čtení bez převodu: složka s ručně vloženou starou `.spanek` jde probudit.
- `grep -ri 'spanek\|spánek'` v repu: povolené výskyty jen v převodu, testech převodu,
  CHANGELOGu a symlinku – vypsat ve shrnutí.
- Testy aplikace zelené, aplikace se sestaví a v pískovišti (`tests/pisek.sh`) ukáže novou ikonu.

## 7. Hotovo, když

- `Dormant-1.2.0.dmg` je podepsané a notarizované,
- na Zdeňkově Macu po instalaci 1.2.0 projde `dormant stav` a aplikace ukáže stejné projekty
  jako předtím,
- `CHANGELOG.md` popisuje přejmenování a převod.

## 8. Po dokončení udělá Zdeněk

```
gh repo rename dormant --repo Zdenekdi/spanek
mv ~/Projects/spanek ~/Projects/dormant
cd ~/Projects/dormant
git remote set-url origin https://github.com/Zdenekdi/dormant.git
```

(GitHub staré adresy přesměrovává, ale je lepší je přepsat.)
