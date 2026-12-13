#!/usr/bin/env bash
# sync-greeter.sh [--check]
#
# hands the greetd login screen this account's look: the shell's config (with
# the lock screen's layout in it), its colour scheme, its wallpaper, its
# monitor and keyboard layouts and the profile picture. the greeter runs as its own user before anyone has logged
# in, so it cannot read any of that from here: it gets a copy, laid out like a
# home directory, in /var/lib/caelestia-greeter/users/<account>, and starts
# with HOME pointed at it (greetd-greeter.sh).
#
# install-greeter.sh makes that directory, owned by this account and readable
# by the greeter's group alone. any path in shell.json into this home is copied
# along and rewritten, since the greeter can't follow it back here.
#
# --check   reports what would happen and writes nothing:
#             ok <dir>         will be synced
#             nodir <dir>      the greeter is not installed for this account
#             readonly <dir>   there, but not writable by this account
#             noconfig         the shell has not written a config or scheme yet

set -euo pipefail

CHECK=0
[[ ${1:-} == --check ]] && CHECK=1

ROOT="${CAELESTIA_GREETER_ROOT:-/var/lib/caelestia-greeter}"
ME="$(id -un)"
DEST="$ROOT/users/$ME"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/caelestia"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/caelestia"

say() { [[ $CHECK -eq 1 ]] && echo "$@"; return 0; }

if [[ ! -d $DEST ]]; then
    say "nodir $DEST"
    exit 0
fi
if [[ ! -w $DEST ]]; then
    say "readonly $DEST"
    exit 0
fi
if [[ ! -f $CONFIG/shell.json && ! -f $STATE/scheme.json ]]; then
    say noconfig
    exit 0
fi
if [[ $CHECK -eq 1 ]]; then
    echo "ok $DEST"
    exit 0
fi

# built beside the old copy and swapped in whole, so the greeter never starts
# on half of one
STAGE="$(mktemp -d "$DEST/.sync.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

WALL=""
[[ -r $STATE/wallpaper/path.txt ]] && WALL="$(< "$STATE/wallpaper/path.txt")"

python3 -I - "$STAGE" "$HOME" "$CONFIG" "$STATE" "$WALL" <<'PY'
import json, os, shutil, subprocess, sys

stage, home, config, state, wall = sys.argv[1:6]
files = os.path.join(stage, "files")
copied = {}

def dest_home():
    # where the stage will end up once it is moved into place
    return os.path.join(os.path.dirname(stage), "current")

def bring(path):
    """Copy a file from this home into the stage, returning the path the greeter will see."""
    if path in copied:
        return copied[path]
    real = os.path.realpath(path)
    if not os.path.isfile(real) or os.path.getsize(real) > 200 * 1024 * 1024:
        return None
    os.makedirs(files, exist_ok=True)
    name = f"{len(copied)}-{os.path.basename(real)}"
    shutil.copyfile(real, os.path.join(files, name))
    copied[path] = os.path.join(dest_home(), "files", name)
    return copied[path]

def rewrite(o):
    if isinstance(o, dict):
        return {k: rewrite(v) for k, v in o.items()}
    if isinstance(o, list):
        return [rewrite(v) for v in o]
    if isinstance(o, str) and (o == home or o.startswith(home + "/")):
        return bring(o) or o
    return o

def copy_json(src, dst):
    if not os.path.isfile(src):
        return
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(src, encoding="utf-8") as f:
        data = json.load(f)
    with open(dst, "w", encoding="utf-8") as f:
        json.dump(rewrite(data), f, indent=4)

cfg = os.path.join(stage, ".config", "caelestia")
st = os.path.join(stage, ".local", "state", "caelestia")

copy_json(os.path.join(config, "shell.json"), os.path.join(cfg, "shell.json"))
copy_json(os.path.join(config, "lock-greeting.json"), os.path.join(cfg, "lock-greeting.json"))
mon = os.path.join(config, "monitors")
if os.path.isdir(mon):
    for name in os.listdir(mon):
        src = os.path.join(mon, name)
        if os.path.isfile(src):
            copy_json(src, os.path.join(cfg, "monitors", name))
        elif os.path.isfile(os.path.join(src, "shell.json")):
            copy_json(os.path.join(src, "shell.json"), os.path.join(cfg, "monitors", name, "shell.json"))

if os.path.isfile(os.path.join(state, "scheme.json")):
    os.makedirs(st, exist_ok=True)
    shutil.copyfile(os.path.join(state, "scheme.json"), os.path.join(st, "scheme.json"))

def hyprctl(*args):
    # only from inside the account's Hyprland session; anywhere else there is nothing to ask
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return None
    try:
        out = subprocess.run(["hyprctl", "-j", *args], capture_output=True, text=True, timeout=5)
        return json.loads(out.stdout) if out.returncode == 0 else None
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return None

def write_state(name, data):
    os.makedirs(st, exist_ok=True)
    with open(os.path.join(st, name), "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2)

# the monitor layout, which the login screen's Hyprland takes on (greetd/apply-layout.py) so the
# lock is drawn at the size and sharpness it has here: the one saved under Nexus > Monitors, or,
# until one has been, the screens as this session runs them (the bundled dotfiles' scale 1, say,
# where the login screen would otherwise pick its own)
layout = None
if os.path.isfile(os.path.join(state, "monitors.json")):
    with open(os.path.join(state, "monitors.json"), encoding="utf-8") as f:
        layout = json.load(f)
else:
    mons = hyprctl("monitors")
    if isinstance(mons, list):
        names = {m.get("id"): m.get("name") for m in mons}
        layout = [{
            "name": m["name"],
            "disabled": False,
            "mirror": names.get(int(m["mirrorOf"]), "") if str(m.get("mirrorOf", "none")).isdigit() else "",
            "resolution": f"{m['width']}x{m['height']}",
            "refreshRate": round(float(m.get("refreshRate", 60)), 3),
            "scale": m.get("scale", 1),
            "transform": m.get("transform", 0),
            "x": m.get("x", 0),
            "y": m.get("y", 0),
        } for m in mons if m.get("name") and m.get("width")]
if layout:
    write_state("monitors.json", layout)

# the keyboard layout this session types in, so a password is typed the same way at the login
# screen as at the lock (the bundled dotfiles set their own, which needn't be the system's)
kb = {}
for key in ("layout", "variant", "options", "model"):
    opt = hyprctl("getoption", f"input:kb_{key}")
    val = opt.get("str", "") if isinstance(opt, dict) else ""
    if val and val != "[[EMPTY]]":
        kb[key] = val
if kb.get("layout"):
    write_state("keyboard.json", kb)

if wall:
    seen = bring(wall)
    if seen:
        os.makedirs(os.path.join(st, "wallpaper"), exist_ok=True)
        with open(os.path.join(st, "wallpaper", "path.txt"), "w", encoding="utf-8") as f:
            f.write(seen)

face = os.path.join(home, ".face")
if os.path.isfile(os.path.realpath(face)):
    shutil.copyfile(os.path.realpath(face), os.path.join(stage, ".face"))

# fonts the config names that are installed in this home only: fontconfig finds
# them again under the greeter's HOME. system-wide ones are there already
families = set()
def fonts(o, key=""):
    if isinstance(o, dict):
        for k, v in o.items():
            fonts(v, k)
    elif isinstance(o, str) and key in ("family", "clock", "mono", "material") and o:
        families.add(o)
try:
    with open(os.path.join(config, "shell.json"), encoding="utf-8") as f:
        fonts(json.load(f).get("appearance", {}).get("font", {}))
except (OSError, ValueError):
    pass
import subprocess
fontdir = os.path.join(stage, ".local", "share", "fonts")
for family in sorted(families):
    try:
        out = subprocess.run(["fc-list", family, "file"], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.TimeoutExpired):
        break
    for line in out.splitlines():
        path = line.strip().rstrip(":").strip()
        if path.startswith(home + "/") and os.path.isfile(path):
            os.makedirs(fontdir, exist_ok=True)
            shutil.copyfile(path, os.path.join(fontdir, os.path.basename(path)))
PY

# readable by the greeter's group (the directory's, kept by its setgid bit),
# by nobody else
chmod -R u=rwX,g=rX,o= "$STAGE"

rm -rf "$DEST/previous"
[[ -d $DEST/current ]] && mv "$DEST/current" "$DEST/previous"
mv "$STAGE" "$DEST/current"
trap - EXIT
rm -rf "$DEST/previous"

echo "sync-greeter: copied this account's look to $DEST/current"
