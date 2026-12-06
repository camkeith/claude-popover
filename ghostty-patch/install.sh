#!/bin/sh
# Swap /Applications/Ghostty.app for the patched build (or back again).
#
# Usage:
#   sh install.sh [PATH/TO/Ghostty.app]   install the patched app
#                                          (default: build.sh's output)
#   sh install.sh --restore                put the original app back
#
# Your terminal is probably Ghostty itself, so the script detaches into the
# background, waits until you quit Ghostty (up to 10 minutes), swaps the app,
# and reopens it. Progress is logged to $HOME/.cache/claude-popover/install.log.
set -eu

CACHE="$HOME/.cache/claude-popover"
TARGET=/Applications/Ghostty.app
BACKUP="$CACHE/Ghostty-original.app"
DEFAULT_APP="$CACHE/ghostty-build/macos/build/ReleaseLocal/Ghostty.app"
LOG="$CACHE/install.log"
TIMEOUT=600

die() { printf 'error: %s\n' "$*" >&2; exit 1; }

MODE=install
case ${1:-} in
    -h|--help) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    --restore) MODE=restore; SRC_APP=$BACKUP ;;
    -*) die "unknown option: $1" ;;
    *) SRC_APP=${1:-$DEFAULT_APP} ;;
esac

[ -x "$SRC_APP/Contents/MacOS/ghostty" ] || die "not a Ghostty.app: $SRC_APP"
SRC_APP=$(CDPATH='' cd -- "$SRC_APP" && pwd)

# Foreground part: print instructions, then re-run this script detached so it
# survives Ghostty closing the terminal it was started from.
if [ -z "${GHOSTTY_SWAP_DETACHED:-}" ]; then
    mkdir -p "$CACHE"
    if [ "$MODE" = restore ]; then
        echo "Will restore the original Ghostty from $BACKUP"
        echo "Now quit Ghostty (Cmd+Q); it will reopen with the original build."
        set -- --restore
    else
        echo "Will install $SRC_APP"
        echo "Now quit Ghostty (Cmd+Q); it will reopen patched."
        set -- "$SRC_APP"
    fi
    echo "(waits up to $((TIMEOUT / 60)) minutes; log: $LOG)"
    GHOSTTY_SWAP_DETACHED=1 nohup /bin/sh "$0" "$@" >>"$LOG" 2>&1 </dev/null &
    exit 0
fi

# Detached part.
trap '' HUP
echo "--- $(date) $MODE $SRC_APP"

ghostty_running() {
    # grep -q closes the pipe early; ps then writes "Broken pipe" and, under
    # set -e, can kill this wait. awk reads the whole list.
    /bin/ps -axo comm= | /usr/bin/awk 'END { exit !found } /\/[Gg]hostty\.app\/Contents\/MacOS\/ghostty$/ { found = 1 }'
}

waited=0
while ghostty_running; do
    [ "$waited" -lt "$TIMEOUT" ] || die "Ghostty still running after $TIMEOUT s; nothing changed"
    sleep 1
    waited=$((waited + 1))
done
echo "Ghostty has quit (waited ${waited}s)"

if [ "$MODE" = restore ]; then
    # Keep the patched app next to the backup rather than deleting it.
    if [ -e "$TARGET" ]; then
        rm -rf "$CACHE/Ghostty-replaced.app"
        mv "$TARGET" "$CACHE/Ghostty-replaced.app"
    fi
    mv "$BACKUP" "$TARGET"
else
    if [ -e "$TARGET" ]; then
        if codesign -dv "$TARGET" 2>&1 | grep -q '^Signature=adhoc'; then
            # Already a local (ad-hoc signed) build: don't let it overwrite
            # the backup of the real original.
            echo "existing $TARGET is a local build; replacing it, keeping backup"
            rm -rf "$TARGET"
        else
            rm -rf "$BACKUP"
            mv "$TARGET" "$BACKUP"
            echo "backed up original to $BACKUP"
        fi
    fi
    ditto "$SRC_APP" "$TARGET"
fi
echo "installed: $("$TARGET/Contents/MacOS/ghostty" +version | head -1)"

# Open by path so LaunchServices can't pick the backup or build copy instead.
# `open` passes its environment on to Ghostty. Give it only what a normally
# opened app has (this script may run from a terminal or an agent, whose
# NO_COLOR, CLAUDECODE, SHLVL and the like would reach the popover's shell).
env -i HOME="$HOME" USER="${USER:-$(id -un)}" LOGNAME="${LOGNAME:-$(id -un)}" \
    SHELL="${SHELL:-/bin/zsh}" TMPDIR="${TMPDIR:-/tmp/}" LANG="${LANG:-en_US.UTF-8}" \
    PATH=/usr/bin:/bin:/usr/sbin:/sbin open -a "$TARGET"
echo "done"
