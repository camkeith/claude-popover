#!/bin/sh
# Build Ghostty.app from source with rounded-quick-terminal.patch applied.
#
# Usage: sh build.sh [VERSION]
#   VERSION defaults to the version of /Applications/Ghostty.app (e.g. 1.4.0).
#
# Clones tag vVERSION into $HOME/.cache/claude-popover/ghostty-build, fetches the
# exact Zig version that tag asks for (build.zig.zon minimum_zig_version) from
# ziglang.org into $HOME/.cache/claude-popover/zig-<ver> (no global install),
# applies the patch, builds a ReleaseFast native app, and prints the path of the
# built Ghostty.app as the last line on stdout. Progress goes to stderr.
# Safe to re-run.
set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
PATCH="$SCRIPT_DIR/rounded-quick-terminal.patch"
CACHE="$HOME/.cache/claude-popover"
SRC="$CACHE/ghostty-build"
INSTALLED_APP=/Applications/Ghostty.app
REPO=https://github.com/ghostty-org/ghostty

log() { printf '==> %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[ -f "$PATCH" ] || die "patch not found: $PATCH"

# 1. Version
if [ $# -ge 1 ]; then
    VERSION=${1#v}
else
    [ -x "$INSTALLED_APP/Contents/MacOS/ghostty" ] || die "no $INSTALLED_APP; pass a version, e.g. sh build.sh 1.4.0"
    VERSION=$("$INSTALLED_APP/Contents/MacOS/ghostty" +version | awk '$1 == "-" && $2 == "version:" { print $3; exit }')
    [ -n "$VERSION" ] || die "could not read version from $INSTALLED_APP"
fi
TAG="v$VERSION"
log "Ghostty $TAG"

# 2. Source at the tag (shallow)
mkdir -p "$CACHE"
if [ ! -d "$SRC/.git" ]; then
    log "cloning $REPO at $TAG"
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$TAG" "$REPO" "$SRC"
fi
cd "$SRC"
if ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    log "fetching tag $TAG"
    git fetch --quiet --depth 1 origin "refs/tags/$TAG:refs/tags/$TAG"
fi
TAG_COMMIT=$(git rev-parse "$TAG^{commit}")
if [ "$(git rev-parse HEAD)" != "$TAG_COMMIT" ]; then
    log "checking out $TAG"
    git -c advice.detachedHead=false checkout --quiet --force "$TAG"
fi

# 3. Patch (skip if this exact patch is already applied; otherwise reset to the tag first)
if git apply --reverse --check "$PATCH" 2>/dev/null; then
    log "patch already applied"
else
    git reset --quiet --hard "$TAG_COMMIT"
    log "applying $(basename "$PATCH")"
    git apply "$PATCH"
fi
git diff --stat >&2

# 4. Zig: the exact version build.zig.zon names, from ziglang.org
ZIG_VERSION=$(sed -n 's/.*minimum_zig_version *= *"\([^"]*\)".*/\1/p' build.zig.zon)
[ -n "$ZIG_VERSION" ] || die "minimum_zig_version not found in build.zig.zon"
ZIG_DIR="$CACHE/zig-$ZIG_VERSION"
ZIG="$ZIG_DIR/zig"
if [ ! -x "$ZIG" ] || [ "$("$ZIG" version)" != "$ZIG_VERSION" ]; then
    case $(uname -m) in
        arm64) ZIG_ARCH=aarch64 ;;
        x86_64) ZIG_ARCH=x86_64 ;;
        *) die "unsupported arch $(uname -m)" ;;
    esac
    TMP=$(mktemp -d "$CACHE/zig-download.XXXXXX")
    trap 'rm -rf "$TMP"' EXIT
    log "downloading Zig $ZIG_VERSION ($ZIG_ARCH-macos) from ziglang.org"
    curl -fsSL https://ziglang.org/download/index.json -o "$TMP/index.json"
    # "<tarball url> <sha256>" for this version/platform.
    ZIG_INFO=$(/usr/bin/python3 -I -c '
import json, sys
d = json.load(open(sys.argv[1]))[sys.argv[2]][sys.argv[3]]
print(d["tarball"], d["shasum"])
' "$TMP/index.json" "$ZIG_VERSION" "$ZIG_ARCH-macos") || die "Zig $ZIG_VERSION not in ziglang.org index"
    ZIG_URL=${ZIG_INFO% *}
    ZIG_SHA=${ZIG_INFO#* }
    curl -fsSL "$ZIG_URL" -o "$TMP/zig.tar.xz"
    echo "$ZIG_SHA  $TMP/zig.tar.xz" | shasum -a 256 -c - >&2
    mkdir -p "$TMP/x"
    tar -xJf "$TMP/zig.tar.xz" -C "$TMP/x" --strip-components=1
    rm -rf "$ZIG_DIR"
    mv "$TMP/x" "$ZIG_DIR"
    rm -rf "$TMP"
    trap - EXIT
fi
log "using Zig $("$ZIG" version) at $ZIG"

# 5. Build. -Dxcframework-target=native builds only this Mac's arch (faster).
# The Xcode configuration for any non-Debug optimize mode is ReleaseLocal.
log "building (zig build -Doptimize=ReleaseFast); this takes several minutes"
ZIG_GLOBAL_CACHE_DIR="$CACHE/zig-global-cache" \
    "$ZIG" build -Doptimize=ReleaseFast -Dxcframework-target=native >&2

APP="$SRC/macos/build/ReleaseLocal/Ghostty.app"
[ -x "$APP/Contents/MacOS/ghostty" ] || die "build finished but $APP is missing"
"$APP/Contents/MacOS/ghostty" +version | grep -q "version: $VERSION\$" \
    || die "built app does not report version $VERSION"
log "built Ghostty $VERSION"
echo "$APP"
