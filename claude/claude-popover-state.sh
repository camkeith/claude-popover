#!/bin/sh
# claude-popover: record what Claude Code in the Ghostty popover is doing, for
# hammerspoon/claude-popover.lua. Called from Claude Code hooks with one argument:
#   start  SessionStart  -> "new" for a fresh or cleared chat, else "idle"
#   busy   UserPromptSubmit
#   idle   Stop, StopFailure
#   end    SessionEnd    -> no state (no Claude in the popover)
[ -n "$GHOSTTY_QUICK_TERMINAL" ] || exit 0 # not the popover
dir="$HOME/.cache/claude-popover"

# Only the Claude started by the popover's shell (pid written by the .zshrc
# block). Sessions sent away with /bg inherit the same environment and
# terminal, but run under Claude's background supervisor instead.
claude_parent=$(ps -o ppid= -p "$PPID" | tr -d ' ')
[ "$claude_parent" = "$(cat "$dir/shell-pid" 2>/dev/null)" ] || exit 0

case "$1" in
  start)
    # The hook gets JSON on stdin; "source" is startup, resume, clear or compact.
    if grep -Eq '"source" *: *"(startup|clear)"'; then state=new; else state=idle; fi
    printf '%s\n' "$state" > "$dir/state" ;;
  end) rm -f "$dir/state" ;;
  *) printf '%s\n' "$1" > "$dir/state" ;;
esac
