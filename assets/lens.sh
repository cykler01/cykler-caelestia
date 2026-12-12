#!/usr/bin/env bash

# NOTE(fork): Google Lens for a screen region. The capture goes straight to Google's own image
# upload, which answers with a Lens session link, so no third-party image host is involved. The old
# uguu.se host stopped resolving, which is what made it say the upload failed; catbox and the other
# hosts were tried too, but Lens would not open an image from them (uploadbyurl answers 404).
#
# The consent cookie skips the consent page Google otherwise answers with for this upload.
#
# Any arguments are the browser command to open the result in (Nexus → Apps → Web browser); with
# none, the desktop's default browser opens it through xdg-open.

image=$(mktemp --tmpdir caelestia-lens.XXXXXX.png)
trap 'rm -f "$image"' EXIT

region=$(slurp)
[ -z "$region" ] && exit 0

if ! grim -g "$region" "$image"; then
    notify-send -a caelestia-shell -u low "Google Lens" "Unable to capture the selected region"
    exit 1
fi

lens_url=$(curl \
    --silent --show-error --fail \
    --max-time 30 \
    --user-agent "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36" \
    --cookie "SOCS=CAESHAgBEhJnd3NfMjAyMzA4MTAtMF9SQzIaAmVuIAEaBgiA_LyaBg" \
    --output /dev/null \
    --write-out '%{redirect_url}' \
    --form "encoded_image=@$image" \
    --form "image_content=" \
    "https://www.google.com/searchbyimage/upload?hl=en&gl=us" 2>/dev/null)

case "$lens_url" in
    *consent.google.com*) lens_url="" ;;
esac

if [ -z "$lens_url" ]; then
    notify-send -a caelestia-shell -u low "Google Lens" "Image upload failed"
    exit 1
fi

if [ $# -gt 0 ]; then
    setsid -f "$@" "$lens_url" >/dev/null 2>&1
else
    xdg-open "$lens_url" >/dev/null 2>&1
fi
notify-send -a caelestia-shell "Google Lens" "Analysis opened in your browser"
