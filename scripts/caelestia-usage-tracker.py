#!/usr/bin/env python3
"""Keep a daily record of screen time per app, and an estimate of battery use per app.

Run by the shell (daemons/UsageTracker.qml), which writes to stdin whenever something changes:

    focus <app class>      the app on screen, empty for the bare desktop
    title <window title>   the focused window's title (used to tell which website a browser is on)
    active <0|1>           whether the screen is in use: not idle, not locked
    sites <0|1>            whether to record websites
    clear                  forget everything recorded so far

Screen time: every tick the screen is in use counts towards the focused app, and towards the hour
of the day it fell in, both overall and for that app. Only the focused app counts: something
playing in the background is not screen time.

Websites: while a Firefox-family browser is focused, the tab on show is read from the browser's own
session file (recovery.jsonlz4, which it rewrites every 15 s or so) and the time also counts
towards that site's domain, with "www." dropped, so github.com/a/b and www.github.com are both
github.com. The window title picks out which browser window is the focused one.

Battery: while running on battery, the power the battery is giving out is read every sample and
split between apps by the CPU time each used over it. What the CPU doesn't account for (the
screen, the rest of the hardware) goes to the app on screen, or to "Idle" while nothing is in use.
It is an estimate, the same kind GNOME and Android give: Linux keeps no per-app power figures.
How long each app was drawing anything on battery is kept too, which gives its average draw in W.

The record is a JSON file in the state directory, kept for 30 days:

    {"days": {"2026-12-08": {"screen": {app: seconds}, "hours": [seconds x 24],
                             "appHours": {app: [seconds x 24]},
                             "sites": {domain: seconds}, "siteHours": {domain: [seconds x 24]},
                             "power": {app: watt hours}, "powerSecs": {app: seconds},
                             "batterySecs": seconds,
                             "minutes": {"<minute of the day, 0-1439>": {app: seconds}},
                             "sessions": [[start, end, app, domain or ""], ...]}}}

Minutes are only written for minutes the screen was in use, so a day costs nothing for the time
away from it. Sessions are the stretches of use in order, start and end in seconds since midnight:
one runs on for as long as the same app (and, in a browser, the same site) stays on screen, and a
new one starts at every switch. They are what says when something was used, not just how long.
"""

import glob
import json
import os
import select
import shutil
import signal
import sqlite3
import tempfile
import subprocess
import sys
import time
from datetime import date, datetime, timedelta
from urllib.parse import urlsplit

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "caelestia")
FILE = os.path.join(STATE, "usage.json")
TICK = 10  # seconds between screen time ticks
POWER_EVERY = 30  # seconds between battery samples
SAVE_EVERY = 60
KEEP_DAYS = 30
IDLE = "__idle__"
DESKTOP = "__desktop__"
SYSTEM = "__system__"
CLK = os.sysconf("SC_CLK_TCK")
OWN_UID = os.getuid()


def load():
    try:
        with open(FILE, encoding="utf-8") as f:
            data = json.load(f)
            if isinstance(data.get("days"), dict):
                return data
    except (OSError, ValueError):
        pass
    return {"days": {}}


def save(data):
    cutoff = (date.today() - timedelta(days=KEEP_DAYS)).isoformat()
    data["days"] = {k: v for k, v in data["days"].items() if k >= cutoff}
    os.makedirs(STATE, exist_ok=True)
    tmp = FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, separators=(",", ":"))
    os.replace(tmp, FILE)


def today(data):
    day = data["days"].setdefault(date.today().isoformat(), {})
    for key in ("screen", "power", "appHours", "sites", "siteHours", "powerSecs", "minutes"):
        day.setdefault(key, {})
    day.setdefault("batterySecs", 0)
    if not isinstance(day.get("sessions"), list):
        day["sessions"] = []
    hours = day.setdefault("hours", [0] * 24)
    if len(hours) != 24:
        day["hours"] = [0] * 24
    return day


def add_session(day, now_secs, app, site):
    """Count the last tick towards the stretch on screen now: the same one as the tick before if
    nothing changed in between (and no tick was missed), otherwise a new one."""
    sessions = day["sessions"]
    site = site or ""
    last = sessions[-1] if sessions else None
    if last and last[2] == app and last[3] == site and 0 <= now_secs - last[1] <= TICK * 2.5:
        last[1] = now_secs
    else:
        sessions.append([max(0, now_secs - TICK), now_secs, app, site])


def add_hour(table, key, hour, secs):
    hours = table.get(key)
    if not isinstance(hours, list) or len(hours) != 24:
        hours = table[key] = [0] * 24
    hours[hour] += secs


# ── Websites ─────────────────────────────────────────────────────────────────────────────────────

# Window classes of browsers that keep a Firefox session file, and where their profiles live
BROWSERS = {"firefox", "firefox-esr", "librewolf", "zen", "zen-alpha", "zen-beta", "floorp", "waterfox"}
PROFILE_ROOTS = ["~/.config/mozilla/firefox", "~/.mozilla/firefox", "~/.librewolf", "~/.zen", "~/.floorp", "~/.waterfox"]


def lz4_block(src):
    """Decompresses one LZ4 block (what mozlz4 wraps), without needing the lz4 module."""
    dst = bytearray()
    i, n = 0, len(src)
    while i < n:
        token = src[i]
        i += 1
        lit = token >> 4
        if lit == 15:
            while True:
                b = src[i]
                i += 1
                lit += b
                if b != 255:
                    break
        dst += src[i : i + lit]
        i += lit
        if i >= n:
            break
        off = src[i] | (src[i + 1] << 8)
        i += 2
        length = token & 15
        if length == 15:
            while True:
                b = src[i]
                i += 1
                length += b
                if b != 255:
                    break
        length += 4
        start = len(dst) - off
        if off >= length:
            dst += dst[start : start + length]
        else:
            for k in range(length):
                dst.append(dst[start + k])
    return bytes(dst)


def domain_of(url):
    """github.com for https://www.github.com/a/b; None for anything that isn't a website."""
    try:
        parts = urlsplit(url)
    except ValueError:
        return None
    if parts.scheme not in ("http", "https") or not parts.hostname:
        return None
    host = parts.hostname.lower()
    return host[4:] if host.startswith("www.") else host


CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "caelestia", "favicons")


def icon_ext(data):
    if data[:4] == b"\x89PNG":
        return "png"
    if data[:3] == b"\xff\xd8\xff":
        return "jpg"
    if data[:4] == b"GIF8":
        return "gif"
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp"
    if data[:4] == b"\x00\x00\x01\x00":
        return "ico"
    head = data[:200].lstrip().lower()
    if head.startswith(b"<svg") or head.startswith(b"<?xml"):
        return "svg"
    return None


class Favicons:
    """Each website's icon, out of the browser's own favicon store, cached as a file the shell can show.

    The store is a SQLite database the browser keeps open, so it is copied (with its write-ahead log)
    and the copy read. Only done for a site that has no icon yet, and a site the store has nothing
    for is tried again at most once an hour."""

    def __init__(self):
        self.tried = {}

    def ensure(self, data, domain, profile):
        icons = data.setdefault("favicons", {})
        known = icons.get(domain)
        if known and os.path.exists(known):
            return
        now = time.monotonic()
        if not profile or now - self.tried.get(domain, -1e9) < 3600:
            return
        self.tried[domain] = now
        src = os.path.join(profile, "favicons.sqlite")
        if not os.path.exists(src):
            return
        try:
            with tempfile.TemporaryDirectory() as tmp:
                for suffix in ("", "-wal"):
                    if os.path.exists(src + suffix):
                        shutil.copy(src + suffix, os.path.join(tmp, "favicons.sqlite" + suffix))
                db = sqlite3.connect(os.path.join(tmp, "favicons.sqlite"))
                try:
                    rows = db.execute(
                        "SELECT p.page_url, i.icon_url, i.width, i.data FROM moz_icons i "
                        "JOIN moz_icons_to_pages ip ON ip.icon_id = i.id "
                        "JOIN moz_pages_w_icons p ON p.id = ip.page_id "
                        "WHERE p.page_url LIKE ? AND i.data IS NOT NULL",
                        (f"%{domain}%",),
                    ).fetchall()
                    rows += [(r[0], r[0], r[1], r[2]) for r in db.execute(
                        "SELECT icon_url, width, data FROM moz_icons WHERE icon_url LIKE ? AND data IS NOT NULL",
                        (f"%{domain}%",),
                    )]
                finally:
                    db.close()
        except (OSError, sqlite3.Error):
            return
        best = None
        for page, _, width, blob in rows:
            if domain_of(page) != domain or not blob:
                continue
            ext = icon_ext(blob)
            if not ext:
                continue
            # Closest to 64 px, leaning larger: it is drawn at 32 to 48 on a scaled screen
            score = abs((width or 16) - 64) - (0.5 if (width or 0) >= 64 else 0)
            if best is None or score < best[0]:
                best = (score, ext, blob)
        if not best:
            return
        os.makedirs(CACHE, exist_ok=True)
        path = os.path.join(CACHE, f"{domain}.{best[1]}")
        with open(path, "wb") as f:
            f.write(best[2])
        icons[domain] = path


class Sites:
    """Which website the focused browser window is on, from the browser's session file."""

    def __init__(self):
        self.path = None
        self.profile = None
        self.mtime = 0
        self.windows = []  # [(selected tab title, domain)] per window
        self.tabs = {}  # every open tab's title -> domain
        self.by_title = {}  # remembered across saves, so a title seen once still resolves

    def refresh(self):
        files = []
        for root in PROFILE_ROOTS:
            files += glob.glob(os.path.join(os.path.expanduser(root), "*", "sessionstore-backups", "recovery.jsonlz4"))
        if not files:
            return
        try:
            path = max(files, key=os.path.getmtime)
            mtime = os.path.getmtime(path)
        except OSError:
            return
        if path == self.path and mtime == self.mtime:
            return
        self.profile = os.path.dirname(os.path.dirname(path))
        try:
            with open(path, "rb") as f:
                raw = f.read()
            if raw[:8] != b"mozLz40\0":
                return
            data = json.loads(lz4_block(raw[12:]))
        except (OSError, ValueError, IndexError):
            return
        self.path, self.mtime = path, mtime
        self.windows, self.tabs = [], {}
        for w in data.get("windows", []):
            tabs = w.get("tabs", [])
            selected = w.get("selected", 1) - 1
            for j, t in enumerate(tabs):
                entries = t.get("entries") or []
                if not entries:
                    continue
                e = entries[max(0, min(len(entries), t.get("index", len(entries))) - 1)]
                title, dom = e.get("title", ""), domain_of(e.get("url", ""))
                if title:
                    self.tabs[title] = dom
                    if dom:
                        self.by_title[title] = dom
                if j == selected:
                    self.windows.append((title, dom))
        if len(self.by_title) > 500:
            self.by_title = dict(list(self.by_title.items())[-300:])

    def current(self, title):
        self.refresh()
        # The focused window: the one whose tab on show has the title the window has
        for tab_title, dom in self.windows:
            if tab_title and tab_title in title:
                return dom
        for tab_title, dom in self.tabs.items():
            if tab_title and tab_title in title:
                return dom
        for tab_title, dom in self.by_title.items():
            if tab_title and tab_title in title:
                return dom
        # A lone window can only be the one focused, even if its title has moved on since the save
        if len(self.windows) == 1:
            return self.windows[0][1]
        return None


# ── Battery ──────────────────────────────────────────────────────────────────────────────────────


def battery_watts():
    """Watts the battery is giving out, or None while it isn't discharging."""
    base = "/sys/class/power_supply"
    try:
        names = os.listdir(base)
    except OSError:
        return None
    total = 0.0
    found = False
    for name in names:
        path = os.path.join(base, name)
        try:
            with open(os.path.join(path, "type"), encoding="ascii") as f:
                if f.read().strip() != "Battery":
                    continue
            with open(os.path.join(path, "status"), encoding="ascii") as f:
                if f.read().strip() != "Discharging":
                    continue
        except OSError:
            continue

        def read(key):
            try:
                with open(os.path.join(path, key), encoding="ascii") as f:
                    return abs(int(f.read().strip()))
            except (OSError, ValueError):
                return None

        power = read("power_now")
        if power is None:
            current, voltage = read("current_now"), read("voltage_now")
            if current is None or voltage is None:
                continue
            power = current * voltage / 1e6
        total += power / 1e6
        found = True
    return total if found else None


def cpu_total():
    with open("/proc/stat", encoding="ascii") as f:
        return sum(int(v) for v in f.readline().split()[1:])


def processes():
    """{pid: (ppid, comm, cpu ticks)} for the user's own processes."""
    out = {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        try:
            if os.stat(f"/proc/{entry}").st_uid != OWN_UID:
                continue
            with open(f"/proc/{entry}/stat", encoding="utf-8", errors="replace") as f:
                raw = f.read()
        except OSError:
            continue
        # comm is in brackets and may hold spaces or brackets itself
        close = raw.rfind(")")
        comm = raw[raw.find("(") + 1 : close]
        fields = raw[close + 2 :].split()
        try:
            out[int(entry)] = (int(fields[1]), comm, int(fields[11]) + int(fields[12]))
        except (IndexError, ValueError):
            continue
    return out


def window_pids():
    """{pid: app class} for every window, from Hyprland."""
    try:
        clients = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=2, check=False).stdout or "[]")
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return {}
    return {c["pid"]: c.get("class") or c.get("initialClass") or "" for c in clients if c.get("pid", -1) > 0}


def owner(pid, procs, windows, cache):
    """The app a process belongs to: the window's app for it or any process it was started from."""
    chain = []
    p = pid
    app = None
    while p > 1 and p in procs:
        if p in cache:
            app = cache[p]
            break
        if p in windows and windows[p]:
            app = windows[p]
            break
        chain.append(p)
        p = procs[p][0]
    if app is None:
        app = SYSTEM
    for c in chain:
        cache[c] = app
    return app


class PowerSampler:
    def __init__(self):
        self.last_ticks = None
        self.last_total = None
        self.last_time = None

    def sample(self, day, focus, active):
        now = time.monotonic()
        watts = battery_watts()
        procs = processes()
        total = cpu_total()
        ticks = {pid: v[2] for pid, v in procs.items()}

        if watts is not None and self.last_ticks is not None and total > self.last_total:
            dt = now - self.last_time
            wh = watts * dt / 3600
            windows = window_pids()
            cache = {}
            used = {}
            for pid, t in ticks.items():
                delta = t - self.last_ticks.get(pid, t)
                if delta <= 0:
                    continue
                app = owner(pid, procs, windows, cache)
                used[app] = used.get(app, 0) + delta
            span = total - self.last_total
            share_total = 0.0
            power = day["power"]
            secs = day["powerSecs"]
            for app, d in used.items():
                share = min(1.0, d / span)
                share_total += share
                power[app] = power.get(app, 0) + wh * share
                secs[app] = secs.get(app, 0) + dt
            rest = wh * max(0.0, 1 - min(1.0, share_total))
            who = (focus or DESKTOP) if active else IDLE
            power[who] = power.get(who, 0) + rest
            if who not in used:
                secs[who] = secs.get(who, 0) + dt
            day["batterySecs"] = day.get("batterySecs", 0) + dt

        self.last_ticks = ticks
        self.last_total = total
        self.last_time = now


# ── Main loop ────────────────────────────────────────────────────────────────────────────────────


def main():
    data = load()
    focus = ""
    title = ""
    active = True
    track_sites = True
    sites = Sites()
    favicons = Favicons()
    # Icons for the sites already in the record from before they were kept
    try:
        sites.refresh()
        for site in {s for d in data["days"].values() for s in d.get("sites", {})}:
            favicons.ensure(data, site, sites.profile)
    except Exception:
        pass
    sampler = PowerSampler()
    running = True

    def stop(*_):
        nonlocal running
        running = False

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    next_tick = time.monotonic() + TICK
    next_power = time.monotonic()
    next_save = time.monotonic() + SAVE_EVERY
    buffer = ""

    while running:
        wait = max(0.0, min(next_tick, next_power) - time.monotonic())
        try:
            ready, _, _ = select.select([sys.stdin], [], [], wait)
        except (InterruptedError, ValueError):
            ready = []
        if ready:
            chunk = os.read(sys.stdin.fileno(), 4096).decode("utf-8", "replace")
            if not chunk:
                break  # the shell is gone
            buffer += chunk
            while "\n" in buffer:
                line, buffer = buffer.split("\n", 1)
                cmd, _, arg = line.partition(" ")
                if cmd == "focus":
                    focus = arg.strip()
                elif cmd == "title":
                    title = arg.strip()
                elif cmd == "active":
                    active = arg.strip() == "1"
                elif cmd == "sites":
                    track_sites = arg.strip() == "1"
                elif cmd == "clear":
                    data = {"days": {}, "favicons": data.get("favicons", {})}
                    save(data)

        now = time.monotonic()
        if now >= next_tick:
            next_tick += TICK
            if now - next_tick > TICK:  # woke from sleep: don't count the time away
                next_tick = now + TICK
            elif active:
                day = today(data)
                app = focus or DESKTOP
                clock = datetime.now()
                hour = clock.hour
                day["screen"][app] = day["screen"].get(app, 0) + TICK
                day["hours"][hour] += TICK
                add_hour(day["appHours"], app, hour, TICK)
                minute = day["minutes"].setdefault(str(hour * 60 + clock.minute), {})
                minute[app] = minute.get(app, 0) + TICK
                site = None
                if track_sites and focus.lower() in BROWSERS:
                    try:
                        site = sites.current(title)
                    except Exception:  # a session file mid-write, or one in a format not seen before
                        site = None
                    if site:
                        day["sites"][site] = day["sites"].get(site, 0) + TICK
                        add_hour(day["siteHours"], site, hour, TICK)
                        try:
                            favicons.ensure(data, site, sites.profile)
                        except Exception:  # an icon is a nicety; never worth stopping the count for
                            pass
                add_session(day, hour * 3600 + clock.minute * 60 + clock.second, app, site)
        if now >= next_power:
            next_power = now + POWER_EVERY
            try:
                sampler.sample(today(data), focus, active)
            except OSError:
                pass
        if now >= next_save:
            next_save = now + SAVE_EVERY
            save(data)

    save(data)


if __name__ == "__main__":
    main()
