#!/usr/bin/env bash

# NOTE(fork): the QR & barcode scanner plugin. Picks a region of the screen and
# decodes every QR code and barcode in it with zbarimg (the zbar package).
# What it does with the result is the plugin's action setting: "copy" (the
# default) puts it on the clipboard, and "open" hands it to the desktop's own
# handler, falling back to a copy when nothing will open it. Backs the
# launcher's qrscan action, the right-click menu entry, the hot corner and the
# Super + Shift + Q keybind.

mode=${1:-copy}

if ! command -v zbarimg >/dev/null 2>&1; then
    notify-send -a caelestia-shell -u low "QR & barcode scanner" "zbarimg is not installed (the zbar package)"
    exit 1
fi

region=$(slurp)
[ -z "$region" ] && exit 0

codes=$(grim -g "$region" - | zbarimg --quiet --raw - 2>/dev/null)

if [ -z "$codes" ]; then
    notify-send -a caelestia-shell -u low "QR & barcode scanner" "No QR code or barcode found"
    exit 0
fi

if [ "$mode" = "open" ]; then
    if xdg-open "$codes" >/dev/null 2>&1; then
        notify-send -a caelestia-shell "QR & barcode scanner" "Code opened"
        exit 0
    fi

    printf '%s' "$codes" | wl-copy
    notify-send -a caelestia-shell -u low "QR & barcode scanner" "Could not open the code; copied to clipboard instead"
    exit 0
fi

printf '%s' "$codes" | wl-copy
notify-send -a caelestia-shell "QR & barcode scanner" "Code copied to clipboard"
