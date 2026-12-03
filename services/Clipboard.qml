pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Models
import qs.services

Singleton {
    id: root

    readonly property alias model: clipModel
    readonly property alias count: clipModel.count
    property alias search: clipModel.search
    property string targetWindowAddress: ""
    readonly property var terminalClasses: ["kitty", "alacritty", "foot", "wezterm", "org.wezfurlong.wezterm", "ghostty", "com.mitchellh.ghostty", "konsole", "gnome-terminal"]

    function captureTargetWindow(): void {
        const addr = Hypr.activeToplevel?.address ?? "";
        if (addr)
            root.targetWindowAddress = addr;
    }

    function copyItem(id: string): void {
        clipModel.copyItem(id);
    }

    function pasteItem(id: string): void {
        clipModel.copyItem(id);
        const addr = root.targetWindowAddress;
        root.targetWindowAddress = "";
        if (addr)
            Hypr.focusWindow(addr);

        const cls = (Hypr.activeToplevel?.lastIpcObject?.class ?? "").toLowerCase();
        const isTerm = root.terminalClasses.some(t => cls.includes(t));
        // Dispatch a single command string without a window selector so Hyprland targets the active/focused window
        Hypr.dispatch(isTerm ? "sendshortcut CTRL SHIFT, V" : "sendshortcut CTRL, V");
    }

    function togglePin(id: string): void {
        clipModel.togglePin(id);
    }

    function removeItem(id: string): void {
        clipModel.removeItem(id);
    }

    function clearUnpinned(): void {
        clipModel.clearUnpinned();
    }

    function captureNow(): void {
        clipModel.captureNow();
    }

    ClipboardModel {
        id: clipModel

        enabled: GlobalConfig.launcher.enableClipboard
        maxItems: GlobalConfig.launcher.clipboardMaxItems
        expire24h: GlobalConfig.launcher.clipboardExpire24h
        maxBytes: GlobalConfig.launcher.clipboardMaxBytes
    }
}