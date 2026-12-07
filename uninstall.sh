#!/bin/sh
# Remove everything install.sh added. Safe to re-run. Leaves your other
# settings alone, and does not touch the patched Ghostty (to put the official
# app back, run: sh ghostty-patch/install.sh --restore).
set -eu

REPO=$(cd "$(dirname "$0")" && pwd)
say() { printf '==> %s\n' "$*"; }

# 1. Ghostty: drop the include line and the snippet symlink.
XDG="${XDG_CONFIG_HOME:-$HOME/.config}"
APPSUP="$HOME/Library/Application Support/com.mitchellh.ghostty"
for dir in "$APPSUP" "$XDG/ghostty"; do
  for f in "$dir/config.ghostty" "$dir/config"; do
    if [ -f "$f" ]; then sed -i '' '/^config-file = ?claude-popover.ghostty$/d' "$f"; fi
  done
  if [ -L "$dir/claude-popover.ghostty" ]; then rm "$dir/claude-popover.ghostty"; fi
done
say "Ghostty: include removed"

# 2. Hammerspoon: drop the require line and the module symlink.
if [ -f "$HOME/.hammerspoon/init.lua" ]; then
  sed -i '' '/require("claude-popover")/d' "$HOME/.hammerspoon/init.lua"
fi
if [ -L "$HOME/.hammerspoon/claude-popover.lua" ]; then rm "$HOME/.hammerspoon/claude-popover.lua"; fi
say "Hammerspoon: module removed"

# 3. Claude Code: remove only our hooks, then the hook scripts.
if [ -f "$HOME/.claude/settings.json" ]; then
  osascript -l JavaScript "$REPO/claude/remove-hooks.js" "$HOME/.claude/settings.json"
fi
rm -f "$HOME/.claude/hooks/claude-popover-state.sh" "$HOME/.claude/hooks/claude-popover-startup.sh"
say "Claude Code: hooks removed (a settings.json.bak-claude-popover backup, if any, is left for you to delete)"

# 4. zsh: delete the startup block.
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
if [ -f "$ZSHRC" ]; then sed -i '' '/# >>> claude-popover >>>/,/# <<< claude-popover <<</d' "$ZSHRC"; fi
say "zsh: startup block removed"

# 5. State files and the saved startup command.
C="$HOME/.cache/claude-popover"
rm -f "$C/state" "$C/new" "$C/shell-pid" "$C/startup-command"
rmdir "$C" 2>/dev/null || true

cat <<'EOT'

Next: reload Hammerspoon (menu bar icon > Reload Config), then quit Ghostty
(Cmd+Q) and reopen it. Your background-opacity settings are in your own
Ghostty config and were left as they are.
EOT
