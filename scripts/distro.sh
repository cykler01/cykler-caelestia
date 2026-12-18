# shellcheck shell=bash
#
# distro.sh — which family of distro this is, and the few package questions the
# install and update scripts need answered the same way on each. Sourced, not run.
#
# Two families are supported: Arch (pacman + the AUR, which is where the project
# started, and covers CachyOS, EndeavourOS and the rest through ID_LIKE) and
# Fedora (dnf + a couple of COPRs, with what neither carries built from source;
# see scripts/fedora-build.sh). Anything else gets an empty answer, and callers
# refuse to go on rather than guess.

# arch | fedora | "" -- from /etc/os-release, ID first, then ID_LIKE
caelestia_distro() {
    local id="" like="" w
    if [[ -r /etc/os-release ]]; then
        id=$(. /etc/os-release && printf '%s' "${ID:-}")
        like=$(. /etc/os-release && printf '%s' "${ID_LIKE:-}")
    fi
    for w in $id $like; do
        case "$w" in
            arch) command -v pacman >/dev/null 2>&1 && { echo arch; return 0; } ;;
            fedora) command -v dnf >/dev/null 2>&1 && { echo fedora; return 0; } ;;
        esac
    done
    # an Arch derivative that does not say so in os-release still has pacman
    command -v pacman >/dev/null 2>&1 && { echo arch; return 0; }
    return 0
}

# What to say when the answer is neither.
caelestia_unsupported_msg() {
    echo "This project supports Arch Linux (and derivatives) and Fedora."
}

# Whether a package is installed, by its name in this distro's repos.
caelestia_pkg_installed() {
    case "$(caelestia_distro)" in
        arch) pacman -Qq "$1" &>/dev/null ;;
        fedora) rpm -q --quiet "$1" &>/dev/null ;;
        *) return 1 ;;
    esac
}

# Remove a package and what only it pulled in.
caelestia_pkg_remove() {
    case "$(caelestia_distro)" in
        arch) sudo pacman -Rns "$@" ;;
        fedora) sudo dnf remove "$@" ;;
    esac
}

# Install a package without asking, for the one or two the scripts need before
# anything else (git, mostly).
caelestia_pkg_install_quiet() {
    case "$(caelestia_distro)" in
        arch) sudo pacman -S --needed --noconfirm "$@" ;;
        fedora) sudo dnf install -y "$@" ;;
    esac
}

# The AUR helper that is installed, or nothing.
caelestia_aur_helper() {
    local h
    for h in yay paru; do
        command -v "$h" >/dev/null 2>&1 && { echo "$h"; return 0; }
    done
    return 0
}

# Install packages from the AUR without asking. Fails when there is no helper.
caelestia_aur_install_quiet() {
    case "$(caelestia_aur_helper)" in
        yay) yay -S --needed --noconfirm --answerclean All --answerdiff None "$@" ;;
        paru) paru -S --needed --noconfirm --skipreview "$@" ;;
        *) return 1 ;;
    esac
}

# The quickshell package the shell expects; the stable releases lag behind it.
caelestia_quickshell_pkg() {
    echo quickshell-git
}

# The command to give someone when libcava needs rebuilding by hand.
caelestia_libcava_rebuild_hint() {
    case "$(caelestia_distro)" in
        fedora) echo "./update.sh (from your cykler-caelestia checkout; it offers to rebuild libcava)" ;;
        *) echo "yay -S --rebuild --answerclean All libcava" ;;
    esac
}

# Where the services plugin lands: Qt's QML dir is lib64 on Fedora.
caelestia_services_plugin() {
    local d
    for d in /usr/lib/qt6/qml /usr/lib64/qt6/qml; do
        if [[ -e $d/Caelestia/Services/libcaelestia-servicesplugin.so ]]; then
            echo "$d/Caelestia/Services/libcaelestia-servicesplugin.so"
            return 0
        fi
    done
    return 0
}
