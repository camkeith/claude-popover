#!/bin/sh
# claude-popover: record whether Claude Code in the Ghostty popover is idle or busy,
# so Hammerspoon only types /clear into an idle Claude.
# Called from Claude Code hooks with one argument: idle | busy | end
[ -n "$GHOSTTY_QUICK_TERMINAL" ] || exit 0 # only the popover, not other terminals
dir="$HOME/.cache/claude-popover"
mkdir -p "$dir"
case "$1" in
  end) rm -f "$dir/state" ;;
  *) printf '%s\n' "$1" > "$dir/state" ;;
esac
