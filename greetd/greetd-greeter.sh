#!/usr/bin/env bash
# greetd-greeter.sh -- starts the caelestia login screen. greetd runs it inside
# a compositor (greetd/hyprland.conf, or cage) as the greeter user.
#
# the greeter looks like whichever account was signed in to last: its copy of
# that account's config, scheme and wallpaper (sync-greeter.sh) becomes HOME,
# and USER is that account, so the canvas reads both as it would in a session.
# picking a different account on screen writes its name to state/user, leaves
# state/restart, and quits; this loop starts the greeter again as that account.
#
# CAELESTIA_GREETER_ROOT  the synced looks and the greeter's state
#                         (default /var/lib/caelestia-greeter)
# CAELESTIA_GREETER_QML   the greeter's entry point
#                         (default /etc/xdg/quickshell/caelestia/greeter.qml)
# CAELESTIA_GREETD_ETC    where caelestia/monitor is read from (default /etc/greetd)

set -u

ROOT="${CAELESTIA_GREETER_ROOT:-/var/lib/caelestia-greeter}"
QML="${CAELESTIA_GREETER_QML:-/etc/xdg/quickshell/caelestia/greeter.qml}"
STATE="$ROOT/state"

export CAELESTIA_GREETER_STATE="$STATE"
# the greeter's own scratch space; HOME below is the account's copy, which the
# greeter may only read
export XDG_CACHE_HOME="$STATE/cache"
export XDG_DATA_HOME="$STATE/data"
mkdir -p "$XDG_CACHE_HOME" "$XDG_DATA_HOME" 2>/dev/null || true
# HOME decides where config and state are read from, so nothing from the
# greeter user's own environment may override it
unset XDG_CONFIG_HOME XDG_STATE_HOME

# the screen the sign-in sits on, if one is named (install-greeter.sh --monitor)
MONITOR=$(head -n1 "${CAELESTIA_GREETD_ETC:-/etc/greetd}/caelestia/monitor" 2>/dev/null | tr -cd '[:alnum:]._-')
if [[ -n $MONITOR ]]; then export CAELESTIA_GREETER_MONITOR="$MONITOR"; fi

UID_MIN=$(awk '$1 == "UID_MIN" { print $2 }' /etc/login.defs 2>/dev/null)
UID_MAX=$(awk '$1 == "UID_MAX" { print $2 }' /etc/login.defs 2>/dev/null)
export CAELESTIA_GREETER_UID_MIN="${UID_MIN:-1000}"
export CAELESTIA_GREETER_UID_MAX="${UID_MAX:-60000}"

# an account that can sign in: in the ordinary uid range, with a login shell
can_sign_in() {
    local uid shell
    IFS=: read -r _ _ uid _ _ _ shell < <(getent passwd "$1") || return 1
    [[ -n $uid ]] || return 1
    (( uid >= CAELESTIA_GREETER_UID_MIN && uid <= CAELESTIA_GREETER_UID_MAX )) || return 1
    [[ $shell != */nologin && $shell != */false ]]
}

# the account's monitor and keyboard layouts, on the login screen's Hyprland (apply-layout.py)
apply_layout() {
    [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && -d $1 ]] || return 0
    command -v hyprctl >/dev/null && command -v python3 >/dev/null || return 0
    python3 -I "$(dirname "$(readlink -f "$0")")/apply-layout.py" "$1" 2>/dev/null || true
}

pick_user() {
    local name
    name=$(head -n1 "$STATE/user" 2>/dev/null | tr -cd '[:alnum:]._-')
    if [[ -n $name ]] && can_sign_in "$name"; then
        echo "$name"
        return
    fi
    # nobody remembered: an account with a synced look, else the first one
    for dir in "$ROOT"/users/*/current; do
        name=$(basename "$(dirname "$dir")")
        if can_sign_in "$name"; then
            echo "$name"
            return
        fi
    done
    getent passwd | while IFS=: read -r name _ uid _ _ _ shell; do
        if (( uid >= CAELESTIA_GREETER_UID_MIN && uid <= CAELESTIA_GREETER_UID_MAX )) && [[ $shell != */nologin && $shell != */false ]]; then
            echo "$name"
            break
        fi
    done
}

# what the greeter prints, kept where it can be found after a failed start: state/greeter.log
# (root-only), the one before as greeter.log.old
LOG="$STATE/greeter.log"
[[ -f $LOG ]] && mv -f "$LOG" "$LOG.old" 2>/dev/null
: > "$LOG" 2>/dev/null || LOG=/dev/null

# a handful of account switches is plenty; this only stops a broken state
# file from spinning forever
for _ in $(seq 1 20); do
    rm -f "$STATE/restart"

    user=$(pick_user)
    look="$ROOT/users/$user/current"
    # an account that has not synced yet still signs in, in the shell's
    # default look, from an empty home
    if [[ ! -d $look || ! -r $look ]]; then
        look="$STATE/empty-home"
        mkdir -p "$look" 2>/dev/null || true
    fi

    apply_layout "$look/.local/state/caelestia"

    HOME="$look" USER="$user" LOGNAME="$user" qs -p "$QML" >> "$LOG" 2>&1

    [[ -e $STATE/restart ]] || break
done
