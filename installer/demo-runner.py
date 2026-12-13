#!/usr/bin/env python3
#
# demo-runner.py -- runner.py's stand-in for filming the installer. plays back
# a made-up install over the same protocol (<dir>/events.jsonl out, <dir>/answers
# in), so the window cannot tell the difference -- but nothing is installed,
# sudo is never run, and a password typed into the window is read and dropped.
#
# Install.qml picks it over runner.py when CYKLER_INSTALLER_DEMO=1:
#
#   CYKLER_INSTALLER_DEMO=1 qs -p ./installer.qml
#
# CYKLER_INSTALLER_DEMO_SPEED stretches or squeezes the run (2 = twice as fast).

import argparse
import json
import os
import random
import select
import sys
import time

SPEED = max(0.1, float(os.environ.get("CYKLER_INSTALLER_DEMO_SPEED", "1") or 1))
USER = os.environ.get("USER", "user")
HOME = os.path.expanduser("~")

PACKAGES = [
    ("quickshell-git", "0.2.1.r412.g7e1c0d2-1"), ("caelestia-cli", "1.4.2-1"), ("qt6-declarative", "6.10.1-1"),
    ("qt6-multimedia", "6.10.1-1"), ("qt6-shadertools", "6.10.1-1"), ("libcava", "0.10.4-2"),
    ("material-symbols-git", "4.0.0.r213-1"), ("ttf-cascadia-code-nerd", "3.4.0-1"), ("hyprpicker", "0.4.5-2"),
    ("wl-clipboard", "1:2.2.1-3"), ("cliphist", "1:0.6.1-1"), ("brightnessctl", "0.5.1-3"),
    ("ddcutil", "2.2.1-1"), ("lm_sensors", "1:3.6.2-1"), ("fish", "4.2.1-1"), ("evolution-data-server", "3.58.2-1"),
]
FALLBACK_SOURCES = ["Config/appearanceconfig", "Config/generalconfig", "Services/audiocollector", "Services/beattracker",
                    "Components/visualiserbars", "Multimedia/visualsource", "Blobs/blobgroup", "Models/filesystemmodel",
                    "Internal/hyprextras", "Internal/cachingimagemanager", "I18n/translator", "Utils/cutils"]


class Cancelled(Exception):
    pass


class Demo:
    def __init__(self, src, d):
        self.src = src
        os.makedirs(d, exist_ok=True)
        self.ev = open(os.path.join(d, "events.jsonl"), "a", buffering=1, encoding="utf-8")
        fifo = os.path.join(d, "answers")
        if not os.path.exists(fifo):
            os.mkfifo(fifo, 0o600)
        self.ffd = os.open(fifo, os.O_RDONLY | os.O_NONBLOCK)
        # a writer of our own, so the fifo never reads as closed between answers
        self.keep = os.open(fifo, os.O_WRONLY | os.O_NONBLOCK)
        self.buf = b""
        self.seq = 0
        self.progress = 0.0

    def emit(self, e, **kw):
        kw["e"] = e
        kw["t"] = round(time.time(), 3)
        self.ev.write(json.dumps(kw, ensure_ascii=False) + "\n")

    def answers(self, timeout):
        r, _, _ = select.select([self.ffd], [], [], timeout)
        if not r:
            return []
        try:
            self.buf += os.read(self.ffd, 65536)
        except BlockingIOError:
            return []
        *lines, self.buf = self.buf.split(b"\n")
        out = []
        for raw in lines:
            try:
                msg = json.loads(raw)
            except ValueError:
                continue
            if msg.get("cancel"):
                raise Cancelled
            out.append(msg)
        return out

    # a pause that still hears a cancel
    def wait(self, s):
        end = time.monotonic() + s / SPEED
        while (left := end - time.monotonic()) > 0:
            self.answers(min(left, 0.1))

    def ask(self, kind, text, default="", context=(), auth=False):
        self.seq += 1
        n = self.seq
        self.emit("ask", n=n, kind=kind, text=text, retry=False, context=list(context), auth=auth, **{"def": default})
        while True:
            for msg in self.answers(0.2):
                if msg.get("n") == n:
                    self.emit("answered", n=n)
                    return msg.get("value", "")

    def phase(self, phase, text, at):
        self.progress = max(self.progress, at)
        self.emit("phase", phase=phase, text=text, p=self.progress, known=True)

    def prog(self, p):
        self.progress = max(self.progress, min(1.0, p))
        self.emit("progress", p=self.progress)

    def line(self, text, pause=0.05):
        self.emit("line", text=text)
        self.wait(pause)

    def live(self, text):
        self.emit("live", text=text)

    def sources(self):
        base = os.path.join(self.src or "", "plugin", "src", "Caelestia")
        found = []
        if os.path.isdir(base):
            for root, _, files in os.walk(base):
                for f in files:
                    if f.endswith(".cpp"):
                        found.append(os.path.relpath(os.path.join(root, f[:-4]), base))
        return sorted(found) or FALLBACK_SOURCES

    def run(self, addons, apps):
        self.phase("auth", "Asking for your password", 0.0)
        self.wait(0.6)
        self.ask("password", f"[caelestia] password for {USER}:", auth=True)
        self.wait(0.8)
        self.emit("authok")

        # --- dependencies
        self.phase("deps", "Installing dependencies", 0.04)
        self.line(":: Synchronizing package databases...", 0.4)
        for repo in ("core", "extra", "multilib"):
            self.line(f" {repo} is up to date", 0.15)
        self.line("resolving dependencies...", 0.5)
        self.line("looking for conflicting packages...", 0.4)
        total = len(PACKAGES)
        names = "  ".join(f"{n}-{v}" for n, v in PACKAGES)
        self.line("")
        self.line(f"Packages ({total}) {names}", 0.1)
        self.line("")
        self.line(f"Total Download Size:   {random.uniform(84, 96):.2f} MiB")
        self.line(f"Total Installed Size:  {random.uniform(310, 340):.2f} MiB", 0.3)
        context = [f"Packages ({total}) quickshell-git  caelestia-cli  qt6-declarative  …", "Total Download Size:   88.41 MiB"]
        self.ask("yesno", ":: Proceed with installation? [Y/n]", default="y", context=context)
        self.line(":: Retrieving packages...", 0.3)
        span = (0.55 - 0.04) * 0.9
        for i, (name, ver) in enumerate(PACKAGES, 1):
            for pct in (12, 37, 64, 88, 100):
                self.live(f" {name}-{ver}-x86_64  {random.uniform(0.4, 9):.1f} MiB  {random.uniform(8, 24):.1f} MiB/s 00:0{random.randint(0, 3)} [{'#' * (pct // 5):<20}] {pct:3d}%")
                self.wait(0.06)
            self.prog(0.04 + span * 0.5 * i / total)
        self.live("")
        self.line(f"({total}/{total}) checking keys in keyring", 0.3)
        self.line(f"({total}/{total}) checking package integrity", 0.3)
        self.line(":: Processing package changes...", 0.2)
        for i, (name, ver) in enumerate(PACKAGES, 1):
            self.line(f"({i:>2}/{total}) installing {name}", 0.18)
            self.prog(0.04 + span * (0.5 + 0.5 * i / total))
        self.line(":: Running post-transaction hooks...", 0.3)
        self.line("(1/3) Arming ConditionNeedsUpdate...", 0.2)
        self.line("(2/3) Updating fontconfig cache...", 0.4)
        self.line("(3/3) Updating icon theme caches...", 0.3)

        # --- configure
        self.phase("configure", "Configuring the build", 0.55)
        for text in ("-- The CXX compiler identification is GNU 15.2.1", "-- Detecting CXX compiler ABI info - done",
                     "-- Check for working CXX compiler: /usr/bin/c++ - skipped", "-- Found Qt6: 6.10.1",
                     "-- Found PkgConfig: /usr/bin/pkg-config (found version \"2.5.1\")",
                     "-- Checking for modules 'libpipewire-0.3;aubio;libcava'", "--   Found libpipewire-0.3, version 1.4.9",
                     "--   Found aubio, version 0.4.9", "--   Found libcava, version 0.10.4", "-- Configuring done (1.8s)",
                     "-- Generating done (0.1s)", f"-- Build files have been written to: {HOME}/cykler-caelestia/build"):
            self.line(text, 0.22)

        # --- build
        self.phase("build", "Building", 0.60)
        steps = []
        for s in self.sources():
            steps.append(f"Building CXX object plugin/src/Caelestia/CMakeFiles/caelestia.dir/{s}.cpp.o")
        mods = sorted({s.split("/")[0] for s in self.sources()})
        for m in mods:
            steps.append(f"Running AUTOMOC for target caelestia-{m.lower()}")
            steps.append(f"Running qmlcachegen on {m}/qmldir")
            steps.append(f"Linking CXX shared module Caelestia/{m}/libcaelestia-{m.lower()}plugin.so")
        n = len(steps)
        each = max(0.04, 16.0 / n)
        for i, text in enumerate(steps, 1):
            self.line(f"[{i}/{n}] {text}", each)
            self.prog(0.60 + (0.92 - 0.60) * i / n)

        # --- install
        self.phase("install", "Installing", 0.92)
        self.line("-- Install configuration: \"Release\"", 0.1)
        for m in mods:
            self.line(f"-- Installing: /usr/lib/qt6/qml/Caelestia/{m}/libcaelestia-{m.lower()}plugin.so", 0.07)
            self.line(f"-- Installing: /usr/lib/qt6/qml/Caelestia/{m}/qmldir", 0.05)
        self.line("-- Installing: /etc/xdg/quickshell/caelestia/shell.qml", 0.1)

        if apps:
            self.phase("apps", "Installing your apps", 0.94)
            self.line("==> Installing " + " ".join(apps), 0.4)
            for i, app in enumerate(apps, 1):
                self.line(f"({i}/{len(apps)}) installing {app}", 0.3)

        for addon in addons:
            self.phase(f"addon:{addon}", "Installing the " + addon.replace("-", " "), 0.96)
            self.line("Installing the login screen theme to /usr/share/sddm/themes/cykler-caelestia", 0.4)
            self.line("Created symlink '/etc/systemd/system/timers.target.wants/caelestia-sddm-net.timer'.", 0.4)
            self.line("Login screen set to cykler-caelestia.", 0.3)

        self.wait(0.5)
        self.phase("done", "Done", 1.0)
        self.emit("exit", code=0, reason="", cancelled=False, warnings=[])

    def cancel(self):
        self.live("")
        self.emit("cancelled")
        self.emit("exit", code=130, reason="Cancelled", cancelled=True, warnings=[])


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--src", default="")
    p.add_argument("--dir", required=True)
    a, rest = p.parse_known_args()
    rest = [r for r in rest if r != "--"]
    # the same add-on flags installer.qml hands install.sh
    addons = []
    for i, r in enumerate(rest):
        if r == "--login-screen" or (r == "--with" and i + 1 < len(rest) and "login-screen" in rest[i + 1].split(",")) or (r.startswith("--with=") and "login-screen" in r[7:].split(",")):
            addons = ["login-screen"]
    apps = []
    for i, r in enumerate(rest):
        if r == "--apps" and i + 1 < len(rest):
            apps = [n for n in rest[i + 1].split(",") if n]
    demo = Demo(a.src, a.dir)
    try:
        demo.run(addons, apps)
    except Cancelled:
        demo.cancel()


if __name__ == "__main__":
    sys.exit(main())
