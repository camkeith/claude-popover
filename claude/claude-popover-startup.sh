#!/bin/sh
# First time the popover's shell starts, ask what it should run.
# Later starts print the saved command on stdout (empty means a bare shell).
# Questions go to the terminal, so the shell can capture stdout as the command.
set -u

dir="${CLAUDE_POPOVER_CACHE:-$HOME/.cache/claude-popover}"
agents_dir="${CLAUDE_POPOVER_AGENTS:-$HOME/.claude/agents}"
choice="$dir/startup-command"
tty=/dev/tty
[ -w "$tty" ] || tty=/dev/stderr

say() { printf '%s\n' "$*" >"$tty"; }

if [ -f "$choice" ]; then
  IFS= read -r cmd <"$choice" || cmd=
  printf '%s\n' "$cmd"
  exit 0
fi

mkdir -p "$dir"
: >"$dir/choosing"
list=$(mktemp "${TMPDIR:-/tmp}/claude-popover-menu.XXXXXX")
trap 'rm -f "$dir/choosing" "$list"' EXIT INT TERM

add() { printf '%s\t%s\n' "$1" "$2" >>"$list"; }

if command -v claude >/dev/null 2>&1; then
  add "claude" "Claude Code"
  if [ -d "$agents_dir" ]; then
    for f in "$agents_dir"/*.md; do
      [ -f "$f" ] || continue
      name=${f##*/}
      name=${name%.md}
      case $name in
        *[!A-Za-z0-9_-]*) continue ;;
      esac
      add "claude --agent $name" "$name"
    done
  fi
fi

# Other agent CLIs. Claude is already listed, with the user's own agents.
for pair in \
  "codex:Codex" \
  "gemini:Gemini" \
  "cursor-agent:Cursor Agent" \
  "grok:Grok" \
  "agent:agent"
do
  bin=${pair%%:*}
  label=${pair#*:}
  command -v "$bin" >/dev/null 2>&1 || continue
  add "$bin" "$label"
done

add "__custom__" "Custom command"
add "__shell__" "Nothing, just a shell"

say ""
say "claude-popover"
say ""
say "What should this popover run when it opens?"
say ""

n=0
while IFS= read -r line || [ -n "$line" ]; do
  [ -n "$line" ] || continue
  n=$((n + 1))
  cmd=${line%%	*}
  label=${line#*	}
  printf '  %2d  %s\n' "$n" "$label" >"$tty"
  case $cmd in
    __custom__|__shell__) ;;
    *) printf '      %s\n' "$cmd" >"$tty" ;;
  esac
done <"$list"

say ""
while :; do
  printf 'Number: ' >"$tty"
  IFS= read -r pick <"$tty" || exit 1
  case $pick in
    ''|*[!0-9]*) say "Enter a number from the list."; continue ;;
  esac
  if [ "$pick" -ge 1 ] && [ "$pick" -le "$n" ]; then
    break
  fi
  say "Enter a number from the list."
done

cmd=$(awk -F '\t' -v n="$pick" 'NR == n { print $1; exit }' "$list")
case $cmd in
  __shell__)
    : >"$choice"
    printf '\n'
    ;;
  __custom__)
    while :; do
      printf 'Command: ' >"$tty"
      IFS= read -r custom <"$tty" || exit 1
      custom=$(printf '%s' "$custom" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
      if [ -n "$custom" ]; then
        break
      fi
      say "Type a command."
    done
    printf '%s\n' "$custom" >"$choice"
    printf '%s\n' "$custom"
    ;;
  *)
    printf '%s\n' "$cmd" >"$choice"
    printf '%s\n' "$cmd"
    ;;
esac
