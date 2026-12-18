pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Services
import qs.services
import qs.utils
import qs.modules.launcher

Searcher {
    id: root

    function transformSearch(search: string): string {
        return search.slice(GlobalConfig.launcher.actionPrefix.length);
    }

    list: variants.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        model: GlobalConfig.launcher.actions.values.filter(a => (a.enabled ?? true) && (GlobalConfig.launcher.enableDangerousActions || !(a.dangerous ?? false)) && (a.command?.[0] !== "autocomplete" || a.command?.[1] !== "gpu" || GlobalConfig.plugins.supergfxctl.enabled) && (a.command?.[0] !== "autocomplete" || a.command?.[1] !== "ai" || GlobalConfig.launcher.enableAiSearch) && (a.command?.[0] !== "autocomplete" || a.command?.[1] !== "clip" || GlobalConfig.launcher.enableClipboard) && (a.command?.[0] !== "qrscan" || GlobalConfig.plugins.qrScan.enabled) && (a.command?.[0] !== "webcam" || GlobalConfig.plugins.webcam.enabled))

        Action {}
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ? Tr.trMarked(modelData.name) : Tr.trCtx("Unnamed", "launcher action with no name")
        readonly property string desc: modelData.description ? Tr.trMarked(modelData.description) : Tr.trCtx("No description", "launcher action with no description")
        readonly property string icon: modelData.icon ?? "help_outline"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0)
                return;

            if (command[0] === "autocomplete" && command.length > 1) {
                if (command[1] === "clip" && !GlobalConfig.launcher.enableClipboard) return;
                list.search.text = `${GlobalConfig.launcher.actionPrefix}${command[1]} `;
            } else if (command[0] === "widgets") {
                // Hands the desktop over to its own rearrange mode rather than running anything
                list.screenState.launcher = false;
                list.screenState.deskEditPage = "widgets";
                list.screenState.deskEdit = true;
            } else if (command[0] === "webcam") {
                list.screenState.launcher = false;
                Webcam.toggle();
            } else if (["ocr", "lens", "colourpicker", "qrscan"].includes(command[0])) {
                list.screenState.launcher = false;
                // Lens ends in a browser, so it is handed the one picked in Nexus → Apps (nothing,
                // when none is, leaves it to xdg-open). The scanner is told to open the code when
                // that is its setting; otherwise it copies it
                let extra = [];
                if (command[0] === "lens")
                    extra = GlobalConfig.general.apps.browser;
                else if (command[0] === "qrscan" && GlobalConfig.plugins.qrScan.action === QrScanAction.Open)
                    extra = ["open"];
                Quickshell.execDetached(["bash", `${Quickshell.shellDir}/assets/${command[0]}.sh`, ...extra]);
            } else {
                list.screenState.launcher = false;
                if (!SessionManager.exec(command))
                    Quickshell.execDetached(command);
            }
        }
    }
}
