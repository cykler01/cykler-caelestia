# greetd login screen

The lock screen as a [greetd](https://sr.ht/~kennylevinsen/greetd/) greeter: the same canvas, in
the layout made under **Nexus > Lock screen > Edit layout**, over the same blurred wallpaper and
in the same colours, with an account picker, a session picker and the power buttons along the
bottom.

## How it fits together

greetd runs its greeter as an account of its own before anyone has signed in, so it can't read
anybody's config. Each account hands it a copy instead:

```
/var/lib/caelestia-greeter/
├── users/<account>/current/      the account's look, laid out like a home directory
│   ├── .config/caelestia/        shell.json (the lock layout is in here), monitors/
│   ├── .local/state/caelestia/   scheme.json, wallpaper/path.txt
│   ├── .local/share/fonts/       configured fonts that were only installed in the home
│   ├── .face
│   └── files/                    anything shell.json pointed at in the home (the wallpaper…)
└── state/                        the greeter's own: last account and session, caches
```

- **`sync-greeter.sh`** writes the copy. The shell runs it by itself (`daemons/GreeterSync.qml`)
  whenever the scheme, wallpaper, config or profile picture changes, once the greeter is
  installed. Each account's directory is its own to write and readable by the greeter's group only.
- **`greetd-greeter.sh`** starts the greeter (`greeter.qml`, installed beside `shell.qml`) with
  `HOME` set to the last account's copy and `USER` to that account, so `Config`, `Colours` and the
  lock canvas read exactly as they do in that account's session. Picking another account restarts
  it as that one.
- **`hyprland.lua`** is the compositor greetd starts it in. With `--cage` it runs in cage instead
  (one screen only, but lighter).

Elements that only mean something inside a session (media, notifications, desktop widgets, the
equalizer, logging out) are left out of the layout on the login screen.

## Installing

Build and install the shell first, so `greeter.qml` is in place:

```sh
cmake --build build && sudo cmake --install build
```

Then:

```sh
sudo greetd/install-greeter.sh --current        # or --current --cage
greetd/sync-greeter.sh                          # as each account that signs in
```

`--current` writes `/etc/greetd/config.toml` (the old one is kept as
`config.toml.caelestia-backup`). Switching display manager is left to you:

```sh
sudo systemctl disable sddm
sudo systemctl enable greetd
```

The keyboard layout at the login screen comes from `localectl`. Anything else for the login
screen's Hyprland (a monitor's mode, say) goes in `/etc/greetd/caelestia/local.lua`, which is
loaded last and never overwritten.

## Trying it without greetd

With no greetd to talk to, `greeter.qml` opens as a window with a pretend sign-in behind it:

```sh
qs -p greeter.qml
```

A password of `fail` (or none) is turned down; anything else "starts" the picked session, says
what it would have run, and closes. It can also be driven without typing into it:

```sh
qs -p greeter.qml ipc call greeter status
qs -p greeter.qml ipc call greeter submit hunter2
```

To see it in another account's synced look, as greetd would show it:

```sh
HOME=/var/lib/caelestia-greeter/users/<account>/current USER=<account> qs -p greeter.qml
```

## Not done yet

- Fingerprint and face sign-in: greetd runs PAM itself, one conversation at a time.
- X11 sessions: only `wayland-sessions` are listed.
- Each account's directory is made by `install-greeter.sh`, so an account added later needs it
  run again.
