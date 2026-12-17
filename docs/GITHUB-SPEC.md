# Zadání: GitHub účty v aplikaci Dormant

Verze zadání 1.1 · 14. 12. 2026 · navazuje na `docs/APP-SPEC.md` a `docs/RENAME-SPEC.md`

> Aplikace se od verze 1.2 jmenuje **Dormant** a příkaz `dormant` (viz `docs/RENAME-SPEC.md`).
> Názvy v tomhle zadání už jsou nové.
> **OAuth App je zaregistrovaná:** název Dormant, vlastník NexusSync-Systems,
> Client ID `Ov23liC5qMbmRjs55bMt`, Device Flow zapnutý, „Expire user access tokens“ vypnuté,
> client secret nevygenerovaný.

## 1. Cíl

Kdokoli si nainstaluje Dormant, jedním kliknutím připojí **svůj** GitHub účet (nebo víc účtů)
a od té doby:

- automat i ruční akce dosáhnou na jeho repozitáře, i soukromé, i na pozadí,
- co brání uspání kvůli GitHubu (nepushnuté commity, rozdělaná práce, chybějící repo),
  vyřeší jedno tlačítko v aplikaci místo Terminálu,
- jeho repozitáře, které nemá na disku, jde stáhnout ze seznamu.

Nic nesmí záviset na tom, jak má uživatel nastavený git, `gh` nebo SSH. Když to má nastavené,
použije se to; když ne, stačí přihlášení v aplikaci.

## 2. Mimo rozsah

- GitLab, Bitbucket (návrh má s dalšími poskytovateli počítat, ale neimplementovat je).
- Úpravy na GitHubu bez kliknutí uživatele. **Automat na pozadí nikdy nepushuje,
  nezakládá větve ani repozitáře.**
- Pull requesty, issues, Actions.
- Změna globálního nastavení gitu uživatele (`~/.gitconfig`, SSH konfigurace).

## 3. Přihlášení

### 3.1 Způsob

- **OAuth App „Dormant“ registrovaná pod NexusSync-Systems** (Client ID `Ov23liC5qMbmRjs55bMt`), přihlášení přes **Device Flow**
  (`POST https://github.com/login/device/code` → uživatel zadá kód na `github.com/login/device`
  → aplikace se dotazuje na `login/oauth/access_token`).
  - Device Flow nepotřebuje client secret, takže v aplikaci žádné tajemství není.
    Client ID je veřejné a smí být v kódu.
  - Device Flow musí být v nastavení OAuth App zapnutý (udělá Zdeněk při registraci).
- Oprávnění (scopes): `repo` (čtení a zápis soukromých repozitářů), `read:org`
  (seznam organizací pro výběr vlastníka nového repa), `workflow` (bez něj GitHub odmítne
  push commitu, který mění soubory v `.github/workflows/`).
- Okno přihlášení: velký kód, tlačítko **Zkopírovat a otevřít GitHub**, průběh „Čekám na
  potvrzení…“, zrušení. Respektovat `interval` a `slow_down` z odpovědi, vypršení kódu.
- Po přihlášení `GET /user` → login, jméno, avatar. `GET /user/orgs` → organizace.

**Zvážená alternativa:** GitHub App (jemnější oprávnění, tokeny s expirací). Pro „co nejsnazší“
je horší: uživatel ji musí nainstalovat na svůj účet a na každou organizaci a vybírat repozitáře.
Rozhraní v kódu (`GitHubUcet`, `Prihlaseni`) navrhni tak, aby šla později přidat.

### 3.2 Víc účtů a hostitelů

- Libovolný počet účtů (např. osobní, firemní, klientský). Každý: hostitel, login, token, stav.
- Hostitel výchozí `github.com`; v Nastavení jde přidat **GitHub Enterprise Server**
  (vlastní hostitel a Client ID) – stejný postup, jiné adresy.
- Organizace se samostatně nepřihlašují: přístup k nim dává účet uživatele.

### 3.3 Organizace s omezením a SSO

- Organizace může mít zapnuté „OAuth app access restrictions“: API vrátí 403/404 a repo
  „neexistuje“. Aplikace pak u projektu ukáže: „Organizace X musí aplikaci Dormant povolit“
  s odkazem `https://github.com/orgs/X/policies/applications` a textem pro správce.
- SAML SSO: odpověď s hlavičkou `X-GitHub-SSO` obsahuje adresu pro autorizaci tokenu →
  tlačítko **Autorizovat pro organizaci X**.
- Implementace (G6): blokace `org_restricted` (`data`: `org`, `account`, `adminUrl`,
  `requestUrl` = `https://github.com/settings/connections/applications/<Client ID>`)
  a `sso_required` (`data`: `org`, `account`, `url`). Stav „omezení organizace“ u účtu
  v Nastavení se neukazuje: GitHub ho pro organizaci nevrací, pozná se až u konkrétního repa.

### 3.4 Uložení tokenu

- Token **jen v Klíčence** (generic password, služba `eu.nexusstack.dormant.github`,
  účet `<hostitel>/<login>`). Nikdy v configu, v `.dormant`, v logu, v argumentech procesů
  ani v proměnných prostředí viditelných jinými procesy.
- Automat běží přes launchd i bez aplikace, takže na token musí dosáhnout `dormant`
  (bash). Postup:
  1. aplikace vytvoří položku s přístupovým seznamem (`SecAccessCreate`), ve kterém je ona
     sama a přibalený nástroj **`dormant-credential`** (`Dormant.app/Contents/MacOS/`,
     podepsaný stejnou identitou Developer ID),
  2. `dormant` čte token **jen přes `dormant-credential`**, nikdy přes `/usr/bin/security`,
  3. nástroj před čtením volá `SecKeychainSetUserInteractionAllowed(false)`: když přístup
     nemá, hned skončí chybou a z launchd nikdy nevyskočí dialog.
  - **Ověřeno v etapě G0 (14. 12. 2026, macOS 27.2, úloha v `gui/<uid>`):**
    - `security` nevyhovuje. I když je v přístupovém seznamu, položka uložená podepsanou
      aplikací má partition list `teamid:4TY58234W4` a chybí v něm `apple-tool:`, takže se
      otevře dialog a úloha visí, dokud ho někdo nepotvrdí.
    - Podepsaný nástroj přečetl token bez dialogu (asi 0,1 s) a `git fetch` z repozitáře
      chráněného tokenem prošel. Zkoušelo se s falešným tokenem a místním serverem.
    - Přístup se váže na podpis (identifikátor + tým), ne na cestu ani obsah souboru: funguje
      i po aktualizaci a přesunu. Nástroj se proto dá nainstalovat i mimo aplikaci
      a identifikátor podpisu se mezi verzemi **nesmí změnit**.
    - Nástroj podepsaný ad hoc neprojde, takže ladicí sestavení token vydaného Dormantu
      nepřečte (testy používají `DORMANT_TEST_TOKEN_FILE`).
  - **Omezení:** nástroj může spustit kterýkoli proces přihlášeného uživatele a token tak
    získat. Klíčenka tu chrání před čtením z disku a ze záloh, ne před škodlivým programem
    běžícím pod stejným účtem.
- Odhlášení: smazat položku v Klíčence a odvolat token
  (`DELETE /applications/{client_id}/token` nejde bez secretu → jen odkaz
  `https://github.com/settings/applications` s vysvětlením).

## 4. Jak `dormant` používá účty

### 4.1 Pravidla

- Účty spravuje aplikace; `dormant` je jen čte. Seznam účtů (bez tokenů):
  `~/.dormant/ucty.tsv` – `hostitel<TAB>login<TAB>stav<TAB>automat` (stav `ok`/`login_required`,
  automat `1`/`0`). Tokeny jen v Klíčence.
- Pro každý git příkaz, který mluví se vzdáleným repem (`fetch`, `ls-remote`, `push`, `clone`,
  `lfs push`), přidá `dormant` **jen pro ten příkaz** pomocného správce přihlášení:
  `git -c credential.helper= -c credential.helper='!dormant credential' …`
  - prázdný `credential.helper=` nejdřív vypne ostatní, aby se nepoužilo nic nečekaného
    a git se nikdy na nic nezeptal,
  - `dormant credential get` přečte ze stdin `protocol/host/path`, vybere účet (4.2)
    a vrátí `username=x-access-token`, `password=<token>`; `store`/`erase` ignoruje.
- **Pořadí:** 1) účet z aplikace, 2) když pro hostitele žádný není, beze změny – použije se,
  co má uživatel nastavené (keychain, `gh`, SSH). Tím jsou dnešní uživatelé bez účtu
  v aplikaci beze změny.
- SSH adresy (`git@github.com:owner/repo.git`, `ssh://…`): když má hostitel účet v aplikaci,
  převést pro daný příkaz na HTTPS (`-c url."https://github.com/".insteadOf=git@github.com:`),
  jinak nechat SSH. Do `.git/config` projektu se nic nezapisuje.

### 4.2 Výběr účtu pro repozitář

1. Účet ručně přiřazený projektu (`~/.dormant/prirazeni.tsv`: cesta → hostitel/login).
2. Účet, jehož login = vlastník repa z adresy, nebo jediný účet, který je v organizaci vlastníka.
   Když jsou v organizaci dva účty, rozhodne až přístup (3): repo nemusí vidět oba.
3. První účet na hostiteli, který má k repu přístup (`GET /repos/{owner}/{repo}` →
   `permissions`), výsledek si zapamatovat v `~/.dormant/prirazeni.tsv`.
4. Žádný účet nemá přístup → kontrola hlásí „Žádný připojený účet nemá přístup k owner/repo“
   (a projekt se neuspí, jako dnes při chybě fetch).

### 4.3 Nové příkazy CLI

| Příkaz | Co dělá | Mění GitHub |
|---|---|---|
| `dormant credential get` | správce přihlášení pro git (4.1) | ne |
| `dormant ucty --json` | účty, jejich stav a organizace (z API, s tokenem z Klíčenky) | ne |
| `dormant pristup --json` | kolik z nejvýš tří repozitářů je dostupných bez účtu (úvodní obrazovka) | ne |
| `dormant uspi <p> --pushnout` | před kontrolou pushne větve s commity navíc a chybějící tagy | **ano** |
| `dormant uspi <p> --zalozni-vetev` | necommitnuté změny commitne do `dormant/zaloha-RRRR-MM-DD-HHMM`, pushne ji, vrátí pracovní strom do původního stavu a pak uspí | **ano** |
| `dormant zaloz-repo <p> --vlastnik X [--verejne]` | založí repo (výchozí soukromé) přes API, nastaví `origin`, pushne | **ano** |
| `dormant repozitare --json` | repozitáře všech účtů (vlastní i z organizací), u každého, jestli je na disku a kde | ne |
| `dormant naklonuj <owner/repo> [--slozka cesta]` | naklonuje do `ROOTS[0]/<repo>` (kolize → chyba, nic nepřepíše) | ne |

Pravidla pro měnící příkazy:

- **Nikdy z `dormant auto`.** Přepínače `--pushnout` a `--zalozni-vetev` jsou v `auto` zakázané
  (chyba, ne tiché ignorování) – test.
- Před každým pushem **kontrola tajemství** v posílaných commitech a souborech
  (stejné vzory jako `KEY_PATTERNS` + vzory tokenů: `ghp_`, `github_pat_`, `sk-`, `AKIA`,
  `-----BEGIN … PRIVATE KEY-----`, `xox[bp]-`) a **souborů nad 50 MB**. Nález = push se neprovede,
  výpis souborů a řádků (hodnotu zamaskovat).
- Push nikdy s `--force`. Když vzdálená větev mezitím utekla (non-fast-forward), skončit
  s vysvětlením, nic nepřepisovat.
- Záložní větev: když jsou v necommitnutých změnách soubory z `.gitignore`, nepřidávat je
  (jdou do trezoru jako dnes). Probuzení projektu se záložní větví vypíše:
  „Rozdělaná práce je ve větvi dormant/zaloha-…: `git merge` nebo `git cherry-pick`.“
  Kód při probuzení zůstává na původní větvi.
- `zaloz-repo`: název = název složky (upravit na povolené znaky), kontrola, že neexistuje;
  před prvním pushem stejná kontrola tajemství a velkých souborů.

## 5. Aplikace

### 5.1 Nastavení → záložka „GitHub“

- Seznam účtů: avatar, login, hostitel, organizace, stav (v pořádku / vyžaduje nové
  přihlášení / omezení organizace). Tlačítka **Přidat účet**, **Odhlásit**.
- **Přidat účet** → okno Device Flow (3.1). **Přidat GitHub Enterprise…** pod šipkou.
- Pro každý účet volba „Použít pro automat na pozadí“ (výchozí ano).
- Text pod seznamem: „Dormant nic nepushuje bez tvého kliknutí. Automat jen čte.“

### 5.2 Úvodní obrazovka (první spuštění)

Krok „Připojit GitHub“ s tlačítkem a možností **Přeskočit** (pak se použije stávající
nastavení gitu). Když `dormant` zjistí, že fetch funguje i bez účtu, napsat
„Tvoje repozitáře jsou dostupné i bez přihlášení“ a krok nabídnout jako volitelný.

### 5.3 Uspání – blokace, které jde vyřešit

V okně plánu uspání (APP-SPEC 5.3) se u blokací, které souvisí s GitHubem, místo slepé
uličky ukáže akce:

| Blokace z `dormant` | Akce v aplikaci | Volá |
|---|---|---|
| větev/tag není na GitHubu | **Pushnout a uspat** (seznam větví a počtů commitů) | `uspi --pushnout --ano` |
| necommitnuté nebo nesledované soubory | **Uložit do záložní větve a uspat** (seznam souborů) | `uspi --zalozni-vetev --ano` |
| repozitář nemá remote | **Vytvořit repo na GitHubu** (výběr účtu/organizace, soukromé ✓), pak plán uspání znovu a **Uspat** | `zaloz-repo --zkouska --json`, `zaloz-repo --ano`, pak `uspi` |
| žádný účet nemá přístup / omezení organizace | vysvětlení + odkaz (3.3) | – |
| ostatní (stash, worktree, velké soubory, LFS) | jako dnes: důvod a otevřít v Terminálu / VS Code | – |

- Rozlišovat blokace podle **kódů**, ne textu: `dormant uspi --zkouska --json` vrací seznam
  `blockers: [{code, text, data}]` s kódy `unpushed_branch`, `unpushed_tag`, `dirty`,
  `no_remote`, `no_access`, `org_restricted`, `stash`, `worktree`, `nested_repo`,
  `submodule`, `lfs`, `too_large`, `fetch_failed`, `protected`. (Rozšířit CLI, s testy.)
  Navíc (G3): `not_repo`, `not_root`, `unsafe_path`, `detached`, `login_required`; nálezy
  před pushem `secret`, `secret_file`, `large_file` (data `file`, `line`) a výsledek pushe
  `push_rejected`, `push_failed`. Dál v JSON: `canSleep`, `url`, `branch`, velikosti
  (`sizeKB`, `regenKB`, `gitKB`, `localKB`, `localItems`), `quarantineDays`, `keys` a `push`
  (`branches[{name, commits, subjects}]`, `tags`, `backupBranch`, `backupFiles`) — se
  `--pushnout`/`--zalozni-vetev` ve zkoušce, co by odešlo.
- Každá měnící akce má potvrzení se souhrnem, co přesně odejde na GitHub.
- Výsledek nálezu tajemství: červený seznam, žádné tlačítko „přesto pushnout“.

### 5.4 Řádek projektu

- Malý štítek účtu (avatar/login), když je víc účtů. Účet je v `stav --json` v poli `account`
  (bez dotazu na GitHub, `null` = neznámý).
- U `soon`/`stale` projektů, které by automat neuspal kvůli GitHubu, ikona ⚠︎ a krátký důvod
  („2 commity nejsou na GitHubu“) s akcí přímo v menu řádku.

### 5.5 Nová sekce „Na GitHubu“

- Seznam repozitářů ze `dormant repozitare --json`, které nejsou na disku, seskupený podle
  účtu/organizace, s hledáním a řazením podle posledního pushe.
- Akce **Stáhnout** (`naklonuj`), po dokončení se projekt objeví v Aktivních.
- Archivované repozitáře skryté (přepínač).
- Načítá se jen na vyžádání (rozbalení sekce), výsledek v mezipaměti 1 h.
- V menu nejvýš 12 repozitářů a odkaz „Všech N v okně…“; v okně Projekty celý seznam.

## 6. API a chování sítě

- `Accept: application/vnd.github+json`, `X-GitHub-Api-Version: 2022-11-28`,
  `User-Agent: Dormant/<verze>`.
- Stránkování přes hlavičku `Link`. Limity: při `403` s `X-RateLimit-Remaining: 0` počkat
  do `X-RateLimit-Reset`, v UI „GitHub dočasně omezil dotazy“.
- `401` → účet do stavu „vyžaduje nové přihlášení“, notifikace jednou; nic se nemaže
  (fetch selže → projekt zůstane bdělý).
- Bez sítě: čtecí akce ukážou mezipaměť, měnící akce neaktivní s vysvětlením.

## 7. Bezpečnost

- Token nikdy v argumentu příkazu, logu, `posledni-auto.txt`, chybové hlášce ani v JSON
  výstupech; testem prohledat všechny výstupy a soubory v `~/.dormant` po celé sadě testů,
  že se tam testovací token neobjevil.
- `dormant credential` odpovídá jen pro hostitele účtů v aplikaci; pro jiné vrací prázdno.
- Klíčenka: žádné kopie tokenu na disk, ani dočasné.
- Odhlášení účtu smaže i jeho řádky v `prirazeni.tsv`.

## 8. Testy

### 8.1 CLI (`tests/test_cli.sh` + nový `tests/test_github.sh`)

- **Falešný GitHub:** malý server (`tests/fake_github.py`) s API (`/user`, `/user/orgs`,
  `/user/repos`, `/repos/{o}/{r}`, `POST /user/repos`, `POST /orgs/{o}/repos`) a git přes
  HTTPS na lokálních bare repozitářích (`git http-backend`), s kontrolou tokenu v Basic auth.
- Token v testech přes proměnnou `DORMANT_TEST_TOKEN_FILE` místo Klíčenky (jen když je
  nastaveno `DORMANT_TEST=1`; v běžném provozu se ignoruje).
- Scénáře: credential helper vrací správný token podle vlastníka; dva účty a výběr účtu;
  účet bez přístupu → blokace `no_access`; SSH adresa převedená na HTTPS; `--pushnout`;
  `--zalozni-vetev` (pracovní strom po uspání a probuzení, větev na „GitHubu“);
  nález tajemství zastaví push; soubor nad 50 MB zastaví push; non-fast-forward;
  `zaloz-repo` soukromé, kolize názvu; `repozitare --json` a `naklonuj`, kolize složky;
  `auto` s `--pushnout` skončí chybou; token se neobjeví v žádném výstupu ani souboru;
  bez účtů se chová přesně jako 1.1 (celá stávající sada musí projít beze změny).

### 8.2 Aplikace (XCTest)

- Device Flow proti falešnému serveru: úspěch, `authorization_pending`, `slow_down`,
  `expired_token`, `access_denied`, zrušení.
- Klíčenka: uložit/přečíst/smazat (testovací klíčenka nebo vlastní služba s úklidem).
- Mapování kódů blokací na akce (5.3).
- Dekódování `ucty --json` a `repozitare --json`.

### 8.3 Ruční kontrola

| # | Scénář | Očekáváno |
|---|---|---|
| 1 | Nový uživatel bez gitu nastaveného pro GitHub, přidá účet | uspání a probuzení soukromého repa projde |
| 2 | Dva účty (osobní + firemní), projekty obou | každý projekt má správný štítek, oba jdou uspat |
| 3 | Projekt s nepushnutou větví → Pushnout a uspat | větev na GitHubu, projekt spí |
| 4 | Rozdělaná práce → záložní větev | po probuzení hláška o větvi, práce v ní |
| 5 | Složka bez remote → Vytvořit repo | soukromé repo na zvoleném účtu/organizaci |
| 6 | Commit obsahuje `ghp_…` | push zastaven, žádný kód nikam neodešel |
| 7 | Organizace s omezením OAuth aplikací | srozumitelná hláška a odkaz pro správce |
| 8 | Odvolaný token na GitHubu | účet „vyžaduje přihlášení“, nic se nesmazalo |
| 9 | Automat z launchd s účtem v aplikaci (aplikace neběží) | fetch soukromého repa projde, žádný dialog Klíčenky |
| 10 | Sekce Na GitHubu → Stáhnout | repo v `~/Projects`, objeví se v Aktivních |

## 9. Etapy

| Etapa | Obsah | Hotovo, když |
|---|---|---|
| G0 ✓ | Ověřit čtení tokenu z Klíčenky z launchd bez dialogu (3.4), rozhodnout `security` vs. pomocný nástroj | scénář 9 projde s ručně uloženým tokenem |
| G1 ✓ | `dormant credential`, výběr účtu, falešný GitHub, `ucty --json` | testy 8.1 pro čtení zelené, stávající sada beze změny |
| G2 ✓ | Přihlášení Device Flow, Klíčenka, záložka GitHub, úvodní krok | scénáře 1, 2, 8 |
| G3 ✓ | `uspi --zkouska --json`, `--pushnout`, `--zalozni-vetev`, kontrola tajemství, akce v okně uspání | scénáře 3, 4, 6 |
| G4 ✓ | `zaloz-repo` a akce v aplikaci | scénář 5 |
| G5 ✓ | `repozitare`, `naklonuj`, sekce Na GitHubu | scénář 10 |
| G6 ✓ | Organizace a SSO, Enterprise Server, vydání 1.3 (podpis, notarizace) | scénář 7, notarizované DMG |

## 10. Co musí udělat Zdeněk (ne Claude Code)

1. ~~Zaregistrovat OAuth App~~ – hotovo 14. 12. 2026 (Dormant, Client ID výše).
2. Stránka se zásadami ochrany osobních údajů pro aplikaci na nexusstack.eu
   (co se ukládá: token v Klíčence, nic se neposílá jinam než na GitHub).
