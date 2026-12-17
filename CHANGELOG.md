# Změny

## 1.7.0 (17. 12. 2026)

- **Otevřený zdrojový kód.** Dormant je open source pod licencí MIT:
  https://github.com/NexusSync-Systems/dormant

- **Cedulka pro AI asistenty.** Uspaná složka má vedle DORMANT.md i `AGENTS.md` a `CLAUDE.md`:
  agent (Claude Code, Codex…), který složku otevře, hned ví, že projekt spí, nemá v ní nic měnit
  a jak ho probudit. Probuzení je smaže, jen když jsou pořád naše (značka na prvním řádku);
  vlastní soubor se stejným jménem probuzení odmítne jako každý cizí soubor.
- **Kolik místa Dormant uvolnil.** Hlavička menu ukazuje „uvolněno 8,4 GB“: velikost spících
  projektů před uspáním bez toho, co ještě drží karanténa. `dormant stav --json` má nová pole
  `freedKB` a u spícího projektu `originalKB` (projekty uspané dřív velikost neznají).

## 1.6.0 (16. 12. 2026)

- **AI shrnutí v aplikaci.** Záložka AI v Nastavení (zapnutí, stav Ollamy, model, Obsidian,
  vyzkoušení) a Shrnutí (AI) v menu projektu už nejsou zamčené.
- **Doporučené modely a varování podle paměti Macu.** `dormant modely` hlásí paměť Macu,
  velikost modelů a doporučené modely (do 12 GB gemma3:4b nebo llama3.2:3b, do 24 GB gemma3:4b
  nebo qwen2.5:7b, víc gemma3:12b nebo qwen2.5:14b). Aplikace u modelu ukáže velikost, varuje
  před modelem větším než polovina paměti (Mac swapuje, načtení trvá minuty) a na Macu
  s menší pamětí vysvětlí, co se při shrnutí děje.
- „Automaticky“ vybere doporučený nainstalovaný model, jinak první, který se vejde do paměti.
  Embedding modely se poznají i podle rodiny (bge-m3 dřív prošel jako model pro shrnutí).
- Oprava: titulky oken Nastavení, Projekty a Shrnutí zůstávaly v anglické aplikaci česky.
- **AI shrnutí „kde jsem skončil“ opravdu vzniká.** Model neměl limit délky: malé modely psaly
  dokola, dokud nevypršel čas, a uspání proběhlo bez shrnutí. Teď má limit (`AI_MAX_TOKENS`,
  výchozí 400) a čekání je 300 s (načtení modelu do paměti na 8GB Macu trvá i dvě minuty).
- Shrnutí si nevymýšlí rozdělanou práci: bere ji jen z TASKS.md, TODO.md a z toho, co CLAUDE.md
  výslovně označuje jako nedokončené; bez těchto souborů tu část vynechá. README je jen popis
  projektu. Úvod typu „Dobře, tady je poznámka“, useknutý konec a prázdné nadpisy zmizí,
  každá část má nejvýš 5 odrážek.
- Když se shrnutí při uspání nepovede, důvod je v `~/.dormant/dormant.log`.

## 1.5.1 (15. 12. 2026)

- **Spouštění po přihlášení jde zase zapnout.** Přepínač v Nastavení → Obecné byl u některých
  instalací zamčený s hláškou „Systém aplikaci nenašel — nejspíš není v Aplikacích“, i když
  Dormant v Aplikacích byl. macOS tak hlásí i aplikaci, která ještě nebyla zaregistrovaná;
  Dormant to teď bere jako vypnuto a přepínač jde zapnout. Kdyby zapnutí selhalo, ukáže se
  skutečná chyba systému.

## 1.5.0 (15. 12. 2026)

- **Anglická verze.** Aplikace i příkaz `dormant` mluví česky nebo anglicky, podle prvního
  z preferovaných jazyků Macu, který Dormant umí (jinak anglicky). Jazyk aplikace jde změnit
  v Nastavení systému → Obecné → Jazyk a oblast → Aplikace; příkaz se řídí aplikací, nebo
  `UI_LANGUAGE` v configu a `DORMANT_LANG`.
- Anglicky jsou okna, menu, notifikace, nápovědy i popisky pro VoiceOver, důvody blokací,
  chyby, nápověda příkazu, hlášení automatu a `install.sh`, s anglickými množnými čísly,
  daty a velikostmi. Cedulka ve spící složce (DORMANT.md) je vždy česky i anglicky.
- Kódy blokací a pole v `stav --json` se nemění; `settings` má navíc `language`
  a `languageSetting`.
- Tlačítko **Probudit** se v řádku spícího projektu už nesmrskne; české krátké datum je
  „15. 12.“.
- Příkaz `spanek` a symlink `~/.spanek` z verze 1.1 jsou pryč. Symlink `~/.spanek` zůstane jen,
  dokud je verze 1.1 ještě nainstalovaná (aby její automat nezaložil prázdnou složku).

## 1.4.0 (15. 12. 2026)

- Automatické aktualizace aplikace (Sparkle). Jednou denně se podívá na seznam verzí
  v `NexusSync-Systems/dormant-releases`; novou verzi ukáže proužkem v menu a nainstaluje
  ji až po potvrzení. Nastavení → Obecné: přepínač a **Zkontrolovat aktualizace…**
- Seznam verzí i stažené DMG jsou podepsané klíčem EdDSA a aplikace nepodepsané odmítne.
- Z verze 1.3.0 je potřeba jednou aktualizovat ručně (ta Sparkle ještě nemá).
- Symlinky `~/.spanek` a `~/.local/bin/spanek` zůstávají do verze 1.5 (verze 1.2 nevyšla,
  převod z 1.1 přišel až s 1.3).

## 1.3.0 (15. 12. 2026)

- Připojení GitHub účtů v Nastavení → GitHub nebo při prvním spuštění. Přihlášení je v Klíčence,
  kontrola i denní automat pak dosáhnou na soukromé repozitáře. Bez účtu se nic nemění.
- Víc účtů: Dormant vybere správný pro každý projekt a ukáže ho na řádku.
- Upozornění, když účet potřebuje nové přihlášení.
- Aplikace z DMG nabídne nastavení denní kontroly, když příkaz není nainstalovaný.
- Když projekt nejde uspat kvůli nepushnutým commitům nebo rozdělané práci, okno uspání nabídne
  **Pushnout a uspat** nebo **Uložit do záložní větve a uspat** (`dormant uspi --pushnout`,
  `--zalozni-vetev`). Nejdřív ukáže, co přesně odejde; push nikdy s `--force`, celý najednou.
  Rozdělaná práce jde do nové větve `dormant/zaloha-…`, tvoje větev zůstane, jak je.
- Před každým pushem kontrola tajemství (tokeny GitHubu, OpenAI, AWS, Slacku, privátní klíče,
  soubory jako `.env`) a souborů nad 50 MB. Nález push zastaví a nejde obejít.
- `dormant uspi --zkouska --json`: plán i důvody blokace s kódy pro aplikaci.
- Denní automat nikdy nic nepushuje.
- Repozitář, kam účet nesmí zapisovat (cizí repo, jen čtení, chráněná větev), se pozná ještě před
  pushem; okno uspání to vysvětlí a nabídne otevřít repo na GitHubu kvůli forku.
- Oprava: kontrola projektu s velkými lokálními soubory padala v aplikaci na „unbound variable“.
- AI shrnutí je v aplikaci zatím zamčené („bude později“).
- `dormant zaloz-repo`: projektu bez remote založí repo na GitHubu (výchozí soukromé, pod účtem
  nebo organizací), nastaví `origin` a pošle větve i tagy. Předem zkontroluje, že repo neexistuje,
  a historii na tajemství a velké soubory. V okně uspání: **Vytvořit repo na GitHubu**.
- Sekce **Na GitHubu** v menu i v okně Projekty: repozitáře tvých účtů a organizací, které nemáš
  na disku, podle vlastníka a posledního pushe, s hledáním. **Stáhnout** je naklonuje do složky
  s projekty. Příkazy `dormant repozitare` a `dormant naklonuj`.
- Organizace, která omezuje přístup aplikací, nebo vyžaduje SAML SSO: místo „nemá přístup“
  srozumitelné vysvětlení a tlačítka **Požádat o povolení**, **Nastavení organizace**
  a **Autorizovat pro organizaci**.
- **GitHub Enterprise Server**: Nastavení → GitHub → Přidat účet ▾ → Přidat GitHub Enterprise…
  (adresa serveru a Client ID OAuth aplikace, kterou zaregistruje správce serveru).
- Seznam projektů v menu se nesmrskne a každý projekt má jeden čitelný řádek.
- Přehled projektů jde otevřít v samostatném okně (ikona okna vedle nadpisu v menu): dá se zvětšit,
  má hledání podle názvu a všechny sekce rozbalené.
- Když je otevřené okno Dormantu, aplikace má ikonu v Docku a v přepínači ⌘Tab; po zavření
  posledního okna zůstane jen ikona v liště.
- Aplikace nabídne aktualizaci příkazu i při stejném čísle verze, když je přibalené sestavení
  jiné; okno uspání ji nabídne, když starý příkaz neumí řešení blokací.

## 1.2.0 (nevydáno)

### Nový název: Dormant

- Aplikace Spánek i příkaz `spanek` se jmenují **Dormant** a `dormant`.
- Nové logo: ikona aplikace, ikona v liště a ikona DMG.

### Převod z verze 1.1

Proběhne sám při instalaci nebo prvním spuštění a nic nemaže.

- `~/.spanek` → `~/.dormant` včetně trezoru, karantény, nastavení a ochrany. Stará cesta zůstává
  jako symlink do verze 1.3.
- Spící projekty dostanou `.dormant` a `DORMANT.md` místo `.spanek` a `SPANEK.md`.
  Probudit jdou i složky, které se převést nepodařilo.
- Příkaz `spanek` zůstává jako symlink do verze 1.3. `SPANEK_HOME`, `.spanek-keep`
  a `.spanek-regen` platí dál.
- Vymění se denní plánovač (`eu.nexusstack.dormant`) a blok v `~/.zshrc`.
- Poznámky v Obsidianu: `~/Vault/Spánek` → `~/Vault/Dormant`, pokud nová složka ještě neexistuje.
- Aplikace má nové bundle ID, takže si znovu řekne o notifikace a spouštění po přihlášení
  je potřeba zapnout znovu. Starou aplikaci nabídne přesunout do Koše.

### Ostatní

- `install.sh` počká s instalací, když právě běží automat.

## 1.1.0

- První verze: příkaz `spanek` a aplikace Spánek v liště.
