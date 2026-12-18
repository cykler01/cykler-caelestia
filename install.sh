#!/usr/bin/env bash
#
# install.sh — full first-time install of cykler-caelestia (Arch Linux or Fedora)
#
# Usage:
#   ./install.sh                        # install dependencies, then build and install;
#                                       # the window when one can open, this terminal otherwise
#   ./install.sh --install-deps false   # skip dependencies (already installed)
#   ./install.sh --repo-only            # pass through: skip AUR packages / Fedora source builds
#   ./install.sh --yes                  # don't ask for confirmation (for scripting/CI)
#   ./install.sh --no-ping              # don't count this install anonymously
#   ./install.sh --gui                  # do all of this from a window (or say why it cannot)
#   ./install.sh --terminal             # stay here, even where a window would open
#   ./install.sh --modules 'plugin;shell'  # build only these (default: extras;plugin;shell)
#   ./install.sh --with login-screen    # also install an add-on (repeatable, or comma separated)
#   ./install.sh --with keybinds        # the Caelestia Hyprland config, so the keys work
#   ./install.sh --with wormhole        # AstraSuite's Material 3 desktop portals, built into ~/.local
#   ./install.sh --with all             # every add-on
#   ./install.sh --without login-screen # drop one again
#   ./install.sh --list-addons          # what the add-ons are, one per line
#   ./install.sh --apps foot,firefox    # also install these apps ('all', or '' for none)
#   ./install.sh --list-apps            # what the apps are, one per line
#   ./install.sh --features ocr,fonts   # only these optional dependency groups
#   ./install.sh --features ''          # required dependencies only
#   ./install.sh --list-features        # what the groups are, one per line
#
# The shell installs into its own prefix. Add-ons are the things that write
# somewhere else - another package's theme directory, /etc, your home - so none
# of them happen unless they are asked for by name.
#
# Run it from a checkout of the repo, or from anywhere to clone it first.

set -euo pipefail

REPO_URL="https://github.com/cykler-caelestia/shell.git"

INSTALL_DEPS=true
REPO_ONLY=false
# unset leaves install-deps.sh to its own default, which is every group
FEATURES_SET=false
FEATURES=""
ASSUME_YES=false
# one anonymous ping per machine, to count installs; --no-ping turns it off
PING=true
MODULES=""

# --- Add-ons ---
# One entry per optional piece. Keep the functions below in step: --list-addons
# prints from them and the installer window builds its switches from that, so a
# new add-on needs no second list anywhere. Not the same thing as the "extras"
# build module, which is part of the shell itself.
ADDONS=(login-screen keybinds wormhole)

addon_label() {
    case "$1" in
        login-screen) echo "SDDM login screen" ;;
        keybinds) echo "Hyprland keybinds" ;;
        wormhole) echo "Desktop portals (Wormhole)" ;;
        *) echo "$1" ;;
    esac
}

addon_summary() {
    case "$1" in
        login-screen) echo "Installs sddm and its theme, in your colours, from your next login" ;;
        keybinds) echo "The Caelestia Hyprland config, so the keys work and the Keybinds page fills" ;;
        wormhole) echo "Builds AstraSuite's Wormhole portal backend into ~/.local and selects it for desktop portals" ;;
        *) echo "" ;;
    esac
}

# what it writes that the shell's own install would not
addon_paths() {
    case "$1" in
        login-screen) echo "/usr/share/sddm/themes/cykler-caelestia, /etc/sddm.conf.d, /etc/systemd/system/caelestia-sddm-net.{service,timer}" ;;
        keybinds) echo "~/.config/hypr, ~/.config/caelestia" ;;
        wormhole) echo "~/.local/bin/wormhole, ~/.local/share/xdg-desktop-portal, ~/.config/xdg-desktop-portal/portals.conf" ;;
        *) echo "" ;;
    esac
}

# --- Apps ---
# Ordinary programs to go with the shell, for an account that has none yet. Like the add-ons,
# the window builds its switches from this (--list-apps), and none is installed unless picked.
#
# command|label|summary|what it is to the keybinds|repo package|aur package|fedora package
# The command is also the app's name on --apps. The repo package is tried first and the AUR one
# is for where the repos do not have it (CachyOS carries some that Arch does not). An app with
# nothing in the Fedora column is not offered there.
APPS=(
    "foot|Foot|The terminal, on Super + T|terminal|foot||foot"
    "firefox|Firefox|The web browser, on Super + W|browser|firefox||firefox"
    "thunar|Thunar|The file manager, on Super + E|fileExplorer|thunar||Thunar"
    "codium|VSCodium|The code editor, on Super + C|editor|vscodium|vscodium-bin|"
    "pwvucontrol|Volume control|Outputs, inputs and app volumes, on Ctrl + Alt + V|audioSettings|pwvucontrol|pwvucontrol|pavucontrol"
    "btop|btop|A system monitor for the terminal||btop||btop"
    "mpv|mpv|Plays video and music||mpv||mpv"
    "loupe|Loupe|Opens pictures||loupe||loupe"
    "gnome-text-editor|Text Editor|Plain text and notes||gnome-text-editor||gnome-text-editor"
)

# What each of the config's app keys can open instead of its default, best first
KEY_APPS=(
    "terminal|kitty alacritty wezterm ghostty konsole gnome-terminal ptyxis xfce4-terminal xterm"
    "browser|firefox chromium google-chrome-stable brave zen-browser librewolf vivaldi epiphany"
    "editor|codium code zed zeditor kate gnome-text-editor gedit mousepad"
    "fileExplorer|thunar dolphin nautilus nemo pcmanfm-qt pcmanfm"
    "audioSettings|pwvucontrol pavucontrol"
)

# -- app_field <name> <1-indexed field>; fails when there is no such app
app_field() {
    local a
    for a in "${APPS[@]}"; do
        [[ ${a%%|*} == "$1" ]] || continue
        printf '%s' "$a" | cut -d'|' -f"$2"
        return 0
    done
    return 1
}

# -- key_app_found <key>; the first installed app that could answer it, or nothing
key_app_found() {
    local k a
    for k in "${KEY_APPS[@]}"; do
        [[ ${k%%|*} == "$1" ]] || continue
        for a in ${k#*|}; do
            command -v "$a" >/dev/null && { echo "$a"; return 0; }
        done
    done
    return 0
}

app_installed() {
    command -v "$1" >/dev/null && return 0
    # Fedora's volume control is a different program from the one it is named after here
    [[ $(caelestia_distro) == fedora ]] && caelestia_pkg_installed "$(app_field "$1" 7)"
}

app_offered() {
    [[ $(caelestia_distro) != fedora || -n $(app_field "$1" 7) ]]
}

# Whether the keybinds need this one: it answers a key that nothing installed answers yet
app_suggested() {
    local key
    key=$(app_field "$1" 4)
    [[ -n $key ]] && ! app_installed "$1" && [[ -z $(key_app_found "$key") ]]
}

list_apps() {
    local a name installed suggested
    for a in "${APPS[@]}"; do
        name=${a%%|*}
        app_offered "$name" || continue
        installed=0 suggested=0
        app_installed "$name" && installed=1
        app_suggested "$name" && suggested=1
        printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$(app_field "$name" 2)" "$(app_field "$name" 3)" "$installed" "$suggested"
    done
}

WANTED_APPS=()
# whether --apps was given, even empty, so nothing asks or decides over it
APPS_NAMED=false

apps_set() {
    local name
    APPS_NAMED=true
    WANTED_APPS=()
    for name in ${1//,/ }; do
        if [[ $name == all ]]; then
            WANTED_APPS=("${APPS[@]%%|*}")
            return 0
        fi
        app_field "$name" 1 >/dev/null || { echo "Unknown app: $name (try --list-apps)" >&2; exit 2; }
        WANTED_APPS+=("$name")
    done
}

# The same list in the terminal, by number. Only what is not installed yet is offered
ask_apps() {
    local a name mark reply n picked bad
    local -a open=() marked=()
    for a in "${APPS[@]}"; do
        name=${a%%|*}
        app_offered "$name" && ! app_installed "$name" && open+=("$name")
    done
    (( ${#open[@]} )) || return 0

    echo
    echo "Apps to install with the shell:"
    for n in "${!open[@]}"; do
        name=${open[n]} mark=" "
        if addon_wanted keybinds && app_suggested "$name"; then
            mark="*"
            marked+=("$name")
        fi
        printf '  %s %d) %-16s %s\n' "$mark" "$((n + 1))" "$(app_field "$name" 2)" "$(app_field "$name" 3)"
    done
    if (( ${#marked[@]} )); then
        echo "The keybinds open the ones marked *, and nothing installed does the same job."
    fi

    while true; do
        reply=""
        if (( ${#marked[@]} )); then
            read -rp "Numbers to install, 'all' or 'none' [Enter for the marked ones] " reply || reply=none
        else
            read -rp "Numbers to install, or 'all' [Enter for none] " reply || reply=none
        fi
        picked="" bad=""
        for n in ${reply//,/ }; do
            case $n in
                all) picked="${open[*]}" ;;
                none) picked="" ;;
                *)
                    if [[ $n =~ ^[1-9][0-9]?$ ]] && (( n <= ${#open[@]} )); then
                        picked+=" ${open[n - 1]}"
                    else
                        bad=$n
                    fi
                    ;;
            esac
        done
        [[ -z $bad ]] && break
        echo "There is no '$bad' in the list."
    done
    [[ -z ${reply//[[:space:],]/} ]] && picked="${marked[*]}"
    apps_set "$picked"
}

# Nothing in here stops the install: the shell is already in, and works without them
install_apps() {
    local name repo aur failed=""
    local -a pkgs=() aurs=()
    for name in "$@"; do
        app_installed "$name" && continue
        if [[ $(caelestia_distro) == fedora ]]; then
            repo=$(app_field "$name" 7)
            if [[ -n $repo ]]; then
                pkgs+=("$repo")
            else
                echo "WARNING: Fedora does not package $name, so it was not installed."
            fi
            continue
        fi
        repo=$(app_field "$name" 5)
        aur=$(app_field "$name" 6)
        if [[ -z $aur ]] || pacman -Si "$repo" &>/dev/null; then
            pkgs+=("$repo")
        elif $REPO_ONLY; then
            echo "WARNING: $name is only in the AUR, which --repo-only leaves out."
        else
            aurs+=("$aur")
        fi
    done
    if (( ${#pkgs[@]} )); then
        echo "==> Installing ${pkgs[*]}"
        caelestia_pkg_install_quiet "${pkgs[@]}" || failed+=" ${pkgs[*]}"
    fi
    # one at a time, so one that does not build leaves the others alone
    for aur in "${aurs[@]+"${aurs[@]}"}"; do
        echo "==> Installing $aur from the AUR"
        caelestia_aur_install_quiet "$aur" || failed+=" $aur"
    done
    if [[ -n $failed ]]; then
        echo "WARNING: these apps were not installed:$failed"
    fi
    return 0
}

# --- The keybinds add-on ---
# The keys themselves are Hyprland's, and the shell draws its Keybinds page from
# ~/.config/hypr/variables.lua, so an account without that folder has no keys and
# an empty page. `caelestia install` would put it there, but it also installs the
# AUR package caelestia-shell, which writes the same files as this fork and stops
# on the conflict. So only the Hyprland part of the dots is copied here.
DOTS_URL="https://github.com/caelestia-dots/caelestia.git"
DOTS_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/cykler-caelestia/dots"

# The config's keys start foot, firefox, codium, thunar and pwvucontrol, and a fresh install
# seldom has all of them, so Super+T and the rest do nothing at all. Where one is missing and
# something that does the same job is installed, hypr-vars.lua (the config's own place for
# this) points the key at that instead. Only a hypr-vars.lua that is not there yet, or still
# the empty one the config writes, is filled in; one with anything in it is the user's.
pick_default_apps() {
    local vars=$1 out=$2 key def found lines="" missing=""
    [[ -f $vars ]] || return 0
    if [[ -f $out ]] && [[ $(tr -d '[:space:]' < "$out") != "return{}" ]]; then
        return 0
    fi
    for key in "${KEY_APPS[@]%%|*}"; do
        def=$(sed -n "s/^[[:space:]]*$key[[:space:]]*=[[:space:]]*\"\([^\" ]*\).*/\1/p" "$vars" | head -n1)
        [[ -n $def ]] || continue
        command -v "$def" >/dev/null && continue
        found=$(key_app_found "$key")
        if [[ -n $found ]]; then
            lines+="    $key = \"$found\",\n"
            echo "==> $def is not installed, so its key opens $found instead"
        else
            missing+=" $def"
        fi
    done
    if [[ -n $lines ]]; then
        printf 'return {\n%b}\n' "$lines" > "$out"
        echo "    (set in $out)"
    fi
    if [[ -n $missing ]]; then
        echo "==> Not installed, so their keys do nothing until they are:$missing"
        echo "    Install them, or name what you use instead in $out"
    fi
}

# The config sets QT_QPA_PLATFORMTHEME=qtengine, and the theme qtengine is told to use is
# Papirus. Without the two of them Qt has no icon theme at all, and every app icon in the shell
# is a checkerboard.
install_icons() {
    echo "==> Installing the icon theme the config uses"
    caelestia_pkg_installed papirus-icon-theme || caelestia_pkg_install_quiet papirus-icon-theme ||
        echo "WARNING: papirus-icon-theme was not installed, so app icons will be missing."

    if ! caelestia_pkg_installed qtengine; then
        if [[ $(caelestia_distro) == fedora ]]; then
            echo "WARNING: Fedora does not package qtengine, which the config takes its Qt icons from."
            echo "         Until it is built from https://github.com/kossLAN/qtengine, app icons can be missing."
        elif $REPO_ONLY; then
            echo "WARNING: qtengine is only in the AUR, which --repo-only leaves out. App icons will be missing until it is installed."
        else
            caelestia_aur_install_quiet qtengine ||
                echo "WARNING: qtengine was not installed, so app icons will be missing. Install it from the AUR."
        fi
    fi

    # qtengine reads the theme's name from a file the cli writes along with the colours, so an
    # account that has never had a scheme set has no such file. Setting the one it already has
    # writes it without changing anything
    if [[ ! -f ${XDG_CONFIG_HOME:-$HOME/.config}/qtengine/config.json ]] && command -v caelestia >/dev/null; then
        if [[ -f ${XDG_STATE_HOME:-$HOME/.local/state}/caelestia/scheme.json ]]; then
            caelestia scheme set -n "$(caelestia scheme get -n)"
        else
            caelestia scheme set -n caelestia
        fi || echo "WARNING: could not write qtengine's config. Picking a colour scheme in the shell writes it."
    fi
    return 0
}

install_keybinds() {
    local conf="${XDG_CONFIG_HOME:-$HOME/.config}"
    local hypr="$conf/hypr"
    local bak

    if [[ $(caelestia_distro) == fedora ]]; then
        echo "==> On Fedora, Hyprland comes from the hyprland COPR:"
        echo "    sudo dnf copr enable sdegler/hyprland"
        echo "    sudo dnf install hyprland xdg-desktop-portal-hyprland xdg-desktop-portal-gtk"
    else
        echo "==> Installing Hyprland and the portals its config starts"
        caelestia_pkg_install_quiet hyprland xdg-desktop-portal-hyprland xdg-desktop-portal-gtk ttf-jetbrains-mono-nerd
    fi

    echo "==> Fetching the Caelestia dotfiles"
    if [[ -d $DOTS_DIR/.git ]]; then
        git -C "$DOTS_DIR" pull --ff-only --quiet ||
            echo "==> Could not update the dotfiles copy; using the one already there."
    else
        mkdir -p "$(dirname "$DOTS_DIR")"
        git clone --depth 1 --quiet "$DOTS_URL" "$DOTS_DIR"
    fi

    # An existing folder is moved aside, never merged: the two configs would
    # interleave, which is the conflict this add-on exists to avoid. Named by the
    # date, so a second run never destroys the first backup.
    # Hyprland's own stock config has nothing in it to lose, so that one is moved without asking
    if [[ -e $hypr ]]; then
        bak="$hypr.bak.$(date +%Y%m%d-%H%M%S)"
        if hypr_is_stock; then
            mv "$hypr" "$bak"
            echo "==> Moved Hyprland's stock config to $bak"
        elif confirm "$hypr is already there. Move it to $bak and copy the Caelestia one in?"; then
            mv "$hypr" "$bak"
        else
            echo "==> Left $hypr as it is. Nothing was copied."
            return 1
        fi
    fi

    mkdir -p "$hypr" "$conf/caelestia"
    cp -a "$DOTS_DIR/hypr/." "$hypr/"
    install_icons
    # no terminal at all leaves no way to fix anything from inside the session, so unless the
    # apps were chosen by name, this one comes with the keys
    if ! $APPS_NAMED && app_suggested foot; then
        install_apps foot
    fi
    pick_default_apps "$hypr/variables.lua" "$conf/caelestia/hypr-vars.lua"

    echo "==> The keybinds are in $hypr"
    echo "    Do not edit anything in there: an update replaces it. Your own settings go in"
    echo "    $conf/caelestia/hypr-vars.lua (keybinds, default apps) and hypr-user.lua."
    echo "    Log out and back in, so Hyprland loads it."
    echo
    echo "    Do not run 'caelestia update' with this fork: it installs the AUR shell"
    echo "    package, which conflicts with this one. To update the config:"
    echo "      git -C $DOTS_DIR pull && cp -a $DOTS_DIR/hypr/. $hypr/"
}

# --- The login-screen add-on ---
# The theme is only half of a login screen: sddm draws it. Without the package and
# its service there is no greeter at boot, and the theme alone changes nothing, so
# the add-on puts both in place. The service is enabled but not started, because
# starting it here ends the session the install is running in.
install_sddm() {
    if caelestia_pkg_installed sddm; then
        echo "==> sddm is already installed"
    else
        echo "==> Installing sddm, which draws the login screen"
        caelestia_pkg_install_quiet sddm
    fi

    # only one display manager can own the seat, and a second one that is on
    # steals the boot before this one is reached
    local other
    other=$(systemctl list-unit-files --type=service --no-legend 2>/dev/null |
        awk '$1 ~ /^(gdm|lightdm|ly|greetd)\.service$/ && $2 == "enabled" { print $1 }')
    if [[ -n $other ]]; then
        echo "==> $other is already the display manager, so sddm is left switched off"
        echo "    To switch to it: sudo systemctl disable $other && sudo systemctl enable sddm"
        return 0
    fi
    sudo systemctl enable sddm
}

addon_run() {
    case "$1" in
        login-screen)
            echo "==> Installing the sddm theme"
            install_sddm
            sudo "$SRC/sddm/install-theme.sh" --current
            # paint it in this account's colours straight away, rather than leaving
            # the greeter on the shipped default until the next wallpaper change
            "$SRC/sddm/sync-sddm.sh" || true
            ;;
        keybinds) install_keybinds ;;
        wormhole)
            echo "==> Building and installing Wormhole, the Material 3 desktop portal"
            bash "$SRC/assets/wormhole-portal.sh" --install
            ;;
        *)
            echo "No such add-on: $1" >&2
            return 1
            ;;
    esac
}

addon_known() {
    local e
    for e in "${ADDONS[@]}"; do
        [[ $e == "$1" ]] && return 0
    done
    return 1
}

# nothing is on until it is named
WANTED=()
# whether --with/--without said anything, so the terminal does not ask again what the flags settled
ADDONS_NAMED=false

addon_wanted() {
    local e
    for e in "${WANTED[@]+"${WANTED[@]}"}"; do
        [[ $e == "$1" ]] && return 0
    done
    return 1
}

addon_add() {
    local name
    ADDONS_NAMED=true
    for name in ${1//,/ }; do
        if [[ $name == all ]]; then
            WANTED=("${ADDONS[@]}")
            continue
        fi
        addon_known "$name" || { echo "Unknown add-on: $name (try --list-addons)" >&2; exit 2; }
        addon_wanted "$name" || WANTED+=("$name")
    done
}

addon_drop() {
    local name keep e
    ADDONS_NAMED=true
    for name in ${1//,/ }; do
        if [[ $name == all ]]; then
            WANTED=()
            continue
        fi
        keep=()
        for e in "${WANTED[@]+"${WANTED[@]}"}"; do
            [[ $e == "$name" ]] || keep+=("$e")
        done
        WANTED=("${keep[@]+"${keep[@]}"}")
    done
}
# "" lets the check below pick the window or the terminal
WITH_GUI=""
# everything but --gui/--terminal, handed to the window so it starts where you left off
GUI_ARGS=()
for a in "$@"; do
    [[ $a == --gui || $a == --terminal ]] || GUI_ARGS+=("$a")
done

# the window follows these; in a terminal they are just comments on stdout
phase() {
    [[ ${CYKLER_INSTALLER:-0} == 1 ]] && printf '@@cykler:phase %s\n' "$1"
    return 0
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --install-deps)
            [[ $# -ge 2 ]] || { echo "--install-deps needs a value (true or false)" >&2; exit 2; }
            case "$2" in
                true) INSTALL_DEPS=true ;;
                false) INSTALL_DEPS=false ;;
                *) echo "--install-deps must be 'true' or 'false', got '$2'" >&2; exit 2 ;;
            esac
            shift 2
            ;;
        --install-deps=*)
            set -- "--install-deps" "${1#*=}" "${@:2}"
            ;;
        --repo-only) REPO_ONLY=true; shift ;;
        --features)
            [[ $# -ge 2 ]] || { echo "--features needs a value, e.g. 'ocr,fonts' (try --list-features)" >&2; exit 2; }
            FEATURES="$2"; FEATURES_SET=true; shift 2 ;;
        --features=*) FEATURES="${1#*=}"; FEATURES_SET=true; shift ;;
        --list-features) ./install-deps.sh --list-features; exit 0 ;;
        --modules)
            [[ $# -ge 2 ]] || { echo "--modules needs a value, e.g. 'plugin;shell'" >&2; exit 2; }
            MODULES="$2"; shift 2 ;;
        --modules=*) MODULES="${1#*=}"; shift ;;
        --with)
            [[ $# -ge 2 ]] || { echo "--with needs an add-on's name (try --list-addons)" >&2; exit 2; }
            addon_add "$2"; shift 2 ;;
        --with=*) addon_add "${1#*=}"; shift ;;
        --without)
            [[ $# -ge 2 ]] || { echo "--without needs an add-on's name" >&2; exit 2; }
            addon_drop "$2"; shift 2 ;;
        --without=*) addon_drop "${1#*=}"; shift ;;
        --apps)
            [[ $# -ge 2 ]] || { echo "--apps needs a value, e.g. 'foot,firefox' (try --list-apps)" >&2; exit 2; }
            apps_set "$2"; shift 2 ;;
        --apps=*) apps_set "${1#*=}"; shift ;;
        --list-apps)
            source "$(dirname "${BASH_SOURCE[0]}")/scripts/distro.sh"
            list_apps
            exit 0
            ;;
        # the names these had before add-ons were a list
        --login-screen) addon_add login-screen; shift ;;
        --no-login-screen) addon_drop login-screen; shift ;;
        --list-addons)
            for e in "${ADDONS[@]}"; do
                printf '%s\t%s\t%s\t%s\n' "$e" "$(addon_label "$e")" "$(addon_summary "$e")" "$(addon_paths "$e")"
            done
            exit 0
            ;;
        --no-ping) PING=false; shift ;;
        --ping) PING=true; shift ;;
        --gui) WITH_GUI=1; shift ;;
        --terminal) WITH_GUI=0; shift ;;
        --yes|-y) ASSUME_YES=true; shift ;;
        -h|--help)
            # the whole header comment, however long it grows
            awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
            exit 0
            ;;
        *) echo "Unknown option: $1" >&2; exit 2 ;;
    esac
done

confirm() {
    $ASSUME_YES && return 0
    local reply
    read -rp "$1 [y/N] " reply
    [[ $reply == [yY]* ]]
}

# The same, for the questions where yes is what nearly everyone wants
confirm_yes() {
    $ASSUME_YES && return 0
    local reply
    read -rp "$1 [Y/n] " reply
    [[ $reply != [nN]* ]]
}

# Someone at a terminal to ask: not the window (which asks with its own switches and passes them
# as flags), not --yes, and not a pipe with nobody behind it. The questions that only offer
# something extra are asked only then; anything else is left to the flags
can_ask() {
    [[ ${CYKLER_INSTALLER:-0} != 1 ]] && ! $ASSUME_YES && [[ -t 0 ]]
}

# Whether the Hyprland config is still the one Hyprland wrote itself on first start (or there
# is none yet): an account that has never set Hyprland up, with nothing in it to lose, no
# keybinds and nothing to start the shell
hypr_is_stock() {
    local dir="${XDG_CONFIG_HOME:-$HOME/.config}/hypr" f
    for f in "$dir/hyprland.lua" "$dir/hyprland.conf"; do
        [[ -f $f ]] || continue
        cmp -s "$f" "/usr/share/hypr/${f##*/}" && continue
        # the line Hyprland writes to show its warning banner, and says to remove once the
        # config is your own: hl.config({ autogenerated = true }), or autogenerated = 1
        grep -qE '^[[:space:]]*(hl\.config\(\{[[:space:]]*)?autogenerated[[:space:]]*=[[:space:]]*(1|true)' "$f" && continue
        return 1
    done
    return 0
}

# Whether anything starts the shell at login: the Hyprland config, or an autostart entry
shell_autostarts() {
    local conf="${XDG_CONFIG_HOME:-$HOME/.config}"
    grep -RqsE 'caelestia shell|qs (-c|--config) caelestia|quickshell (-c|--config) caelestia' \
        "$conf/hypr" "$conf/caelestia/hypr-user.lua" "$conf/autostart"
}

# --- The window ---
# installer.qml runs this same script through installer/runner.py, its switches
# as flags, so the window asks exactly what the terminal below would ask

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Never from inside the window. runner.py runs this on a pty, so -t 1 is true
# there and the check below would happily open a second installer on top of the
# one already driving it -- and then exec away from the runner watching us
if [[ ${CYKLER_INSTALLER:-0} == 1 ]]; then
    WITH_GUI=0
fi

if [[ -z "$WITH_GUI" ]]; then
    WITH_GUI=0
    # a window is only worth offering where one can actually open, and where the
    # shell's own runtime is already installed to draw it
    if [[ -n "${WAYLAND_DISPLAY:-}" && -t 1 && -f "$SRC/installer.qml" ]] && command -v qs >/dev/null; then
        WITH_GUI=1
    fi
fi

# Why the window cannot open on this machine, or nothing when it can. Spelled out
# because the usual reason is the one nobody expects: the window is drawn by
# quickshell, which is often the very thing being installed.
# -t is tested out here and kept: gui_blocker is read through a command
# substitution, whose stdout is a pipe, so the test inside it would always say no
[[ -t 1 ]] && gui_tty=1 || gui_tty=0
gui_blocker() {
    if [[ ! -f "$SRC/installer.qml" ]]; then
        echo "installer.qml is missing from this checkout"
    elif [[ -z "${WAYLAND_DISPLAY:-}" ]]; then
        echo "there is no Wayland session to open it in"
    elif (( ! gui_tty )); then
        echo "this is not a terminal, so nothing here could draw a window"
    elif ! command -v qs >/dev/null; then
        echo "quickshell (qs) is not installed yet, and the window is drawn with it"
    fi
}

if [[ $WITH_GUI -eq 1 ]]; then
    blocker=$(gui_blocker)
    if [[ -z $blocker ]]; then
        echo "Opening the installer window. To stay in the terminal, run ./install.sh --terminal."
        CYKLER_INSTALL_ARGS="${GUI_ARGS[*]}" exec qs -p "$SRC/installer.qml"
    fi
    echo "No installer window: $blocker."
    echo "Carrying on in the terminal; ./install.sh --gui tries again once that is sorted."
else
    # The window is the default wherever it can open, so where it cannot, say that
    # it exists and how to reach it. Not from inside the window itself, whose
    # output this would only land in the runner's log.
    if [[ ${CYKLER_INSTALLER:-0} != 1 ]]; then
        blocker=$(gui_blocker)
        if [[ -n $blocker ]]; then
            echo "This installer has a window too, but not here: $blocker."
            echo "So it runs in the terminal. After this: ./install.sh --gui for the window,"
            echo "or ./install.sh --terminal to stay here."
            echo
        fi
    fi
fi

# --- Pre-Download ---
# Run from anywhere means there may be no checkout to source helpers from yet,
# so this first check stands alone; scripts/distro.sh says the same thing
if ! command -v pacman >/dev/null && ! command -v dnf >/dev/null; then
    echo "This project supports Arch Linux (and derivatives) and Fedora." >&2
    exit 1
fi
[[ $EUID -ne 0 ]] || { echo "Run as your normal user, not root (sudo is used where needed)." >&2; exit 1; }

# --- Source ---
if [[ ! -f CMakeLists.txt || ! -f install-deps.sh ]]; then
    if ! command -v git >/dev/null; then
        if command -v pacman >/dev/null; then
            sudo pacman -S --needed --noconfirm git
        else
            sudo dnf install -y git
        fi
    fi
    git clone "$REPO_URL" cykler-caelestia
    cd cykler-caelestia
fi

# shellcheck source=scripts/distro.sh
source ./scripts/distro.sh
DISTRO=$(caelestia_distro)
[[ -n $DISTRO ]] || { caelestia_unsupported_msg >&2; exit 1; }

# This fork provides the same package, so the AUR version has to go first
for pkg in caelestia-shell caelestia-shell-git; do
    if caelestia_pkg_installed "$pkg"; then
        confirm "$pkg conflicts with this fork. Remove it?" || { echo "Aborting."; exit 1; }
        caelestia_pkg_remove "$pkg"
    fi
done

# --- First-time setup ---
# A fresh Hyprland account has its stock config: no keybinds, and nothing starts the shell at
# login, so after a reboot there is no shell at all. Asked here rather than at the end, so the
# long build after it runs without anyone having to wait for a question.
if can_ask && ! $ADDONS_NAMED && ! addon_wanted keybinds && hypr_is_stock && ! shell_autostarts; then
    echo
    echo "This account still has Hyprland's stock config, so nothing starts the shell when you"
    echo "log in and there are no Caelestia keybinds. The keybinds add-on sets both up (the stock"
    echo "config is kept as a backup)."
    confirm_yes "Install the Caelestia Hyprland config?" && addon_add keybinds
fi

if can_ask && ! $APPS_NAMED; then
    ask_apps
fi

# --- Dependencies ---
phase deps
if $INSTALL_DEPS; then
    deps_args=()
    $ASSUME_YES && deps_args+=(--yes)
    $REPO_ONLY && deps_args+=(--repo-only)
    $FEATURES_SET && deps_args+=(--features "$FEATURES")
    ./install-deps.sh "${deps_args[@]}"
else
    echo "Skipping dependencies (--install-deps false)."
fi

# --- Configure ---
# CMakeLists.txt reads the version from `git describe --tags`, which fails
# on clones without tags, so fall back to a fixed one.
phase configure
cmake_args=(-B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/)
[[ -n "$MODULES" ]] && cmake_args+=(-DENABLE_MODULES="$MODULES")
git describe --tags --abbrev=0 &>/dev/null || cmake_args+=(-DVERSION=0.0.0)
# and from `git rev-parse HEAD`, which fails outright on a source download with no .git
git rev-parse HEAD &>/dev/null || cmake_args+=(-DGIT_REVISION=unknown)
cmake "${cmake_args[@]}"

# --- Build and install ---
phase build
# Each compile job can take well over a gigabyte, and ninja runs one per core,
# so on a small machine or VM the kernel starts killing things partway
# through the build. Under 8 GB (7.5 GiB visible, so an 8 GB machine still
# counts as 8) it builds two at a time instead. Setting the variable yourself
# overrides this either way.
if [[ -z ${CMAKE_BUILD_PARALLEL_LEVEL:-} ]]; then
    mem_kb=$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo 2>/dev/null || echo 0)
    if (( ${mem_kb:-0} > 0 && mem_kb < 7864320 )); then
        echo "==> Less than 8 GB of RAM, so building two files at a time to avoid running out."
        export CMAKE_BUILD_PARALLEL_LEVEL=2
    fi
fi
cmake --build build
phase install
sudo cmake --install build

# --- Checkout path ---
# The Update page and the Shell priority fix run a script from the checkout this build came
# from, and neither can guess where that is: it is wherever you cloned it, not a fixed place.
# Both fall back to ~/cykler-caelestia or ~/Documents/Github/cykler-caelestia, which misses any other clone, and
# say the repository path is wrong when the script is not there. So write the path down once,
# here, where it is known for certain.
record_repo_path() {
    local conf="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia/shell.json"
    command -v python3 >/dev/null || return 0
    mkdir -p "$(dirname "$conf")"

    # python3 rather than jq, which is not a dependency of the shell
    # $PWD, not $SRC: run from anywhere, this script clones the repo and moves into it
    python3 - "$conf" "$PWD" <<'PY'
import json, os, sys

conf_path, checkout = sys.argv[1], os.path.realpath(sys.argv[2])
try:
    with open(conf_path) as f:
        conf = json.load(f)
except (OSError, ValueError):
    conf = {}
if not isinstance(conf, dict):
    conf = {}
services = conf.get("services")
if not isinstance(services, dict):
    services = {}
services["repoPath"] = checkout
conf["services"] = services

tmp = conf_path + ".tmp"
with open(tmp, "w") as f:
    json.dump(conf, f, indent=4, sort_keys=True)
    f.write("\n")
os.replace(tmp, conf_path)
PY
}

record_repo_path

# --- Apps ---
# before the add-ons: the keybinds one points each key at what is installed by then
if (( ${#WANTED_APPS[@]} )); then
    phase apps
    install_apps "${WANTED_APPS[@]}"
fi

# --- Add-ons ---
# after the shell, so a half-finished build never leaves the login screen
# pointing at a theme that is not there yet
for addon in "${WANTED[@]+"${WANTED[@]}"}"; do
    phase "addon:$addon"
    addon_run "$addon" || echo "==> The $addon add-on did not finish."
done

# --- Post-install checks ---
caelestia_pkg_installed "$(caelestia_quickshell_pkg)" || echo "WARNING: $(caelestia_quickshell_pkg) is not installed; the stable quickshell can leave the shell blank."

# The services plugin is the first thing shell.qml loads, so a library it links
# going missing takes the whole config down with it, at startup, before anything
# can report why. libcava is the usual one - AUR-only, and stale whenever a
# library it links takes a soname bump (sndio 1.11 dropped libsndio.so.7) since
# pacman tracks the package, not the soname. Only install-deps.sh can rebuild it;
# this catches the case where dependencies were skipped. See scripts/deps-check.sh.
plugin=$(caelestia_services_plugin)
if [[ -n $plugin ]]; then
    missing=$(LC_ALL=C ldd "$plugin" 2>/dev/null | awk '$2 == "=>" && $3 == "not" && $4 == "found" { print $1 }' || true)
    if [[ -n $missing ]]; then
        echo "WARNING: the shell's services plugin cannot load; it asks for:"
        printf '%s\n' "$missing" | sed 's/^/         /'
        echo "         libcava is the usual cause, left behind by a soname bump."
        echo "         The shell will not start until it is rebuilt:"
        echo "           $(caelestia_libcava_rebuild_hint)"
    fi
fi

# polkit allows one authentication agent per session, so whichever registers first is the one that
# gets asked. With another agent autostarting, the shell's own prompt - the one that drops out of
# the notch - never gets a look in, and it fails quietly: the password dialog still appears, it is
# just somebody else's. Worth saying so at install time rather than leaving it to be noticed.
AGENT_NAMES='polkit-gnome-authentication-agent-1|hyprpolkitagent|polkit-kde-authentication-agent-1|polkit-mate-authentication-agent-1|lxpolkit|xfce-polkit'

check_polkit_agent() {
    local running
    running=$(pgrep -af "$AGENT_NAMES" 2>/dev/null | grep -vE 'pgrep|install\.sh' || true)
    local -a hits=()

    # Where it is likely started from. Autostart entries can be overridden per user; a line in a
    # compositor config has to be edited where it is.
    local f
    for f in /etc/xdg/autostart/*.desktop "$HOME"/.config/autostart/*.desktop; do
        [[ -f $f ]] || continue
        grep -qE "$AGENT_NAMES" "$f" && hits+=("$f")
    done
    # Only lines that actually launch one: a window rule naming the same binary is not a culprit.
    # -R rather than -r, since a ~/.config/hypr that is a symlink into a dotfiles repo is common
    # and -r does not descend into symlinked directories, so the line that starts the agent is
    # never seen exactly where the warning is most needed. hypr-user.lua is where the shell's own
    # config lets another one be started too.
    while IFS= read -r line; do
        [[ -n $line ]] && hits+=("$line")
    done < <(grep -RnE "exec.*($AGENT_NAMES)" "$HOME/.config/hypr" "$HOME/.config/caelestia" 2>/dev/null | cut -d: -f1,2 || true)

    [[ -z $running && ${#hits[@]} -eq 0 ]] && return 0

    echo
    echo "NOTE: another polkit authentication agent is set up on this session."
    [[ -n $running ]] && echo "      running: $running"
    for f in "${hits[@]}"; do
        echo "      started from: $f"
    done
    echo "      Only one agent can hold a session, so the shell's own password prompt will not"
    echo "      appear until that one is stopped."

    # A system-wide autostart entry is turned off for this account alone by a copy of it in
    # ~/.config/autostart saying Hidden=true; deleting that copy turns it back on. A line in a
    # config file is the user's own, so that is left to them.
    local -a sys=() rest=()
    for f in "${hits[@]}"; do
        if [[ $f == /etc/xdg/autostart/*.desktop ]]; then sys+=("$f"); else rest+=("$f"); fi
    done
    if (( ${#sys[@]} )) && can_ask && confirm_yes "      Turn it off for this account?"; then
        local dir="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
        mkdir -p "$dir"
        for f in "${sys[@]}"; do
            printf '[Desktop Entry]\nType=Application\nName=%s\nHidden=true\n' "${f##*/}" > "$dir/${f##*/}"
            echo "      Turned off: $dir/${f##*/} (delete it to turn the agent back on)"
        done
        if (( ${#rest[@]} )); then
            echo "      The line(s) above in your own config still start one; remove those too."
        fi
        echo "      Log out and back in for it to take effect."
    else
        echo "      Disable it there, then log back in."
    fi
}

check_polkit_agent

# The same goes for notifications: one daemon owns org.freedesktop.Notifications, and the shell
# shows nothing while another does. Most of them (dunst, mako, swaync) are started by D-Bus the
# first time anything sends a notification, so even one nobody asked for can get there before
# the shell does; Hyprland setups often pull dunst in. A service file of the same name in the
# account's own dbus-1/services comes first, so one there that starts nothing keeps it from
# being started, for this account only, and deleting it undoes that.
check_notification_daemon() {
    local user_dir="${XDG_DATA_HOME:-$HOME/.local/share}/dbus-1/services"
    local -a files=() names=()
    local f d
    while IFS= read -r -d '' f; do
        [[ -f $user_dir/${f##*/} ]] && continue
        files+=("$f")
        names+=("$(sed -n 's/^Exec=\([^ ]*\).*/\1/p' "$f" | head -n1 | xargs -r basename)")
    done < <(grep -lZs '^Name=org\.freedesktop\.Notifications$' \
        /usr/share/dbus-1/services/*.service /usr/local/share/dbus-1/services/*.service || true)
    (( ${#files[@]} )) || return 0

    echo
    echo "NOTE: another notification daemon is installed: ${names[*]}"
    echo "      It starts the first time anything sends a notification, and while it runs the"
    echo "      shell's own notifications do not appear."
    if can_ask && confirm_yes "      Stop it from starting for this account?"; then
        mkdir -p "$user_dir"
        for f in "${files[@]}"; do
            printf '[D-BUS Service]\nName=org.freedesktop.Notifications\nExec=/bin/false\n' > "$user_dir/${f##*/}"
            echo "      Turned off: $user_dir/${f##*/} (delete it to turn it back on)"
        done
        # the bus reads service files at login, so have it read them again now
        busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus \
            ReloadConfig >/dev/null 2>&1 || true
        for d in "${names[@]}"; do
            [[ -n $d ]] && pkill -x -u "$(id -u)" "$d" 2>/dev/null || true
        done
        echo "      Restart the shell (or log out and back in) so it takes over notifications."
    else
        echo "      To keep it from starting, remove its package or stop whatever launches it."
    fi
}

check_notification_daemon

# --- Install count ---
# One anonymous ping per machine, so the site can show how many installs there are. Nothing about
# the system is sent, and the site stores only a count. The marker stops a rerun of the installer
# from counting the same machine again; --no-ping skips it.
ping_install() {
    local state="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"
    local marker="$state/install-pinged"
    [[ -f $marker ]] && return 0

    # The window asks with its checkbox; a terminal asks here; --yes takes the default, which is
    # to send it. A pipe with neither is left alone rather than pinging without being asked.
    if [[ ${CYKLER_INSTALLER:-0} != 1 ]] && ! $ASSUME_YES; then
        [[ -t 0 ]] || return 0
        local reply=""
        read -rp "Send a one-time anonymous ping to count total installs (no IP or system data stored)? [Y/n] " reply || true
        [[ $reply == [nN]* ]] && return 0
    fi

    mkdir -p "$state" 2>/dev/null || true
    if curl -fsS --max-time 5 --user-agent "caelestia-installer" -H "X-Caelestia-Install: 1" -X POST https://cykler.dev/api/installs -o /dev/null 2>/dev/null; then
        printf '%s\n' "$(date -u +%F)" > "$marker" 2>/dev/null || true
    fi
}

if $PING; then
    ping_install
fi

echo
if shell_autostarts; then
    echo "Done. Log out and back in to start the shell, or start it now with: caelestia shell -d"
else
    echo "Done. Start the shell with: caelestia shell -d"
    echo "Nothing starts it at login yet. Add this to your Hyprland config to do that:"
    echo "    hl.on(\"hyprland.start\", function() hl.exec_cmd(\"caelestia shell -d\") end)"
    echo "or rerun the installer with --with keybinds for the full Caelestia config."
fi
