import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import qs.components.misc
import qs.services
import qs.modules.nexus

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.hasFullscreenWindow(Hypr.focusedMonitor)

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Open nexus"
        onPressed: WindowFactory.create()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = ShellState.forActive();
            v.launcher = v.dashboard = v.osd = v.utilities = !(v.launcher || v.dashboard || v.osd || v.utilities);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const screenState = ShellState.forActive();
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // The notification dock, media library, to-do list, notepad and AI chat are tabs of the
        // sidebar's own top card (see modules/sidebar/Content.qml), rather than a separate popout
        name: "notifPopoutOpen"
        description: "Open the sidebar"
        onPressed: {
            if (!root.hasFullscreen)
                ShellState.forActive().sidebar = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "notifPopoutClose"
        description: "Close the sidebar, go back a tab, or open the overview"
        onPressed: {
            const screenState = ShellState.forActive();
            // NOTE(fork): the overview comes out of the left edge, so this swipe (left to right)
            // pulls it out - but only with the sidebar closed, and the other swipe puts it away.
            // Swiping this way again with it open does nothing, rather than anything surprising
            if (screenState.overview)
                return;

            if (!screenState.sidebar) {
                if (!root.hasFullscreen)
                    screenState.overview = true;
                return;
            }

            // NOTE(fork): the way back through the tabs the other swipe goes forward through; only
            // from the first tab does it close the sidebar
            const tabs = SidebarTabs.keys;
            const at = tabs.indexOf(screenState.notifPopoutTabKey);
            if (at > 0)
                screenState.notifPopoutTabKey = tabs[at - 1];
            else
                screenState.sidebar = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // What the sidebar's left swipe does: opening it the first time, then moving between its
        // tabs on every swipe after that, since a gesture can only carry one action
        name: "notifPopoutOpenOrNextTab"
        description: "Open the sidebar, or switch its tab"
        onPressed: {
            const screenState = ShellState.forActive();
            // NOTE(fork): with the overview out, this swipe (right to left) puts it back into the
            // edge it came from; the sidebar only comes out once it is closed
            if (screenState.overview) {
                screenState.overview = false;
                return;
            }

            if (!screenState.sidebar) {
                screenState.sidebar = true;
                return;
            }

            // Every enabled tab in the tab bar's order, then back to the first. The notification
            // dock always comes first
            const tabs = SidebarTabs.keys;
            screenState.notifPopoutTabKey = tabs[(tabs.indexOf(screenState.notifPopoutTabKey) + 1) % tabs.length];
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "overviewOpen"
        description: "Open the overview"
        onPressed: {
            if (!root.hasFullscreen)
                ShellState.forActive().overview = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "overviewClose"
        description: "Close the overview"
        onPressed: ShellState.forActive().overview = false
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "overview"
        description: "Toggle the overview"
        onPressed: {
            const screenState = ShellState.forActive();
            if (!screenState.overview && root.hasFullscreen)
                return;
            screenState.overview = !screenState.overview;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // The to-do list is a tab of the sidebar rather than a panel of its own
        name: "todoPopout"
        description: "Toggle the to-do list"
        onPressed: {
            const screenState = ShellState.forActive();
            const isTodoOpen = screenState.sidebar && screenState.notifPopoutTabKey === "todo";
            if (isTodoOpen) {
                screenState.sidebar = false;
            } else {
                if (root.hasFullscreen || !SidebarTabs.isEnabled("todo"))
                    return;
                screenState.notifPopoutTabKey = "todo";
                screenState.sidebar = true;
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // The notepad is a tab of the sidebar rather than a panel of its own
        name: "notepadPopout"
        description: "Toggle the notepad"
        onPressed: {
            const screenState = ShellState.forActive();
            const isNotepadOpen = screenState.sidebar && screenState.notifPopoutTabKey === "notes";
            if (isNotepadOpen) {
                screenState.sidebar = false;
            } else {
                if (root.hasFullscreen || !SidebarTabs.isEnabled("notes"))
                    return;
                screenState.notifPopoutTabKey = "notes";
                screenState.sidebar = true;
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            if (!screenState || !Config.forScreen(screenState.modelData.name).sidebar.enabled)
                return;
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.utilities = !screenState.utilities;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // Open clipboard history directly in the launcher so auto-paste can return to the prior window
        name: "clipboard"
        description: "Toggle clipboard history popup"
        onPressed: {
            if (root.hasFullscreen || !GlobalConfig.launcher.enableClipboard)
                return;

            const screenState = ShellState.forActive();
            if (screenState.launcher && screenState.launcherClipboardMode) {
                screenState.launcher = false;
                return;
            }

            Clipboard.captureTargetWindow();
            screenState.launcherSearchRequest = "";
            screenState.launcherClipboardMode = true;
            screenState.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // NOTE(fork): opens the launcher's emoji picker, in place of the CLI's fuzzel one
        // (`caelestia emoji -p`). A second press while it is open closes it again
        name: "emoji"
        description: "Toggle the emoji picker"
        onPressed: {
            if (root.hasFullscreen)
                return;

            const screenState = ShellState.forActive();
            if (screenState.launcher && screenState.launcherEmojiMode) {
                screenState.launcher = false;
                return;
            }

            screenState.launcherClipboardMode = false;
            screenState.launcherSearchRequest = `${GlobalConfig.launcher.actionPrefix}emoji `;
            screenState.launcherEmojiMode = true;
            screenState.launcher = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "ocr"
        description: "Run OCR"
        onPressed: Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/ocr.sh`])
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        // NOTE(fork): the QR & barcode scanner plugin's keybind. The bind itself is only made
        // while the plugin is on (see services/Hypr.qml), and this refuses a stale one as well
        name: "qrscan"
        description: "Scan a QR code or barcode"
        onPressed: {
            if (!GlobalConfig.plugins.qrScan.enabled)
                return;
            const open = GlobalConfig.plugins.qrScan.action === QrScanAction.Open;
            Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/qrscan.sh`, ...(open ? ["open"] : [])]);
        }
    }

    IpcHandler {
        function toggle(drawer: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "session", "dashboard"].includes(drawer))
                    return;
                const screenState = ShellState.forActive();
                screenState[drawer] = !screenState[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    IpcHandler {
        function open(): void {
            WindowFactory.create();
        }

        // Opens Nexus on one settings page, e.g. `caelestia shell nexus openPage updates` (see PageRegistry)
        function openPage(page: string): void {
            WindowFactory.create(null, {
                startPage: page
            });
        }

        target: "nexus"
    }

    IpcHandler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
