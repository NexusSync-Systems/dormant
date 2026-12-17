#!/bin/bash
# Instalace nástroje spanek na Mac.
#   ./install.sh                 nainstaluje příkaz, nastavení, denní plánovač a zsh nápovědu
#   ./install.sh --bez-planovace bez automatického uspávání
#   ./install.sh --odinstalovat  odebere příkaz, plánovač a zsh blok (trezor ~/.spanek nechá)
set -u

HERE="$(cd "$(dirname "$0")" && pwd -P)"
BIN_DIR="$HOME/.local/bin"
BIN="$BIN_DIR/spanek"
SPANEK_HOME="$HOME/.spanek"
LABEL="eu.nexusstack.spanek"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
ZSHRC="$HOME/.zshrc"
MARK_START="# >>> spanek >>>"
MARK_END="# <<< spanek <<<"

remove_zsh_block() {
  [ -f "$ZSHRC" ] || return 0
  awk -v s="$MARK_START" -v e="$MARK_END" '$0==s{skip=1;next} $0==e{skip=0;next} !skip' "$ZSHRC" > "$ZSHRC.spanek-tmp" \
    && cat "$ZSHRC.spanek-tmp" > "$ZSHRC" && rm -f "$ZSHRC.spanek-tmp"
}

unload_agent() {
  launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || launchctl unload "$PLIST" 2>/dev/null || true
}

if [ "${1:-}" = "--odinstalovat" ]; then
  unload_agent; rm -f "$PLIST"
  remove_zsh_block
  rm -f "$BIN"
  echo "spanek odinstalován."
  echo "Trezor, karanténa a nastavení zůstaly v $SPANEK_HOME — spící projekty jdou dál probudit,"
  echo "když nástroj znovu nainstaluješ. Smaž tu složku ručně, až ji nebudeš potřebovat."
  exit 0
fi

command -v git >/dev/null || { echo "Chybí git."; exit 1; }

# 1) příkaz
mkdir -p "$BIN_DIR"
cp "$HERE/spanek" "$BIN" && chmod 755 "$BIN"
echo "✓ příkaz: $BIN"

# 2) nastavení
mkdir -p "$SPANEK_HOME"; chmod 700 "$SPANEK_HOME"
if [ ! -f "$SPANEK_HOME/config" ]; then
  cp "$HERE/config.example" "$SPANEK_HOME/config"
  echo "✓ nastavení: $SPANEK_HOME/config"
else
  echo "✓ nastavení už existuje, nechávám: $SPANEK_HOME/config"
fi

# 3) zsh: PATH + upozornění při vstupu do spící složky
remove_zsh_block
cat >> "$ZSHRC" <<'EOF'
# >>> spanek >>>
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH";; esac
_spanek_chpwd() { [[ -f .spanek ]] && print -P "%F{yellow}💤 Tento projekt spí. Probuď ho: spanek probud .%f"; }
autoload -Uz add-zsh-hook && add-zsh-hook chpwd _spanek_chpwd
# <<< spanek <<<
EOF
echo "✓ zsh: PATH a upozornění ve spících složkách (~/.zshrc)"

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
  <key>StandardOutPath</key><string>$SPANEK_HOME/planovac.log</string>
  <key>StandardErrorPath</key><string>$SPANEK_HOME/planovac.log</string>
  <key>LowPriorityIO</key><true/>
  <key>Nice</key><integer>10</integer>
</dict>
</plist>
EOF
  unload_agent
  launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null || launchctl load "$PLIST"
  echo "✓ plánovač: každý den v 10:07 (když Mac spí, proběhne po probuzení)"
fi

echo
echo "Hotovo. Otevři nový terminál a zkus:  spanek stav"
