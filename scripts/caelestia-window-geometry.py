#!/usr/bin/env python3
"""Streams where every window is, for the snow plugin (modules/festive), as one JSON line per change.

    {"t": 12345.6, "monitors": {"eDP-1": [1, -98]}, "clients": [
        {"a": "0x55..", "x": 82, "y": 32, "w": 2286, "h": 1436, "f": 0, "p": 0, "o": 3, "ws": 1,
         "m": "eDP-1"}]}

"t" is a monotonic time in milliseconds, so the shell can tell how fast a window moved between two
lines. "monitors" maps each monitor to the workspaces showing on it (the active one, and the special
one if it is open). "f" is floating, "p" pinned, "o" the focus history id (0 is the focused
window). Hidden and fullscreen windows are left out; "fs" lists the workspaces with a fullscreen
window on them.

Hyprland sends no event while a window is dragged or while tiled windows slide into place, so it
is asked for the clients over its socket directly: quickly for a while after anything has moved,
slowly once everything has been still. Going through Quickshell's own refresh instead would wake
every binding in the shell that reads a window's details, dozens of times a second, during a drag.

Exits as soon as stdin closes, which is how the shell stops it.
"""

from __future__ import annotations

import json
import os
import select
import socket
import sys
import time

FAST_S = 1 / 60
SLOW_S = 0.15
# How long to keep polling quickly after the last movement
FAST_FOR_S = 1.2


def socket_path() -> str:
    runtime = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    return os.path.join(runtime, "hypr", sig, ".socket.sock")


def request(path: str, cmd: str):
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
        s.settimeout(1)
        s.connect(path)
        s.sendall(cmd.encode())
        chunks = []
        while True:
            data = s.recv(65536)
            if not data:
                break
            chunks.append(data)
    return json.loads(b"".join(chunks) or b"null")


def snapshot(path: str) -> dict:
    mons = request(path, "j/monitors") or []
    monitors = {}
    for m in mons:
        shown = [m.get("activeWorkspace", {}).get("id")]
        special = m.get("specialWorkspace", {}).get("id", 0)
        if special:
            shown.append(special)
        monitors[m["name"]] = shown

    clients = []
    fullscreen = set()
    for c in request(path, "j/clients") or []:
        if not c.get("mapped", True) or c.get("hidden"):
            continue
        ws = c.get("workspace", {}).get("id")
        if c.get("fullscreen", 0):
            fullscreen.add(ws)
            continue
        x, y = c.get("at", [0, 0])
        w, h = c.get("size", [0, 0])
        clients.append({
            "a": c.get("address", ""),
            "x": x,
            "y": y,
            "w": w,
            "h": h,
            "f": 1 if c.get("floating") else 0,
            "p": 1 if c.get("pinned") else 0,
            "o": c.get("focusHistoryID", 0),
            "ws": ws,
            "m": c.get("monitor"),
        })

    # Clients name their monitor by id; the shell knows monitors by name
    ids = {m.get("id"): m["name"] for m in mons}
    for c in clients:
        c["m"] = ids.get(c["m"], c["m"])

    return {"monitors": monitors, "clients": clients, "fs": sorted(x for x in fullscreen if x is not None)}


def main() -> int:
    path = socket_path()
    last = None
    last_change = 0.0

    while True:
        now = time.monotonic()
        try:
            snap = snapshot(path)
        except (OSError, ValueError):
            snap = None

        if snap is not None:
            key = json.dumps(snap, sort_keys=True)
            if key != last:
                last = key
                last_change = now
                snap["t"] = round(now * 1000, 1)
                sys.stdout.write(json.dumps(snap, separators=(",", ":")) + "\n")
                sys.stdout.flush()

        wait = FAST_S if now - last_change < FAST_FOR_S else SLOW_S
        # Sleeping on stdin rather than time.sleep, so the shell closing it ends this at once
        ready, _, _ = select.select([sys.stdin], [], [], wait)
        if ready and not sys.stdin.buffer.read1(4096):
            return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (KeyboardInterrupt, BrokenPipeError):
        sys.exit(0)
