#!/bin/sh
# claude-popover: record what Claude Code in the Ghostty popover is doing, for
# hammerspoon/claude-popover.lua. Called from Claude Code hooks with one argument:
#   start  SessionStart  -> "new" for a fresh or cleared chat, else "idle"
#   busy   UserPromptSubmit
#   idle   Stop, StopFailure
#   end    SessionEnd    -> no state (no Claude in the popover)
#   shell  print the live quick-terminal shell pid, or nothing
dir="$HOME/.cache/claude-popover"

# Print one pid. pgrep from inside Hammerspoon exits 1 and sees nobody, so this
# walks `ps` instead. ps eww includes a process's environment; grep -q only
# answers whether the quick-terminal marker is present.
quick_terminal_shell() {
  candidates=$(/bin/ps -ax -o pid=,ppid=,ucomm= | /usr/bin/awk '
    $3 == "ghostty" { ghosts = ghosts " " $1 }
    { kids[$2] = kids[$2] " " $1; name = $3; sub(/^-/, "", name); if (name == "zsh") zsh[$1] = 1 }
    END {
      q = ghosts
      for (d = 0; d < 8; d++) {
        n = split(q, arr, " ")
        q = ""
        for (i = 1; i <= n; i++) {
          p = arr[i]
          if (p == "" || seen[p]) continue
          seen[p] = 1
          m = split(kids[p], ch, " ")
          for (j = 1; j <= m; j++) {
            c = ch[j]
            if (c == "") continue
            if (zsh[c]) print c
            q = q " " c
          }
        }
      }
    }
  ')
  shells=""
  for p in $candidates; do
    /bin/ps eww -p "$p" -o command= 2>/dev/null | /usr/bin/grep -q 'GHOSTTY_QUICK_TERMINAL=' || continue
    shells="$shells $p"
  done

  roots=""
  for p in $shells; do
    parent=$(/bin/ps -p "$p" -o ppid= 2>/dev/null | /usr/bin/tr -d ' [:space:]')
    case " $shells " in
      *" $parent "*) ;;
      *) roots="$roots $p" ;;
    esac
  done

  parents=$(/bin/ps -ax -o ppid=)
  for p in $roots; do
    printf '%s\n' "$parents" | /usr/bin/grep -q "^ *$p$" || continue
    printf '%s\n' "$p"
    return 0
  done
  for p in $roots $shells; do
    [ -n "$p" ] || continue
    printf '%s\n' "$p"
    return 0
  done
}

if [ "${1:-}" = "shell" ]; then
  quick_terminal_shell
  exit 0
fi

[ -n "$GHOSTTY_QUICK_TERMINAL" ] || exit 0 # not the popover
mkdir -p "$dir"

# Only the Claude started by the popover's shell (pid written by the .zshrc
# block). Sessions sent away with /bg inherit the same environment and
# terminal, but run under Claude's background supervisor instead.
claude_parent=$(/bin/ps -o ppid= -p "$PPID" | /usr/bin/tr -d ' [:space:]')
recorded=$(cat "$dir/shell-pid" 2>/dev/null || true)
if [ "$claude_parent" != "$recorded" ]; then
  # The pid file still names a shell from a Ghostty that has quit. Adopt this
  # Claude's parent when it is the live quick-terminal shell.
  if [ -n "$recorded" ] && /bin/kill -0 "$recorded" 2>/dev/null; then
    exit 0
  fi
  live=$(quick_terminal_shell || true)
  if [ -z "$live" ] || [ "$live" != "$claude_parent" ]; then
    exit 0
  fi
  printf '%s\n' "$claude_parent" > "$dir/shell-pid"
fi

case "$1" in
  start)
    # The hook gets JSON on stdin; "source" is startup, resume, clear or compact.
    if grep -Eq '"source" *: *"(startup|clear)"'; then state=new; else state=idle; fi
    printf '%s\n' "$state" > "$dir/state" ;;
  end) rm -f "$dir/state" ;;
  *) printf '%s\n' "$1" > "$dir/state" ;;
esac
