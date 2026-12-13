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
│   ├── .local/state/caelestia/   scheme.json, wallpaper/path.txt, monitors.json, keyboard.json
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

The quickest way is the installer's add-on, which installs greetd and does everything below
except switching display manager:

```sh
./install.sh --with keybinds,greetd-login     # keybinds brings Hyprland and the Caelestia config
```

It's an alternative to the SDDM theme (`--with login-screen`): pick one. By hand instead, install
greetd itself (`install-greeter.sh` stops if it isn't there):

```sh
sudo pacman -S greetd       # Arch
sudo dnf install greetd     # Fedora
```

Build and install the shell, so `greeter.qml` is in place:

```sh
cmake --build build && sudo cmake --install build
```

Then:

```sh
sudo greetd/install-greeter.sh --current        # or --current --cage
greetd/sync-greeter.sh                          # as each account that signs in
```

`--current` writes `/etc/greetd/config.toml` (the old one is kept as
`config.toml.caelestia-backup`). Switching display manager is left to you. Keep the old one
installed until you're happy, and swap it for whichever you had (`sddm`, `gdm`, ...):

```sh
sudo systemctl disable sddm && sudo systemctl enable greetd
```

and back again, from a TTY (Ctrl+Alt+F2) if need be:

```sh
sudo systemctl disable greetd && sudo systemctl enable sddm
```

### Screens and keyboard

The login screen's Hyprland takes on the account's monitor layout (resolution, refresh rate,
scale, position), so the lock is drawn the size it is in the session: the one saved under
**Nexus > Monitors**, or, until one has been, the screens as the session last ran them. Screens
that aren't plugged in are skipped, and if nothing comes on they all go back to their preferred
mode (`greetd/apply-layout.py`).

With more than one screen the password field, the pickers and the power buttons go on the one
the mouse is on, so moving it over brings them along. To keep them on one screen, name it
(`hyprctl monitors` lists them):

```sh
sudo greetd/install-greeter.sh --monitor DP-3     # --monitor '' to go back to following the mouse
```

The keyboard layout is the one the account's session types in, so a password is typed the same
way as at the lock, even where the Hyprland config sets a different one from the system's. Before
an account has synced, it's the system's, from `localectl`. Anything else for the login
screen's Hyprland (a monitor's mode, say) goes in `/etc/greetd/caelestia/local.lua`, which is
loaded last and never overwritten.

### When it goes wrong

greetd's own log has the sign-in attempts and anything the session printed as it started:

```sh
journalctl -u greetd -b
```

What the greeter itself printed (a QML error that left the screen empty, say) is kept in its
state directory, with the start before it in `greeter.log.old`:

```sh
sudo cat /var/lib/caelestia-greeter/state/greeter.log
```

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
