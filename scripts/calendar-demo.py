#!/usr/bin/env python3
"""Swap the real calendars for made-up ones while filming, and back again.

    calendar-demo.py on      hide every calendar ticked in GNOME Calendar and add three demo ones,
                             filled with events laid out round today
    calendar-demo.py off     remove the demo calendars and tick the real ones again, as they were
    calendar-demo.py status

Nothing real is deleted or edited: "on" only unticks the calendars (what the checkboxes in GNOME
Calendar's sidebar do, and what the shell's calendar helper follows), after noting which were
ticked and which one new events go to. "off" puts exactly that back. Since everything goes through
evolution-data-server, the shell's widgets and dashboard follow along live, and an event added in
GNOME Calendar while it is on lands in a demo calendar (it is made the default), so it is gone again
with the rest.
"""

from __future__ import annotations

import json
import os
import shutil
import sys
from datetime import date, datetime, timedelta, timezone

import gi

gi.require_version("EDataServer", "1.2")
gi.require_version("ECal", "2.0")
for _v in ("4.0", "3.0"):
    try:
        gi.require_version("ICalGLib", _v)
        break
    except ValueError:
        pass
from gi.repository import ECal, EDataServer, ICalGLib  # noqa: E402

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "caelestia", "calendar-demo.json")

DATA = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "evolution", "calendar")

# uid, name, colour. "Holidays" in the name is what makes the shell count it as the once-a-year kind
DEMO = [
    ("caelestia-demo-plans", "Plans", "#3584e4"),
    ("caelestia-demo-routine", "Routine", "#9a9996"),
    ("caelestia-demo-yearly", "Birthdays & Holidays", "#33d17a"),
]
CAL = EDataServer.SOURCE_EXTENSION_CALENDAR


def utc(d: datetime) -> str:
    return d.astimezone(timezone.utc).strftime("%Y%m%dT%H%M%SZ")


def vevent(uid: str, summary: str, start, end, location: str = "", rrule: str = "") -> str:
    if isinstance(start, datetime):
        when = f"DTSTART:{utc(start)}\nDTEND:{utc(end)}"
    else:
        when = f"DTSTART;VALUE=DATE:{start:%Y%m%d}\nDTEND;VALUE=DATE:{end:%Y%m%d}"
    lines = ["BEGIN:VEVENT", f"UID:{uid}", f"DTSTAMP:{utc(datetime.now())}", when, f"SUMMARY:{summary}"]
    if location:
        lines.append(f"LOCATION:{location}")
    if rrule:
        lines.append(f"RRULE:{rrule}")
    lines.append("END:VEVENT")
    return "\n".join(lines)


def events() -> dict[str, list[str]]:
    now = datetime.now()
    today = now.date()
    n = 0

    def at(off: int, h: int, m: int = 0) -> datetime:
        d = today + timedelta(days=off)
        return datetime(d.year, d.month, d.day, h, m)

    out: dict[str, list[str]] = {uid: [] for uid, _, _ in DEMO}

    def add(cal: str, summary: str, start, minutes_or_days: int = 1, location: str = "", rrule: str = "") -> None:
        nonlocal n
        n += 1
        if isinstance(start, datetime):
            end = start + timedelta(minutes=minutes_or_days)
        else:
            end = start + timedelta(days=minutes_or_days)
        out[cal].append(vevent(f"caelestia-demo-{n}", summary, start, end, location, rrule))

    plans, routine, yearly = (uid for uid, _, _ in DEMO)
    day = lambda off: today + timedelta(days=off)  # noqa: E731

    # the routine, from a few weeks back so the past month is filled in too
    first = day(-42)
    monday = first - timedelta(days=first.weekday())
    add(routine, "Standup", datetime(monday.year, monday.month, monday.day, 9, 30), 15, "Video call", "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR")
    add(routine, "Gym", datetime(monday.year, monday.month, monday.day, 7, 0), 60, "", "FREQ=WEEKLY;BYDAY=MO,WE,FR")
    tue = monday + timedelta(days=1)
    add(routine, "Linear Algebra", datetime(tue.year, tue.month, tue.day, 11, 0), 90, "Hall B", "FREQ=WEEKLY;BYDAY=TU,TH")

    # something within the hour, for the countdowns
    soon = datetime.fromtimestamp((int(now.timestamp()) // 900 + 1) * 900) + timedelta(minutes=30)
    add(plans, "Coffee with Jordan", soon, 45, "Blue Door Café")
    add(plans, "Design review", at(0, 16), 60, "Room 4B")
    add(plans, "Dentist", at(1, 10, 30), 45)
    add(plans, "Weekend in Lisbon", day(3), 3)
    add(plans, "Project deadline", day(6))
    add(plans, "Concert — Aurora", at(9, 20), 180, "Harpa")
    add(plans, "Haircut", at(13, 17), 30)
    add(plans, "Team offsite", day(18), 2)
    add(plans, "Exam — Linear Algebra", at(25, 9), 120, "Hall A")
    add(plans, "Climbing", at(31, 18), 120)
    add(plans, "Hackathon", day(38), 2)
    add(plans, "Movie night", at(-2, 19, 30), 150)
    add(plans, "Interview panel", at(-6, 14), 60)
    add(plans, "Flight home", at(-12, 8, 15), 210)

    for off, name in ((2, "Maya's birthday"), (15, "Sam's birthday"), (-9, "Leo's birthday"), (27, "Anniversary")):
        add(yearly, name, day(off), 1, "", "FREQ=YEARLY")
    for m, d, name in ((1, 1, "New Year's Day"), (2, 14, "Valentine's Day"), (10, 31, "Halloween"),
                       (12, 24, "Christmas Eve"), (12, 25, "Christmas Day"), (12, 31, "New Year's Eve")):
        add(yearly, name, date(today.year - 1, m, d), 1, "", "FREQ=YEARLY")
    return out


def calendars(registry) -> list:
    return list(registry.list_sources(CAL))


def set_selected(source, on: bool) -> None:
    ext = source.get_extension(CAL)
    if ext.get_selected() != on:
        ext.set_selected(on)
        source.write_sync(None)


def remove_demo(registry) -> None:
    for uid, _, _ in DEMO:
        source = registry.ref_source(uid)
        if source:
            source.remove_sync(None)
        # the local backend leaves the calendar's file behind, which a later "on" would pick
        # straight back up, doubling every event. only ever our own uids, under our own names
        shutil.rmtree(os.path.join(DATA, uid), ignore_errors=True)


def turn_on(registry) -> None:
    if os.path.exists(STATE):
        sys.exit(f"Already on (state kept in {STATE}). Run 'off' first.")
    demo_uids = {uid for uid, _, _ in DEMO}
    ticked = [s.get_uid() for s in calendars(registry)
              if s.get_uid() not in demo_uids and s.get_extension(CAL).get_selected()]
    default = registry.ref_default_calendar()
    # written before anything changes, so a failure halfway can still be undone with "off"
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        json.dump({"ticked": ticked, "default": default.get_uid() if default else None}, f, indent=2)

    remove_demo(registry)  # left over from a run that did not finish
    for source in calendars(registry):
        if source.get_uid() in ticked:
            set_selected(source, False)

    content = events()
    for uid, name, colour in DEMO:
        source = EDataServer.Source.new_with_uid(uid, None)
        source.set_parent("local-stub")
        source.set_display_name(name)
        ext = source.get_extension(CAL)
        ext.set_backend_name("local")
        ext.set_color(colour)
        ext.set_selected(True)
        registry.commit_source_sync(source, None)
        source = registry.ref_source(uid)
        client = ECal.Client.connect_sync(source, ECal.ClientSourceType.EVENTS, 30, None)
        for text in content[uid]:
            client.create_object_sync(ICalGLib.Component.new_from_string(text), ECal.OperationFlags.NONE, None)
    registry.set_default_calendar(registry.ref_source(DEMO[0][0]))
    print(f"Demo calendars on; {len(ticked)} real calendar(s) hidden. Run 'off' when done.")


def turn_off(registry) -> None:
    state = None
    if os.path.exists(STATE):
        with open(STATE) as f:
            state = json.load(f)
    if state and state.get("default"):
        source = registry.ref_source(state["default"])
        if source:
            registry.set_default_calendar(source)
    remove_demo(registry)
    if state is None:
        print("Was not on; removed any leftover demo calendars.")
        return
    for source in calendars(registry):
        if source.get_uid() in state["ticked"]:
            set_selected(source, True)
    os.remove(STATE)
    print(f"Real calendars back ({len(state['ticked'])} ticked again); demo calendars removed.")


def main() -> None:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "status"
    registry = EDataServer.SourceRegistry.new_sync(None)
    if cmd == "on":
        turn_on(registry)
    elif cmd == "off":
        turn_off(registry)
    elif cmd == "status":
        print("on" if os.path.exists(STATE) else "off")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
