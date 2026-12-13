#!/usr/bin/env bash
# install-greeter.sh [--current] [--cage] [--monitor NAME] [--greeter-user NAME] -- installs the
# caelestia greetd login screen. needs root.
#
#   --current        also makes it what greetd shows, in /etc/greetd/config.toml
#                    (the old one is kept as config.toml.caelestia-backup)
#   --cage           runs it in cage rather than Hyprland. one screen only, but
#                    lighter, and nothing else of Hyprland's to configure
#   --monitor        the screen the sign-in goes on (DP-1, say; hyprctl monitors
#                    lists them). without it, it follows the mouse. "--monitor ''"
#                    forgets the one set before
#   --greeter-user   the account greetd runs greeters as (default: the one in
#                    config.toml, else "greeter")
#
# it does not switch display managers: that is left to you (see README.md).
#
# what it writes:
#   /usr/lib/caelestia-greeter/greetd-greeter.sh   the launcher
#   /usr/lib/caelestia-greeter/apply-layout.py     puts each account's monitor layout on screen
#   /etc/greetd/caelestia/hyprland.lua             the compositor's config
#   /etc/greetd/caelestia/keyboard.lua             the system's keyboard layout
#   /etc/greetd/caelestia/monitor                  the screen named with --monitor
#   /var/lib/caelestia-greeter/users/<account>/    each account's synced look,
#                                                  theirs to write, the greeter's to read
#   /var/lib/caelestia-greeter/state/              the greeter's own (last pick, cache)
#
# the greeter itself is greeter.qml in the shell's install, so the shell must be
# installed (cmake --install) for it to start.
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CURRENT=0
COMPOSITOR=hyprland
GREETER_USER=""
MONITOR=unset

while [[ $# -gt 0 ]]; do
    case $1 in
        --current) CURRENT=1 ;;
        --cage) COMPOSITOR=cage ;;
        --monitor) MONITOR="${2?--monitor needs a name}"; shift ;;
        --greeter-user) GREETER_USER="${2:?--greeter-user needs a name}"; shift ;;
        *) echo "install-greeter.sh: unknown option $1" >&2; exit 2 ;;
    esac
    shift
done

# overridable so the whole thing can be tried on a scratch tree
ETC="${CAELESTIA_GREETD_ETC:-/etc/greetd}"
LIB="${CAELESTIA_GREETER_LIBDIR:-/usr/lib/caelestia-greeter}"
ROOT="${CAELESTIA_GREETER_ROOT:-/var/lib/caelestia-greeter}"
QML="${CAELESTIA_GREETER_QML:-/etc/xdg/quickshell/caelestia/greeter.qml}"

if [[ $EUID -ne 0 ]]; then
    echo "install-greeter.sh: needs root, run it with sudo" >&2
    exit 1
fi

warn() { echo "install-greeter.sh: $*" >&2; }

# the package manager's own words for installing something, for the messages below
if command -v pacman >/dev/null; then PKG="pacman -S"
elif command -v dnf >/dev/null; then PKG="dnf install"
else PKG="your package manager"; fi

# without greetd there is nothing to switch to, and stopping here keeps anyone from disabling
# their current display manager for one that isn't there
if ! command -v greetd >/dev/null || ! systemctl cat greetd.service >/dev/null 2>&1; then
    warn "greetd is not installed: install it first ($PKG greetd), then run this again"
    exit 1
fi
command -v qs >/dev/null || warn "quickshell (qs) is not installed"
[[ -f $QML ]] || warn "$QML is missing: install the shell first (cmake --build build && sudo cmake --install build)"
# the compositor is written into greetd's command, so without it there would be a login screen
# that can't start: stop instead, as for greetd above
if [[ $COMPOSITOR == cage ]]; then
    if ! command -v cage >/dev/null; then
        warn "cage is not installed: install it first ($PKG cage), then run this again"
        exit 1
    fi
elif ! command -v Hyprland >/dev/null; then
    warn "Hyprland is not installed: install it first (or use --cage), then run this again"
    exit 1
fi

# the greeter account: what greetd already runs greeters as, if it says
if [[ -z $GREETER_USER && -f $ETC/config.toml ]]; then
    GREETER_USER=$(sed -n '/^\[default_session\]/,/^\[/s/^[[:space:]]*user[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$ETC/config.toml" | head -1)
fi
GREETER_USER="${GREETER_USER:-greeter}"
if ! getent passwd "$GREETER_USER" >/dev/null; then
    warn "there is no '$GREETER_USER' account; greetd's package normally makes it"
    exit 1
fi
GREETER_GROUP=$(id -gn "$GREETER_USER")

# the launcher
install -Dm755 "$SRC/greetd/greetd-greeter.sh" "$LIB/greetd-greeter.sh"
install -Dm755 "$SRC/greetd/apply-layout.py" "$LIB/apply-layout.py"

# the compositor's config, and the keyboard layout the console and X use, so
# the password is typed the way it is everywhere else
install -Dm644 "$SRC/greetd/hyprland.lua" "$ETC/caelestia/hyprland.lua"
sed -i "s|^local dir = \".*\"|local dir = \"$ETC/caelestia\"|" "$ETC/caelestia/hyprland.lua"
sed -i "s|/usr/lib/caelestia-greeter/greetd-greeter.sh|$LIB/greetd-greeter.sh|" "$ETC/caelestia/hyprland.lua"

# the screen the sign-in goes on, read by greetd-greeter.sh. only touched when asked, so running
# this again to update doesn't forget it
if [[ $MONITOR != unset ]]; then
    if [[ -n $MONITOR ]]; then
        echo "$MONITOR" > "$ETC/caelestia/monitor"
        chmod 644 "$ETC/caelestia/monitor"
    else
        rm -f "$ETC/caelestia/monitor"
    fi
fi

LAYOUT="" VARIANT=""
if command -v localectl >/dev/null; then
    LAYOUT=$(localectl status 2>/dev/null | sed -n 's/^[[:space:]]*X11 Layout:[[:space:]]*//p' | head -1)
    VARIANT=$(localectl status 2>/dev/null | sed -n 's/^[[:space:]]*X11 Variant:[[:space:]]*//p' | head -1)
fi
{
    echo "-- written by install-greeter.sh from localectl; edits are overwritten"
    echo "hl.config({"
    echo "    input = {"
    [[ -n $LAYOUT ]] && echo "        kb_layout  = \"$LAYOUT\","
    [[ -n $VARIANT ]] && echo "        kb_variant = \"$VARIANT\","
    echo "    },"
    echo "})"
} > "$ETC/caelestia/keyboard.lua"
chmod 644 "$ETC/caelestia/keyboard.lua"

# the greeter's own corner: the last pick, and Qt's caches
install -d -m755 -o root -g root "$ROOT"
install -d -m700 -o "$GREETER_USER" -g "$GREETER_GROUP" "$ROOT/state"

# one directory per account, made now so no other account can take the name:
# owned by the account, which syncs its look into it; group-readable by the
# greeter alone (setgid, so everything synced into it is the greeter's group)
if [[ -L "$ROOT/users" || ( -e "$ROOT/users" && ! -d "$ROOT/users" ) ]]; then
    rm -f "$ROOT/users"
fi
install -d -m755 -o root -g root "$ROOT/users"

UID_LO=$(awk '$1 == "UID_MIN" { print $2 }' /etc/login.defs 2>/dev/null || true)
UID_HI=$(awk '$1 == "UID_MAX" { print $2 }' /etc/login.defs 2>/dev/null || true)
getent passwd | while IFS=: read -r name _ uid _ _ _ shell; do
    (( uid >= ${UID_LO:-1000} && uid <= ${UID_HI:-60000} )) || continue
    [[ $shell == */nologin || $shell == */false ]] && continue
    dir="$ROOT/users/$name"
    if [[ -L "$dir" || ( -e "$dir" && ! -d "$dir" ) ]]; then
        rm -f "$dir"
    fi
    install -d "$dir"
    chown -R -h "$name:$GREETER_GROUP" "$dir"
    chmod 2750 "$dir"
done

if [[ $CURRENT -eq 1 ]]; then
    if [[ $COMPOSITOR == cage ]]; then
        KB=""
        [[ -n $LAYOUT ]] && KB="XKB_DEFAULT_LAYOUT=$LAYOUT "
        [[ -n $VARIANT ]] && KB+="XKB_DEFAULT_VARIANT=$VARIANT "
        COMMAND="env ${KB}cage -s -m last -- $LIB/greetd-greeter.sh"
    else
        # through Hyprland's own launcher where there is one, as it wants to be started; run bare
        # it puts up a warning about it across the login screen
        if command -v start-hyprland >/dev/null; then
            COMMAND="start-hyprland -- -c $ETC/caelestia/hyprland.lua"
        else
            COMMAND="Hyprland -c $ETC/caelestia/hyprland.lua"
        fi
    fi

    VT=1
    if [[ -f $ETC/config.toml ]]; then
        old=$(sed -n '/^\[terminal\]/,/^\[/s/^[[:space:]]*vt[[:space:]]*=[[:space:]]*\([^[:space:]#]*\).*/\1/p' "$ETC/config.toml" | head -1)
        [[ -n $old ]] && VT=$old
        [[ -e $ETC/config.toml.caelestia-backup ]] || cp -p "$ETC/config.toml" "$ETC/config.toml.caelestia-backup"
    fi

    install -d -m755 "$ETC"
    cat > "$ETC/config.toml" <<EOF
# written by cykler-caelestia's install-greeter.sh; the one before is
# config.toml.caelestia-backup

[terminal]
vt = $VT

[default_session]
command = "$COMMAND"
user = "$GREETER_USER"
EOF
    chmod 644 "$ETC/config.toml"
    echo "install-greeter.sh: greetd now starts the caelestia greeter ($COMPOSITOR)"
fi

echo "install-greeter.sh: installed. each account runs greetd/sync-greeter.sh to hand the greeter its look."
