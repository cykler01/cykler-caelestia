//@ pragma Env QS_CRASHREPORT_URL=https://github.com/caelestia-dots/shell/issues/new?template=crash.yml
//@ pragma DefaultEnv QS_NO_RELOAD_POPUP=1
//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma DefaultEnv QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000

import "modules"
import "modules/drawers"
import "modules/background"
import "modules/bottomtext"
import "modules/areapicker"
import "modules/notifpopout"
import "modules/overview"
import "modules/switcher"
import "modules/polkit"
import "modules/todopopout"
import "modules/notepadpopout"
import "modules/lock"
import "modules/lockeditor"
import QtQuick
import Quickshell
import Caelestia
import Caelestia.Config
import qs.services
import qs.modules.areapicker
import qs.modules.background
import qs.modules.bottomtext
import qs.modules.drawers
import qs.modules.festive
import qs.modules.forcequit
import qs.modules.lock
import qs.modules.mirrorbar
import qs.modules.webcam
import qs.daemons

ShellRoot {
    id: root

    settings.watchFiles: false

    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily
        Notifs;
        Clipboard;
        NotchIsland;
        // NOTE(fork): nothing else holds a reference to the alarms until the timer panel is opened,
        // and a singleton nobody has asked for is never built - which would leave every alarm
        // waiting on someone to go and look at it before it could ring
        Alarms;
        Players;
        Brightness;
        // NOTE(fork): holds the floating-mode shortcut and puts the workspaces' float rules back
        FloatingWorkspaces;
        // NOTE(fork): watches for wallpaper changes to put a wallpaper's own colour mode back
        WallpaperModes;
        // NOTE(fork): the shell's colours follow the playing album's art when switched on, which
        // has to be watching from the start rather than from whenever its switch is first looked at
        AlbumColours;
        // NOTE(fork): the website's builds are watched from the start, so a run is caught whether
        // or not its card is on the desktop
        Builds;
        // NOTE(fork): puts a saved charge limit back at startup, before the card is ever opened
        ChargeLimit;
        // NOTE(fork): reads whether Wormhole is on at startup, so its floating window rule is
        // ready before the first portal dialog request
        Wormhole;
        Weather.reload();

        if (GlobalConfig.utilities.vpn.enabled)
            VPN;
    }

    FontLoader {
        source: Quickshell.shellPath("assets/google-sans-flex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
    }

    Binding {
        target: ShellState
        property: "shellRoot"
        value: root
    }

    // Modules

    // Scales continuous (trackpad) scroll deltas for every scrollable in the shell
    ScrollGain {}

    ServiceLoader {}
    // Asks for privileged actions in the shell's own prompt; see modules/polkit
    Polkit {}

    Background {}
    // NOTE(fork): a random line along the bottom of the screen; see modules/bottomtext
    TextOverlay {}
    // NOTE(fork): the festive plugins' layer above windows; before Drawers so the panels stay over it
    Festive {}
    Drawers {}
    AreaPicker {}
    // NOTE(fork): click a window to force quit it; see modules/forcequit
    ForceQuit {}
    // NOTE(fork): the strip over a mirrored phone's window; see modules/mirrorbar
    MirrorBar {}
    // NOTE(fork): the webcam mirror's window; see modules/webcam
    WebcamMirror {}
    NotifPopout {}
    Overview {}
    // NOTE(fork): Alt+Tab, a row of live window pictures; see modules/switcher
    Switcher {}
    TodoPopout {}
    NotepadPopout {}
    // Both sit behind the same switch, so with lock.enabled off there is no lock screen to show
    // and none to edit
    Loader {
        active: Config.lock.enabled
        sourceComponent: Lock {}
    }
    // NOTE(fork): the lock screen layout editor, opened from Nexus
    Loader {
        active: Config.lock.enabled
        sourceComponent: LockEditor {}
    }

    // Daemons
    Shortcuts {}
    BatteryMonitor {}
    IdleMonitors {}
    WallpaperRotator {}
    LoginScreenSync {}
    UsageTracker {}
    OffscreenRescue {}
    NotchDemo {}
    MonitorIdentifier {
        id: monitorIdentifier
    }
}
