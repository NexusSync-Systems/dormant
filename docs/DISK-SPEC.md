# Zadání: uspání na externí disk

Verze zadání 1.0 · 17. 12. 2026 · navazuje na `docs/APP-SPEC.md`, `docs/GITHUB-SPEC.md` a `docs/EN-SPEC.md`

## 1. Cíl

Vedle dnešního uspání „na GitHub“ (lokální kopie zmizí, kód je na GitHubu, lokální soubory
v trezoru) přibude druhý způsob: **celá složka projektu se přesune na externí disk**
a na jejím místě zůstane cedulka jako dnes. Probuzení ji vrátí přesně na místo.

Pro koho a proč:

- **Projekty bez GitHubu** (klientská práce, pokusy, velká data), které dnes Dormant zablokuje
  (`no_remote`) nebo jim nabídne založit repo.
- **Rychlý návrat bez internetu**: na disk jde i `node_modules`, sestavení a mezipaměti,
  po probuzení se nic neinstaluje ani nestahuje.
- **Rozdělaná práce** nemusí na GitHub ani do záložní větve: na disk jde pracovní složka
  přesně tak, jak je.

Uspání na GitHub zůstává výchozí a beze změny.

## 2. Mimo rozsah (první verze)

- **Automat na disk neuspává.** `auto`, `--auto` a `DORMANT_AUTOMAT=1` s `--na-disk` jsou chyba
  (jako `--pushnout`). Případně později v etapě D5.
- Síťová úložiště (SMB, AFP, NAS), iCloud Drive, cloudové složky.
- Disky ve formátu exFAT, FAT, NTFS (viz 4.2).
- Složky, které nejsou git repozitář. Dormant dál pracuje s projekty, které najde v `ROOTS`.
- Kombinace „GitHub i disk zároveň“ a přesun spícího projektu z GitHubu na disk nebo naopak.
- Šifrování v režii Dormantu. Šifrování řeší disk (APFS šifrovaný), viz 4.3.

## 3. Pojmy

- **Archivní disk**: svazek, který si uživatel vybral. Pozná se podle **UUID svazku**
  (`VolumeUUID` z `diskutil info`), ne podle cesty `/Volumes/Název`. Jméno a cesta se jen ukládají
  pro hlášky a zjišťují se znovu při každém použití.
- **Archiv**: složka `Dormant/` v kořeni archivního disku. Uvnitř podsložka na každý uspaný
  projekt `Dormant/<id>/` s obsahem projektu v `projekt/` a metadaty `dormant.info`.
  `<id>` je stejné jako dnes (`název_RRRRMMDD-HHMMSS`).
- **Úložiště** spícího projektu: `github` (jako dnes) nebo `disk`.

## 4. Pravidla

### 4.1 Bezpečnost dat

1. **Lokální kopie zmizí až po ověřené kopii.** Pořadí: kopie do `Dormant/<id>.cast/` →
   ověření (4.4) → přejmenování na `Dormant/<id>/` → `sync` → zápis metadat na disk →
   teprve potom lokální složka do karantény (nebo smazání podle `QUARANTINE_DAYS`) a cedulka.
2. Karanténa platí i tady. Během `QUARANTINE_DAYS` je projekt na disku **i** v `~/.dormant/karantena`
   a probuzení jde i bez připojeného disku.
3. Na disku je archiv **jediná kopie** (po karanténě). Aplikace to uživateli řekne při prvním
   uspání na disk větou, kterou musí potvrdit (5.3), a v Nastavení u výběru disku.
4. Po probuzení se archiv na disku nemaže hned. Přejmenuje se na `Dormant/<id>.probuzeno`
   a smaže se při `auto --apply` po `VAULT_KEEP_DAYS`, ale jen když je disk připojený.
   Ručně: `dormant disk uklid`.
5. Archiv se nikdy nepřepisuje. Když `Dormant/<id>` už existuje, je to chyba, ne přepsání.

### 4.2 Který disk jde použít

Čte se z `diskutil info -plist <přípojný bod>`. Svazek je vhodný, když:

| Podmínka | Když neplatí |
|---|---|
| připojený a zapisovatelný (`Writable`) | `disk_missing` / `disk_readonly` |
| souborový systém APFS nebo Mac OS Extended (`FilesystemType` `apfs`, `hfs`) | `disk_unsupported_fs` — exFAT/FAT ztrácí práva, symlinky, rozšířené atributy a nerozlišuje velikost písmen |
| jiný fyzický disk než projekt (`ParentWholeDisk` / APFS container se liší) | `disk_same_device` — na stejném disku by se místo neuvolnilo |
| není to záloha Time Machine (role svazku `Backup`, nebo cíl z `tmutil destinationinfo`) | `disk_backup_volume` |
| je na něm dost místa: velikost projektu + 10 % rezervy (`FreeSpace` / `APFSContainerFree`) | `disk_space` (s `data.neededKB`, `data.freeKB`) |

Svazek s „Ignorovat vlastnictví“ (`GlobalPermissionsEnabled` = false) je povolený, ale
`dormant disky` to uvede (`ignoresOwnership: true`): po návratu budou soubory patřit
přihlášenému uživateli. Práva souborů (`chmod`) zůstanou.

### 4.3 Tajemství na disku

Na disk jde celá složka, tedy i `.env`, klíče a další soubory, které dnes míří do trezoru
v `~/.dormant` (práva 700). Externí disk se dá ztratit, proto:

- Nešifrovaný svazek (`Encrypted` / `FileVault` = false) je blokace `disk_unencrypted`,
  pokud projekt obsahuje nalezená tajemství (`list_keys` není prázdné).
- Projde přes `--i-nesifrovany` (aplikace: tlačítko „Přesto uspat na nešifrovaný disk“
  s vysvětlením). V configu jde vypnout natrvalo: `DISK_ALLOW_UNENCRYPTED=1`.
- Projekt bez tajemství na nešifrovaný disk projde, `dormant disky` u svazku ukáže
  `encrypted: false` a aplikace doporučí šifrování (Disková utilita → Vymazat → APFS šifrovaný).
- Archiv `Dormant/` dostane práva 700 a soubor `.metadata_never_index`, aby ho Spotlight neindexoval.

### 4.4 Kopie a ověření

- Kopie přes `ditto` (zachová rozšířené atributy, ACL, symlinky, data o čase). Bez `ditto`
  (Linux v testech) `cp -a`. Nikdy `rsync`: na macOS je stará verze, chování se mezi verzemi liší.
- Ověření porovná zdroj a kopii:
  1. seznam položek (cesta, typ, cíl symlinku, velikost) — musí sedět přesně,
  2. SHA-256 každého běžného souboru (`shasum -a 256`, porovnání seřazených seznamů).
- `DISK_VERIFY=hash` (výchozí) / `size` (jen bod 1, rychlejší u obrovských `node_modules`).
- Když ověření nesedí: kopie `<id>.cast` se smaže, projekt zůstává vzhůru, kód 1,
  hláška říká, který soubor nesedí (nejvýš 5).
- Výchozí je kopírovat **všechno včetně** build a závislostí (smysl režimu je rychlý návrat).
  `DISK_BEZ_BUILDU=1` je před kopií smaže jako dnešní uspání (`regen.lst`), ušetří místo i čas.

### 4.5 Přerušení

Kopii může přerušit odpojený kabel, uspaný Mac nebo zabitý proces. Každý krok musí jít
zopakovat a dokončit, stejně jako převod ze `spanek`:

- Průběh se zapisuje do `~/.dormant/disk-prubeh/<id>` (krok, cesta projektu, UUID disku).
- Další spuštění `dormant` (kromě `verze`, `napoveda`) průběh najde:
  - před dokončeným ověřením → smaže `<id>.cast` (je-li disk připojený) a průběh; projekt je vzhůru,
  - po ověření → dokončí zbývající kroky (karanténa, cedulka).
- Během uspání i probuzení platí zámek `~/.dormant/.zamek` jako dnes.
- Probuzení kopíruje do `.<název>.dormant-probouzeni` vedle cedulky (jako dnešní klon), ověří,
  teprve potom odstraní cedulku a přejmenuje. Přerušené probuzení nechá cedulku i archiv beze změny.

### 4.6 Kontroly před uspáním na disk

Stejná funkce `kontrola`, ale v režimu disku se **nekontroluje** nic, co souvisí s GitHubem:
`no_remote`, `dirty`, `stash`, `unpushed_branch`, `unpushed_tag`, `detached`, přístup a fetch.
Pořád platí: `not_repo`, `not_root`, `unsafe_path`, `protected`, `worktree` (worktree odkazuje
na absolutní cestu `.git`), `nested_repo` se mění na varování (repo uvnitř se zkopíruje celé).
K tomu kontroly disku z 4.2 a 4.3.

## 5. Rozhraní

### 5.1 CLI

| Příkaz | Co dělá |
|---|---|
| `dormant disky [--json]` | seznam připojených svazků s vlastnostmi z 4.2/4.3 (`uuid`, `name`, `mountPoint`, `fs`, `encrypted`, `ignoresOwnership`, `freeKB`, `internal`, `suitable`, `reason`) a nastavený archivní disk (i nepřipojený). Kód 0 i bez vhodného disku. |
| `dormant uspi <projekt> --na-disk [--zkouska] [--json] [--ano] [--i-nesifrovany]` | uspání na archivní disk z configu. `--zkouska --json` vydá plán jako dnes (`blockers`, velikost, `storage: "disk"`, `disk`). |
| `dormant probud <projekt>` | beze změny volání; podle cedulky pozná úložiště. Disk nepřipojený → kód 2, blokace `disk_missing` s `data.name`, `data.uuid`. |
| `dormant disk uklid [--apply]` | smaže `*.probuzeno` starší než `VAULT_KEEP_DAYS` a opuštěné `*.cast` na připojeném archivním disku. |

Config (zapisuje aplikace přes `ZapisConfigu`):

```
DISK_UUID=''                 # archivní disk (VolumeUUID); prázdné = režim vypnutý
DISK_VERIFY=hash             # hash | size
DISK_BEZ_BUILDU=0            # 1 = build a závislosti na disk nekopírovat
DISK_ALLOW_UNENCRYPTED=0     # 1 = tajemství smí na nešifrovaný disk bez potvrzení
```

Nové kódy blokací (nikdy nemazat, jen přidávat): `disk_not_set`, `disk_missing`,
`disk_readonly`, `disk_unsupported_fs`, `disk_same_device`, `disk_backup_volume`,
`disk_space`, `disk_unencrypted`, `disk_archive_exists`.

### 5.2 Cedulka a `stav --json`

- Cedulka (`.dormant`) dostane `ULOZISTE=disk`, `DISK_UUID`, `DISK_NAZEV`, `DISK_ARCHIV=Dormant/<id>`.
  Chybí-li `ULOZISTE`, je to `github` (zpětná kompatibilita).
- `DORMANT.md` (dvojjazyčně): „Projekt je na externím disku **Název** ve složce `Dormant/<id>`.
  Připoj disk a klikni na Probudit.command.“ Bez řádku o GitHubu a trezoru.
- `stav --json`, spící projekt — **jen nová pole**: `storage` (`"github"` / `"disk"`),
  `disk` (`{"uuid","name","mounted"}` nebo `null`). `url` u projektu bez remote je `null`.
- `settings` dostane `archiveDisk` (`{"uuid","name","mounted","freeKB","encrypted"}` nebo `null`).
- Fixtures v `app/Tests/Fixtures/` doplnit o projekt uspaný na disk.

### 5.3 Aplikace

- **Nastavení → nová záložka „Disk“**: výběr svazku ze `dormant disky --json` (nevhodné šedě
  s důvodem), stav (připojený, volné místo, šifrování), věta o jediné kopii (4.1/3), přepínače
  ověření a „Nekopírovat build a závislosti“.
- **Řádek aktivního projektu → „Uspat na disk…“** (jen když je disk nastavený). Okno plánu jako
  dnes, navíc: kam (disk a velikost), jak dlouho to asi potrvá, potvrzení „Rozumím, že archiv
  na disku je jediná kopie“ (jednou, pak se pamatuje v `UserDefaults`).
  Kopie běží s průběhem (`ceka`/`prubeh`), dlouhý limit (`Limit.disk`, podle velikosti).
- **Spící projekt na disku**: ikona disku místo GitHubu, „Na disku Název“ / „Na disku Název
  (nepřipojený)“. Probudit je při nepřipojeném disku vypnuté s nápovědou „Připoj disk Název“.
- Blokace `disk_*` mají v `RadaKBlokaci` srozumitelný text a akci (otevřít Nastavení → Disk,
  u `disk_unencrypted` tlačítko „Přesto uspat“).
- Projekt s blokací `no_remote` nabídne vedle „Vytvořit repo na GitHubu“ i „Uspat na disk…“.
- Všechny nové texty česky i anglicky (`preklady.sh --kontrola`), každá ikona s `accessibilityLabel`.

## 6. Testy

### 6.1 CLI (`tests/test_disk.sh`, nový)

- **Napodobenina `diskutil`** v `PATH` (jako `launchctl`): vrací plist podle souboru se seznamem
  svazků. Svazky jsou dočasné složky; `DORMANT_TEST_VOLUMES` (jen s `DORMANT_TEST=1`) nahradí `/Volumes`.
  Testy nikdy nevolají skutečný `diskutil` ani `tmutil`.
- Scénáře: výběr disku a `disky --json`; každá blokace z 5.1; uspání a probuzení projektu bez remote,
  s necommitnutou prací, se stashem, s `node_modules`, se symlinkem a souborem s mezerou a diakritikou;
  shoda obsahu po návratu (seznam + SHA-256); `DISK_BEZ_BUILDU`; poškozená kopie → nic se nesmazalo;
  přerušení v každém kroku (simulované proměnnou `DORMANT_TEST_PRERUSIT=<krok>`) a dokončení dalším
  spuštěním; nepřipojený disk při probuzení → kód 2; probuzení z karantény bez disku; `disk uklid`;
  automat s `--na-disk` → chyba; tajemství na nešifrovaný disk → blokace, s `--i-nesifrovany` projde.
- Celá stávající sada (`test_cli`, `test_github`) projde beze změny.

### 6.2 Aplikace (XCTest)

- Dekódování nových polí (`storage`, `disk`, `archiveDisk`, `disky --json`), staré fixtures bez nich.
- `RadaKBlokaci` pro kódy `disk_*`; zápis `DISK_UUID` přes `ZapisConfigu`.
- Šířka nových tlačítek v menu (test jako u `PatickaMenu`).

### 6.3 Ruční kontrola (skutečný disk, pískoviště `tests/pisek.sh --disk`)

| # | Scénář | Očekáváno |
|---|---|---|
| 1 | Šifrovaný APFS disk, projekt s `node_modules` | uspání, místo uvolněno po karanténě, probuzení bez internetu, `npm` jde hned |
| 2 | Flashka exFAT | v seznamu šedě, „nepodporovaný formát“ |
| 3 | Vytažení kabelu během kopie | projekt zůstane vzhůru, po připojení `disk uklid` smaže zbytek |
| 4 | Probuzení s odpojeným diskem | srozumitelná hláška s názvem disku, nic se nezměnilo |
| 5 | Přejmenování disku ve Finderu | probuzení disk najde (UUID), cedulka ukáže nové jméno |
| 6 | Projekt s `.env` na nešifrovaný disk | blokace, po potvrzení projde |

## 7. Etapy

| Etapa | Obsah | Hotovo, když |
|---|---|---|
| D0 | `dormant disky`, napodobenina `diskutil`, config `DISK_*`, `settings.archiveDisk` | testy výběru a vhodnosti disku |
| D1 | `uspi --na-disk`: kontroly 4.6, kopie, ověření, cedulka, `stav --json` pole | uspání s ověřením, poškozená kopie nic nesmaže |
| D2 | probuzení z disku, `*.probuzeno`, `disk uklid`, přerušení 4.5 | všechny scénáře 6.1 |
| D3 | aplikace: záložka Disk, „Uspat na disk…“, stav na disku, blokace | scénáře 1, 2, 4, 6 |
| D4 | dokumentace (README, web FAQ, CHANGELOG, RELEASE-NOTES), vydání | scénáře 3, 5, notarizované DMG |
| D5 (později) | volitelně automat na disk, jen když je disk připojený | až po zkušenostech s D0–D4 |

## 8. Co musí udělat Zdeněk (ne Claude Code)

1. Ruční kontrola se skutečným diskem (6.3): ideálně jeden šifrovaný APFS disk a jedna exFAT flashka.
2. Rozhodnout, jestli D5 (automat) vůbec chceme.
