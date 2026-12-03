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
    property string targetWindowClass: ""
    readonly property var terminalClasses: ["kitty", "alacritty", "foot", "wezterm", "org.wezfurlong.wezterm", "ghostty", "com.mitchellh.ghostty", "konsole", "gnome-terminal"]

    function captureTargetWindow(): void {
        const top = Hypr.activeToplevel;
        const addr = top?.address ?? "";
        if (addr) {
            root.targetWindowAddress = addr;
            root.targetWindowClass = (top?.lastIpcObject?.class ?? "").toLowerCase();
        }
    }

    function copyItem(id: string): void {
        clipModel.copyItem(id);
    }

    function pasteItem(id: string): void {
        clipModel.copyItem(id);
        const addr = root.targetWindowAddress;
        const cls = root.targetWindowClass || (Hypr.activeToplevel?.lastIpcObject?.class ?? "").toLowerCase();
        root.targetWindowAddress = "";
        root.targetWindowClass = "";

        const isTerm = root.terminalClasses.some(t => cls.includes(t));
        const mods = isTerm ? "CTRL SHIFT" : "CTRL";
        const selector = addr ? `, address:0x${addr.replace(/^0x/, "")}` : "";
        Hypr.dispatch(`sendshortcut ${mods}, V${selector}`);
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