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
    property bool pendingPaste: false
    property string pendingPasteAddress: ""
    property string pendingPasteClass: ""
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
        root.pendingPaste = false;
        clipModel.copyItem(id);
    }

    function pasteItem(id: string): void {
        root.pendingPaste = true;
        root.pendingPasteAddress = root.targetWindowAddress;
        root.pendingPasteClass = root.targetWindowClass;
        root.targetWindowAddress = "";
        root.targetWindowClass = "";
        clipModel.copyItem(id);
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
        expireHours: GlobalConfig.launcher.clipboardExpireHours
        maxBytes: GlobalConfig.launcher.clipboardMaxBytes

        onCopyFinished: success => {
            if (!root.pendingPaste)
                return;

            const addr = root.pendingPasteAddress;
            const storedCls = root.pendingPasteClass;
            root.pendingPaste = false;
            root.pendingPasteAddress = "";
            root.pendingPasteClass = "";

            if (!success)
                return;

            const cls = storedCls || (Hypr.activeToplevel?.lastIpcObject?.class ?? "").toLowerCase();
            const isTerm = root.terminalClasses.some(t => cls.includes(t));
            const mods = isTerm ? "CTRL SHIFT" : "CTRL";
            const windowSelector = addr ? `address:0x${addr.replace(/^0x/, "")}` : "";

            if (Hypr.usingLua) {
                if (windowSelector)
                    Hypr.dispatch(`hl.dsp.send_shortcut({ mods = "${mods}", key = "V", window = "${windowSelector}" })`);
                else
                    Hypr.dispatch(`hl.dsp.send_shortcut({ mods = "${mods}", key = "V" })`);
            } else {
                Hypr.dispatch(windowSelector ? `sendshortcut ${mods}, V, ${windowSelector}` : `sendshortcut ${mods}, V`);
            }
        }
    }
}
