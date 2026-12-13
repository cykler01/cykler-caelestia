#!/usr/bin/env python3
# apply-layout.py <state dir> -- puts an account's monitor and keyboard layouts (monitors.json
# and keyboard.json there, written by sync-greeter.sh) on the login screen's Hyprland. Run by
# greetd-greeter.sh before each start of the greeter.
#
# The keyboard layout is the one the account's session types in, so a password is typed the same
# way here as at the lock. Without one, the login screen keeps the system's (keyboard.lua, from
# localectl).
#
# The lock canvas scales with the screen, so at the fallback mode the panel comes up in (a VM's
# 1280x800, say, where the session runs 2560x1600 at 1.25) everything on the login screen was
# drawn small and soft, and didn't look like the lock at all.
#
# Only screens that are plugged in, never every one of them off, and if no screen is on
# afterwards they all go back to their preferred mode, so a layout saved with another set of
# screens can't leave the login screen dark. The commands are the ones services/Monitors.qml
# sends.
import json
import os
import re
import subprocess
import sys


def lua(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


def commands(layout, connected):
    on, off = [], []
    for spec in layout if isinstance(layout, list) else []:
        if not isinstance(spec, dict):
            continue
        name = spec.get("name")
        if name not in connected:
            continue
        if spec.get("disabled"):
            off.append(f"eval hl.monitor({{ output = {lua(name)}, disabled = true }})")
            continue

        res = str(spec.get("resolution", ""))
        rates = []
        for mode in connected[name]:
            size, _, rate = mode.partition("@")
            if size == res:
                try:
                    rates.append(float(rate.rstrip("Hz")))
                except ValueError:
                    pass
        # One the screen doesn't list is still tried, as the session got it somehow (a VM's
        # display takes any size); main() puts the screens back if nothing came on
        want = float(spec.get("refreshRate") or 60)
        rate = min(rates, key=lambda r: abs(r - want)) if rates else want

        mirror = spec.get("mirror") or "none"
        if mirror != "none" and mirror not in connected:
            mirror = "none"
        x, y = round(float(spec.get("x", 0))), round(float(spec.get("y", 0)))
        scale = float(spec.get("scale") or 1)
        transform = int(spec.get("transform") or 0)
        on.append(
            f"eval hl.monitor({{ output = {lua(name)}, disabled = false, mirror = {lua(mirror)}, "
            f"mode = {lua(f'{res}@{rate:.3f}')}, position = {lua(f'{x}x{y}')}, "
            f"scale = {scale}, transform = {transform} }})"
        )
    # With nothing left to switch on, switching the rest off would leave no screen at all
    return on + off if on else []


def keyboard(kb):
    if not isinstance(kb.get("layout"), str) or not kb["layout"]:
        return []
    # Every key stated, empty where unset, so nothing lingers from the account picked before
    fields = ", ".join(f"kb_{k} = {lua(kb.get(k) or '')}" for k in ("layout", "variant", "options", "model"))
    return [f"eval hl.config({{ input = {{ {fields} }} }})"]


def system_keyboard():
    # keyboard.lua is install-greeter.sh's, one `kb_<key> = "<value>",` a line
    etc = os.environ.get("CAELESTIA_GREETD_ETC", "/etc/greetd")
    try:
        with open(f"{etc}/caelestia/keyboard.lua", encoding="utf-8") as f:
            text = f.read()
    except OSError:
        return {}
    kb = dict(re.findall(r'kb_(\w+)\s*=\s*"([^"]*)"', text))
    # With nothing set there, Hyprland's own default
    kb.setdefault("layout", "us")
    return kb


def read(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def main():
    if len(sys.argv) != 2:
        return

    kb = read(f"{sys.argv[1]}/keyboard.json")
    if not isinstance(kb, dict) or not keyboard(kb):
        # The system's, so the account picked before this one doesn't leave its layout behind
        kb = system_keyboard()
    if keyboard(kb):
        subprocess.run(["hyprctl", "--batch", ";".join(keyboard(kb))], capture_output=True)

    layout = read(f"{sys.argv[1]}/monitors.json")
    if layout is None:
        return
    try:
        out = subprocess.run(["hyprctl", "-j", "monitors", "all"], capture_output=True, text=True, check=True).stdout
        connected = {m["name"]: m.get("availableModes", []) for m in json.loads(out)}
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError):
        return

    cmds = commands(layout, connected)
    if not cmds:
        return
    subprocess.run(["hyprctl", "--batch", ";".join(cmds)], capture_output=True)

    try:
        out = subprocess.run(["hyprctl", "-j", "monitors"], capture_output=True, text=True, check=True).stdout
        lit = [m for m in json.loads(out) if not m.get("disabled") and m.get("width", 0) > 0]
    except (OSError, ValueError, subprocess.CalledProcessError):
        lit = []
    if not lit:
        reset = [
            f"eval hl.monitor({{ output = {lua(name)}, disabled = false, mirror = \"none\", mode = \"preferred\", "
            f"position = \"auto\", scale = \"auto\" }})"
            for name in connected
        ]
        subprocess.run(["hyprctl", "--batch", ";".join(reset)], capture_output=True)


if __name__ == "__main__":
    main()
