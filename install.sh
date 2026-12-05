#!/bin/sh
# Install claude-popover. Safe to re-run.
# Files are symlinked from this repo, so keep the repo where it is
# (or re-run this script after moving it).
set -eu

REPO=$(cd "$(dirname "$0")" && pwd)
say() { printf '==> %s\n' "$*"; }

[ "$(uname)" = Darwin ] || { echo "claude-popover is macOS only." >&2; exit 1; }
for app in Ghostty Hammerspoon; do
  [ -d "/Applications/$app.app" ] || {
    echo "Install $app first: brew install --cask $(echo "$app" | tr '[:upper:]' '[:lower:]')" >&2
    exit 1
  }
done

# 1. Ghostty: include the popover settings from your main config file.
XDG="${XDG_CONFIG_HOME:-$HOME/.config}"
APPSUP="$HOME/Library/Application Support/com.mitchellh.ghostty"
GCONF=""
for f in "$APPSUP/config.ghostty" "$APPSUP/config" "$XDG/ghostty/config.ghostty" "$XDG/ghostty/config"; do
  if [ -f "$f" ]; then GCONF=$f; break; fi
done
if [ -z "$GCONF" ]; then
  GCONF="$XDG/ghostty/config.ghostty"
  mkdir -p "$(dirname "$GCONF")"
  touch "$GCONF"
fi
ln -sf "$REPO/ghostty/claude-popover.ghostty" "$(dirname "$GCONF")/claude-popover.ghostty"
grep -qx 'config-file = ?claude-popover.ghostty' "$GCONF" ||
  printf '\nconfig-file = ?claude-popover.ghostty\n' >> "$GCONF"
say "Ghostty: $GCONF includes claude-popover.ghostty"

# 2. Hammerspoon: load the module from init.lua.
mkdir -p "$HOME/.hammerspoon"
ln -sf "$REPO/hammerspoon/claude-popover.lua" "$HOME/.hammerspoon/claude-popover.lua"
grep -qs 'require("claude-popover")' "$HOME/.hammerspoon/init.lua" ||
  printf '\nclaudePopover = require("claude-popover")\n' >> "$HOME/.hammerspoon/init.lua"
say "Hammerspoon: ~/.hammerspoon/init.lua requires claude-popover"

# 3. Claude Code: hooks that record idle/busy for the popover session.
mkdir -p "$HOME/.claude/hooks"
ln -sf "$REPO/claude/claude-popover-state.sh" "$HOME/.claude/hooks/claude-popover-state.sh"
ln -sf "$REPO/claude/claude-popover-startup.sh" "$HOME/.claude/hooks/claude-popover-startup.sh"
SETTINGS="$HOME/.claude/settings.json"
# Back up once, so re-running never overwrites the pre-install copy.
if [ -f "$SETTINGS" ] && [ ! -e "$SETTINGS.bak-claude-popover" ]; then
  cp "$SETTINGS" "$SETTINGS.bak-claude-popover"
fi
osascript -l JavaScript "$REPO/claude/add-hooks.js" "$SETTINGS"
say "Claude Code: hooks added to $SETTINGS (backup: settings.json.bak-claude-popover)"

# 4. zsh: on the first popover shell, ask what to run. An existing block
#    is replaced, so re-running the installer picks up changes.
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
touch "$ZSHRC"
sed -i '' '/# >>> claude-popover >>>/,/# <<< claude-popover <<</d' "$ZSHRC"
cat >> "$ZSHRC" <<'EOF'
# >>> claude-popover >>> first popover open asks what to run
if [[ -n $GHOSTTY_QUICK_TERMINAL && -z $CLAUDECODE && $SHLVL -eq 1 && -o interactive ]]; then
  mkdir -p ~/.cache/claude-popover
  print -r -- $$ > ~/.cache/claude-popover/shell-pid # lets the hooks find this shell's claude
  cmd=$(~/.claude/hooks/claude-popover-startup.sh)
  if [[ -n $cmd ]]; then
    while :; do
      eval "$cmd"
      # Cmd+N sends a Claude chat away with /bg and leaves this flag: start again.
      [[ -e ~/.cache/claude-popover/new ]] || break
      rm -f ~/.cache/claude-popover/new
    done
  fi
fi
# <<< claude-popover <<<
EOF
say "zsh: $ZSHRC asks what the popover should run, the first time it opens"

cat <<'EOF'

Next:
  1. System Settings > Privacy & Security > Accessibility: allow Hammerspoon
     (it handles Option+Space; Ghostty needs no permission).
  2. Reload Hammerspoon (menu bar icon > Reload Config).
  3. Quit Ghostty completely (Cmd+Q) and reopen it.
EOF
