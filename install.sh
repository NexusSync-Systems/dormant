#!/bin/bash
# Instalace nástroje dormant na Mac.
#   ./install.sh                 nainstaluje příkaz, nastavení, denní plánovač a zsh nápovědu
#   ./install.sh --bez-planovace bez automatického uspávání
#   ./install.sh --odinstalovat  odebere příkaz, plánovač a zsh blok (trezor ~/.dormant nechá)
set -u

HERE="$(cd "$(dirname "$0")" && pwd -P)"
BIN_DIR="$HOME/.local/bin"
BIN="$BIN_DIR/dormant"
DORMANT_HOME="$HOME/.dormant"
LABEL="eu.nexusstack.dormant"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
# verze 1.1 se jmenovala spanek — při instalaci se uklidí a převede
STARY_BIN="$BIN_DIR/spanek"
STARY_PLIST="$HOME/Library/LaunchAgents/eu.nexusstack.spanek.plist"
ZSHRC="$HOME/.zshrc"

# Jazyk hlášek jako v dormant (docs/EN-SPEC.md): DORMANT_LANG → UI_LANGUAGE v configu →
# první podporovaný preferovaný jazyk macOS → angličtina.
jazyk_instalace() {
  local j
  case "${DORMANT_LANG:-}" in cs|en) echo "$DORMANT_LANG"; return;; esac
  j=$(sed -n "s/^[[:space:]]*UI_LANGUAGE=[\"']\{0,1\}\([a-z]*\).*/\1/p" "$DORMANT_HOME/config" 2>/dev/null | tail -1)
  case "$j" in cs|en) echo "$j"; return;; esac
  for j in $(defaults read -g AppleLanguages 2>/dev/null | sed -n 's/^[[:space:]]*"\{0,1\}\([A-Za-z][A-Za-z-]*\).*/\1/p'); do
    case "$j" in cs|cs-*) echo cs; return;; en|en-*) echo en; return;; esac
  done
  echo en
}
JAZYK=$(jazyk_instalace)
t() { if [ "$JAZYK" = en ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

remove_zsh_block() {
  [ -f "$ZSHRC" ] || return 0
  local n
  for n in dormant spanek; do
    awk -v s="# >>> $n >>>" -v e="# <<< $n <<<" '$0==s{skip=1;next} $0==e{skip=0;next} !skip' "$ZSHRC" > "$ZSHRC.dormant-tmp" \
      && cat "$ZSHRC.dormant-tmp" > "$ZSHRC" && rm -f "$ZSHRC.dormant-tmp"
  done
}

unload_agent() { # $1 = plist
  launchctl bootout "gui/$(id -u)" "$1" 2>/dev/null || launchctl unload "$1" 2>/dev/null || true
}

remove_old_agent() {
  [ -f "$STARY_PLIST" ] || return 0
  unload_agent "$STARY_PLIST"; rm -f "$STARY_PLIST"
}

if [ "${1:-}" = "--odinstalovat" ]; then
  unload_agent "$PLIST"; rm -f "$PLIST"
  remove_old_agent
  remove_zsh_block
  rm -f "$BIN" "$STARY_BIN" "$BIN_DIR/dormant-credential"
  echo "$(t "dormant odinstalován." "dormant uninstalled.")"
  t "Trezor, karanténa a nastavení zůstaly v $DORMANT_HOME — spící projekty jdou dál probudit,
když nástroj znovu nainstaluješ. Smaž tu složku ručně, až ji nebudeš potřebovat." \
    "The vault, quarantine and settings stay in $DORMANT_HOME — sleeping projects can still be woken
once you reinstall the tool. Delete that folder by hand when you no longer need it."
  echo
  exit 0
fi

command -v git >/dev/null || { echo "$(t "Chybí git." "git is missing.")"; exit 1; }

# Běžícímu automatu se nesmí sáhnout na plánovač ani na data (zámek starší než 6 h je mrtvý).
for zamek in "$HOME/.dormant/.zamek" "$HOME/.spanek/.zamek"; do
  if [ -n "$(find "$zamek" -maxdepth 0 -mmin -360 2>/dev/null)" ]; then
    echo "$(t "Právě běží automatická kontrola. Počkej, až doběhne, a spusť instalaci znovu." "An automatic check is running right now. Wait for it to finish and run the installation again.")" >&2
    exit 1
  fi
done

# 1) příkaz
mkdir -p "$BIN_DIR"
# přes dočasný soubor: běžící příkaz se nesmí přepsat pod rukama
{ cp "$HERE/dormant" "$BIN.nove" && chmod 755 "$BIN.nove" && mv -f "$BIN.nove" "$BIN"; } \
  || { echo "$(t "Příkaz se nepodařilo nainstalovat do $BIN." "The command couldn't be installed to $BIN.")"; exit 1; }
# čtečka tokenů z Klíčenky: je jen v aplikaci, musí zůstat podepsaná (proto cp, ne nový soubor)
if [ -x "$HERE/../MacOS/dormant-credential" ]; then
  { cp -p "$HERE/../MacOS/dormant-credential" "$BIN_DIR/dormant-credential.nove" \
      && mv -f "$BIN_DIR/dormant-credential.nove" "$BIN_DIR/dormant-credential"; } \
    || echo "  $(t "Čtečku tokenů se nepodařilo zkopírovat, použije se ta v aplikaci." "The token reader couldn't be copied, the one in the app will be used.")" >&2
fi
# starý příkaz spanek (verze 1.1, nebo odkaz z verzí 1.2–1.4) se od verze 1.5 nezakládá
rm -f "$STARY_BIN" || exit 1
echo "✓ $(t příkaz command): $BIN"

# převod dat z verze 1.1 (~/.spanek) — dřív, než vznikne nová datová složka
"$BIN" prevod || echo "  $(t "Převod se dokončí sám při dalším spuštění." "The move will finish by itself on the next run.")"
if [ ! -d "$DORMANT_HOME" ] && [ -d "$HOME/.spanek" ]; then
  echo "$(t "Složku ~/.spanek nejde přejmenovat na ~/.dormant. Nic se neztratilo, zkontroluj práva a zkus to znovu." "The ~/.spanek folder can't be renamed to ~/.dormant. Nothing was lost; check the permissions and try again.")" >&2
  exit 1
fi

remove_old_agent
# plánovač verze 1.1 je pryč, symlink ~/.spanek už nikdo nepotřebuje (uklid_stary_nazev v dormant)
[ -L "$HOME/.spanek" ] && [ "$HOME/.spanek" -ef "$DORMANT_HOME" ] && rm -f "$HOME/.spanek"

# 2) nastavení
mkdir -p "$DORMANT_HOME"; chmod 700 "$DORMANT_HOME"
if [ ! -f "$DORMANT_HOME/config" ]; then
  cp "$HERE/config.example" "$DORMANT_HOME/config"
  echo "✓ $(t nastavení settings): $DORMANT_HOME/config"
else
  echo "✓ $(t "nastavení už existuje, nechávám" "settings already exist, keeping them"): $DORMANT_HOME/config"
fi

# 3) zsh: PATH + upozornění při vstupu do spící složky
remove_zsh_block
HLASKA_SPI=$(t "💤 Tento projekt spí. Probuď ho: dormant probud ." "💤 This project is asleep. Wake it with: dormant probud .")
cat >> "$ZSHRC" <<EOF
# >>> dormant >>>
case ":\$PATH:" in *":\$HOME/.local/bin:"*) ;; *) export PATH="\$HOME/.local/bin:\$PATH";; esac
_dormant_chpwd() { [[ -f .dormant || -f .spanek ]] && print -P "%F{yellow}$HLASKA_SPI%f"; }
autoload -Uz add-zsh-hook && add-zsh-hook chpwd _dormant_chpwd
# <<< dormant <<<
EOF
echo "✓ zsh: $(t "PATH a upozornění ve spících složkách" "PATH and a hint in sleeping folders") (~/.zshrc)"

# 4) denní plánovač (launchd)
if [ "${1:-}" != "--bez-planovace" ]; then
  mkdir -p "$(dirname "$PLIST")"
  cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$BIN</string>
    <string>auto</string>
    <string>--z-planovace</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict><key>Hour</key><integer>10</integer><key>Minute</key><integer>7</integer></dict>
  <key>EnvironmentVariables</key>
  <dict><key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string></dict>
  <key>StandardOutPath</key><string>$DORMANT_HOME/planovac.log</string>
  <key>StandardErrorPath</key><string>$DORMANT_HOME/planovac.log</string>
  <key>LowPriorityIO</key><true/>
  <key>Nice</key><integer>10</integer>
</dict>
</plist>
EOF
  unload_agent "$PLIST"
  launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null || launchctl load "$PLIST"
  echo "✓ $(t "plánovač: každý den v 10:07 (když Mac spí, proběhne po probuzení)" "scheduler: every day at 10:07 (if the Mac is asleep, it runs after it wakes)")"
fi

echo
echo "$(t "Hotovo. Otevři nový terminál a zkus:  dormant stav" "Done. Open a new terminal and try:  dormant stav")"
