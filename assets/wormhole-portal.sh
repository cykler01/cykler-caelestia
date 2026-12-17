#!/usr/bin/env bash
#
# wormhole-portal.sh — build and set up AstraSuite/Wormhole, the Material 3
# xdg-desktop-portal backend whose dialogs follow the shell's colours and shapes.
#
# Everything goes under ~/.local and ~/.config, so no root is needed.
#
#   wormhole-portal.sh --status   print the state as key=value lines
#   wormhole-portal.sh --install  fetch, build and install Wormhole, then select it
#   wormhole-portal.sh --remove   remove the files installed here and restore the portal config
#   wormhole-portal.sh --enable   select Wormhole for desktop portals
#   wormhole-portal.sh --disable  put the previous portal config back
#   wormhole-portal.sh --restart  restart xdg-desktop-portal so the change takes effect

set -euo pipefail

REPO_URL="${WORMHOLE_REPO_URL:-https://github.com/AstraSuite/Wormhole.git}"
PREFIX="${HOME}/.local"
BIN_DIR="${PREFIX}/bin"
DATA_DIR="${PREFIX}/share"
CONFIG_DIR="${XDG_CONFIG_HOME:-${HOME}/.config}/xdg-desktop-portal"
CONFIG_FILE="${CONFIG_DIR}/portals.conf"
BACKUP_FILE="${CONFIG_DIR}/portals.conf.bak-wormhole"
SOURCE_DIR="${XDG_CACHE_HOME:-${HOME}/.cache}/cykler-caelestia/wormhole"
BUILD_DIR="${SOURCE_DIR}/build"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORTAL_FIX_PATCH="${SCRIPT_DIR}/wormhole-wallpaper-fix.patch"
WORMHOLE_BIN="${BIN_DIR}/wormhole"
MARKER="# Written by cykler-caelestia for AstraSuite/Wormhole"

say() {
    printf '==> %s\n' "$*"
}

fail() {
    printf 'ERROR: %s\n' "$*"
    exit 1
}

have() {
    command -v "$1" >/dev/null 2>&1
}

wormhole_binary() {
    if [[ -x $WORMHOLE_BIN ]]; then
        printf '%s' "$WORMHOLE_BIN"
    elif have wormhole; then
        command -v wormhole
    fi
}

wormhole_installed() {
    [[ -n $(wormhole_binary) ]] || return 1
    [[ -f "${DATA_DIR}/xdg-desktop-portal/portals/wormhole.portal" || -f /usr/share/xdg-desktop-portal/portals/wormhole.portal || -f /usr/local/share/xdg-desktop-portal/portals/wormhole.portal ]]
}

# Upstream returns (u, a{sv}) from the Wallpaper portal methods, but xdg-desktop-portal expects
# only (u), so accepting the wallpaper dialog failed. Returns 0 if just applied, 1 if absent or
# already applied, and 2 if the source no longer matches the patch.
apply_portal_fix() {
    [[ -f $PORTAL_FIX_PATCH && -d $SOURCE_DIR/.git ]] || return 1
    if git -C "$SOURCE_DIR" apply --reverse --check "$PORTAL_FIX_PATCH" >/dev/null 2>&1; then
        return 1
    fi
    if git -C "$SOURCE_DIR" apply --check "$PORTAL_FIX_PATCH" >/dev/null 2>&1; then
        git -C "$SOURCE_DIR" apply "$PORTAL_FIX_PATCH"
        return 0
    fi
    return 2
}


portal_conf_is_wormhole() {
    [[ -f $CONFIG_FILE ]] && grep -Eq '^[[:space:]]*[^#;]*wormhole' "$CONFIG_FILE"
}

restart_portals() {
    # Make the session bus read the new service files and start the patched portal service.
    # The session bus is often older than ~/.local/share/dbus-1/services (for example when the
    # shell was already running when the plugin was installed), so without ReloadConfig the
    # portal backend is not activatable until the next login.
    if ! have systemctl; then
        if have busctl; then
            busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig >/dev/null 2>&1 || true
        fi
        return 0
    fi
    systemctl --user daemon-reload 2>/dev/null || true
    if have busctl; then
        busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus ReloadConfig >/dev/null 2>&1 || true
    fi
    systemctl --user restart xdg-desktop-portal.service 2>/dev/null || true
}

enable_portal() {
    mkdir -p "$CONFIG_DIR"
    if [[ -f $CONFIG_FILE ]] && ! portal_conf_is_wormhole && [[ ! -e $BACKUP_FILE ]]; then
        cp "$CONFIG_FILE" "$BACKUP_FILE"
    fi
    {
        printf '%s\n' "$MARKER"
        printf '[preferred]\n'
        printf 'default=hyprland;gtk\n'
        # NOTE(fork): send the dialogs Wormhole implements to Wormhole, keep the rest on the
        # existing backends. Screenshot stays on Hyprland/GTK: the shell uses its own screenshot
        # region picker and colour picker, and Wormhole's versions do not work as wanted.
        printf 'org.freedesktop.impl.portal.Access=wormhole;gtk\n'
        printf 'org.freedesktop.impl.portal.Account=wormhole;gtk\n'
        printf 'org.freedesktop.impl.portal.AppChooser=wormhole;gtk\n'
        printf 'org.freedesktop.impl.portal.Camera=wormhole;hyprland;gtk\n'
        printf 'org.freedesktop.impl.portal.DynamicLauncher=wormhole;gtk\n'
        printf 'org.freedesktop.impl.portal.FileChooser=wormhole;gtk\n'
        printf 'org.freedesktop.impl.portal.ScreenCast=wormhole;hyprland;gtk\n'
        printf 'org.freedesktop.impl.portal.Wallpaper=wormhole;gtk\n'
        printf 'org.freedesktop.impl.portal.Screenshot=hyprland;gtk\n'
    } >"$CONFIG_FILE"
}

disable_portal() {
    if have systemctl; then
        systemctl --user stop xdg-desktop-portal-wormhole.service 2>/dev/null || true
    fi
    [[ -f $CONFIG_FILE ]] || return 0
    grep -qF "$MARKER" "$CONFIG_FILE" || return 0
    if [[ -f $BACKUP_FILE ]]; then
        mv "$BACKUP_FILE" "$CONFIG_FILE"
    else
        rm -f "$CONFIG_FILE"
    fi
}

status() {
    local installed=0 configured=0 source=0 service="inactive"
    wormhole_installed && installed=1
    portal_conf_is_wormhole && configured=1
    [[ -d $SOURCE_DIR/.git ]] && source=1
    service=$(systemctl --user is-active xdg-desktop-portal.service 2>/dev/null || true)
    [[ -n $service ]] || service="inactive"
    printf 'installed=%s\n' "$installed"
    printf 'configured=%s\n' "$configured"
    printf 'portalService=%s\n' "$service"
    printf 'source=%s\n' "$source"
    printf 'binary=%s\n' "$(wormhole_binary || true)"
}

install_wormhole() {
    local jobs=2 patch_state=1
    if have nproc; then
        jobs=$(nproc)
    fi

    if wormhole_installed; then
        if [[ -d $SOURCE_DIR/.git && -d $BUILD_DIR ]]; then
            apply_portal_fix || patch_state=$?
            if [[ $patch_state -eq 0 ]]; then
                say "Rebuilding Wormhole with the wallpaper portal fix"
                cmake --build "$BUILD_DIR" --parallel "$jobs"
                cmake --install "$BUILD_DIR"
            elif [[ $patch_state -eq 2 ]]; then
                say "Could not apply the wallpaper portal fix; the source may have changed upstream."
            else
                say "Wormhole is already installed in ${PREFIX}"
            fi
        else
            say "Wormhole is already installed in ${PREFIX}"
        fi
    else
        have git || fail "git is needed to fetch Wormhole"
        have cmake || fail "cmake is needed to build Wormhole"
        if ! have c++ && ! have g++ && ! have clang++; then
            fail "a C++ compiler (c++, g++ or clang++) is needed to build Wormhole"
        fi

        if [[ -d $SOURCE_DIR/.git ]]; then
            say "Updating the Wormhole source"
            git -C "$SOURCE_DIR" pull --ff-only --quiet || say "Could not update the source; using the copy already there."
        elif [[ -e $SOURCE_DIR ]]; then
            fail "${SOURCE_DIR} exists but is not a git checkout; remove it and try again"
        else
            say "Fetching Wormhole from ${REPO_URL}"
            mkdir -p "$(dirname "$SOURCE_DIR")"
            git clone --depth 1 --quiet "$REPO_URL" "$SOURCE_DIR"
        fi

        apply_portal_fix || patch_state=$?
        if [[ $patch_state -eq 2 ]]; then
            say "Could not apply the wallpaper portal fix; the source may have changed upstream."
        fi

        say "Configuring Wormhole"
        # CMAKE_INSTALL_LIBDIR=share puts the systemd user unit in ~/.local/share/systemd/user,
        # where the user manager looks for units, rather than ~/.local/lib/systemd/user
        cmake -S "$SOURCE_DIR" -B "$BUILD_DIR" \
            -DCMAKE_BUILD_TYPE=Release \
            -DCMAKE_INSTALL_PREFIX="$PREFIX" \
            -DCMAKE_INSTALL_LIBDIR=share \
            -DWORMHOLE_VERSION="${WORMHOLE_VERSION:-1.0.0}"

        say "Building Wormhole (this can take a few minutes)"
        cmake --build "$BUILD_DIR" --parallel "$jobs"

        say "Installing Wormhole into ${PREFIX}"
        cmake --install "$BUILD_DIR"
    fi

    enable_portal
    restart_portals
    say "Wormhole is installed and selected for desktop portals. Log out and back in if an app keeps the old dialog."
}

remove_wormhole() {
    disable_portal
    if have systemctl; then
        systemctl --user stop xdg-desktop-portal-wormhole.service 2>/dev/null || true
    fi
    rm -f "${BIN_DIR}/wormhole" \
        "${BIN_DIR}/xdg-desktop-portal-wormhole" \
        "${DATA_DIR}/xdg-desktop-portal/portals/wormhole.portal" \
        "${DATA_DIR}/dbus-1/services/org.freedesktop.impl.portal.Desktop.wormhole.service" \
        "${DATA_DIR}/systemd/user/xdg-desktop-portal-wormhole.service" \
        "${DATA_DIR}/xdg-desktop-portal/wormhole-portals.conf"
    restart_portals
    say "Wormhole was removed and the previous portal settings were put back."
}

case "${1:---status}" in
    --status)
        status
        ;;
    --install)
        install_wormhole
        ;;
    --remove)
        remove_wormhole
        ;;
    --enable)
        wormhole_installed || fail "Wormhole is not installed yet"
        enable_portal
        restart_portals
        say "Desktop portals now use Wormhole."
        ;;
    --disable)
        disable_portal
        restart_portals
        say "Desktop portals no longer use Wormhole."
        ;;
    --restart)
        restart_portals
        say "Restarted xdg-desktop-portal."
        ;;
    *)
        fail "Unknown option: $1 (use --status, --install, --remove, --enable, --disable or --restart)"
        ;;
esac
