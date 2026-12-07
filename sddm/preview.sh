#!/usr/bin/env bash
# preview.sh — the login theme in a window, without sddm installed or running.
#
# builds a small stand-in for sddm-greeter (preview/, into the cache, once),
# copies this checkout's theme somewhere throwaway, paints it from the palette
# and wallpaper the shell is wearing (sync-sddm.sh), and opens it. nothing is
# installed and nothing outside the cache and a temp dir is touched.
#
#   ./sddm/preview.sh                 1920x1080 window
#   ./sddm/preview.sh --fullscreen    for filming
#   ./sddm/preview.sh --real          the real Wi-Fi name instead of "ubiquity"
#   ./sddm/preview.sh --size 2560x1440
#
# any password logs in (then it starts over for another take); "wrong" is
# turned away. power buttons do nothing. SDDM_PREVIEW_LAYOUTS=us,de for more
# than one keyboard layout on the chip.

set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BUILD="${XDG_CACHE_HOME:-$HOME/.cache}/caelestia/sddm-preview"

DEMO=1
ARGS=()
for a in "$@"; do
    case "$a" in
        --real) DEMO=0 ;;
        *) ARGS+=("$a") ;;
    esac
done

# built once, and again whenever the launcher's source is newer than it
if [[ ! -x $BUILD/sddm-preview || $HERE/preview/main.cpp -nt $BUILD/sddm-preview ]]; then
    echo "preview: building the launcher..." >&2
    cmake -S "$HERE/preview" -B "$BUILD" -G Ninja -DCMAKE_BUILD_TYPE=Release >/dev/null
    cmake --build "$BUILD" >/dev/null
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
theme="$tmp/cykler-caelestia"
cp -r "$HERE/cykler-caelestia" "$theme"
[[ $DEMO -eq 1 ]] && printf '\ndemo=true\n' >> "$theme/theme.conf"

# the shell's palette and wallpaper, as the installed theme would have them
mkdir -p "$theme/users/$(id -un)"
SDDM_THEME_DIR="$theme" "$HERE/sync-sddm.sh" >/dev/null || echo "preview: could not paint from the shell's palette; using the theme's own" >&2

# the font the installed theme carries, if the system does not have it already
font=$(ls "$HERE"/../assets/google-sans-flex/GoogleSansFlex*.ttf 2>/dev/null | head -1 || true)
if [[ -n $font ]]; then
    mkdir -p "$theme/fonts"
    cp "$font" "$theme/fonts/GoogleSansFlex.ttf"
fi

# qt logs to the journal when stderr is not a terminal; keep the theme's errors here
QT_FORCE_STDERR_LOGGING=1 "$BUILD/sddm-preview" "$theme" "${ARGS[@]+"${ARGS[@]}"}"
