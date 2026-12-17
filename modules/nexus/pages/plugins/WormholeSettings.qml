pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the Desktop portals (Wormhole) plugin's details. See services/Wormhole.qml for what
// it reads and runs, and assets/wormhole-portal.sh for the install itself.
ColumnLayout {
    id: root

    readonly property bool workingInstall: Wormhole.state === "working" && Wormhole.action === "--install"
    readonly property bool workingRemove: Wormhole.state === "working" && Wormhole.action === "--remove"

    readonly property string headline: {
        if (!Wormhole.checked)
            return Tr.tr("Checking…");
        if (root.workingInstall)
            return Tr.tr("Installing Wormhole");
        if (root.workingRemove)
            return Tr.tr("Removing Wormhole");
        if (Wormhole.state === "working")
            return Tr.tr("Applying the change");
        if (!Wormhole.installed)
            return Tr.tr("Not installed");
        if (!Wormhole.configured)
            return Tr.tr("Installed, not selected");
        return Tr.tr("Desktop portals use Wormhole");
    }

    readonly property string explanation: {
        if (!Wormhole.checked)
            return Tr.tr("Reading the portal settings.");
        if (root.workingInstall)
            return Tr.tr("Fetching and building AstraSuite's Wormhole with CMake. This can take a few minutes; the source is kept in the cache for next time.");
        if (root.workingRemove)
            return Tr.tr("Stopping Wormhole and putting the previous portal settings back.");
        if (Wormhole.state === "working")
            return Tr.tr("Restarting xdg-desktop-portal so the change takes effect.");
        if (!Wormhole.installed)
            return Tr.tr("Wormhole is not installed. Installing it builds it from source into ~/.local and selects it for desktop portals. It needs git, CMake, a C++ compiler and the Qt 6, PipeWire and Wayland development packages.");
        if (!Wormhole.configured)
            return Tr.tr("The Wormhole files are installed, but xdg-desktop-portal still uses its other backend. Switch it on below so file pickers, app choosers, screen sharing and permission dialogs open Wormhole.");
        return Tr.tr("Wormhole provides the xdg-desktop-portal dialogs, so they match the shell's colours, fonts and shapes. The shell's own screenshot and colour picker stay in use. Log out and back in if an app keeps showing the old dialog.");
    }

    readonly property string statusIcon: {
        if (!Wormhole.checked || Wormhole.state === "working")
            return "sync";
        if (!Wormhole.installed)
            return "download";
        if (!Wormhole.configured)
            return "toggle_off";
        return "check_circle";
    }

    readonly property color statusColour: {
        if (!Wormhole.checked || Wormhole.state === "working" || !Wormhole.installed)
            return Colours.palette.m3onSurfaceVariant;
        if (!Wormhole.configured)
            return Colours.palette.m3primary;
        return Colours.palette.m3tertiary;
    }

    readonly property string portalServiceText: {
        if (Wormhole.portalService === "active")
            return Tr.tr("Running");
        if (Wormhole.portalService === "inactive")
            return Tr.tr("Stopped");
        return Wormhole.portalService;
    }

    spacing: Tokens.spacing.extraSmall / 2

    Component.onCompleted: Wormhole.refresh()

    // Status
    ConnectedRect {
        Layout.fillWidth: true
        first: true
        implicitHeight: statusRow.implicitHeight + Tokens.padding.large * 2

        RowLayout {
            id: statusRow

            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.large

            MaterialIcon {
                text: root.statusIcon
                color: root.statusColour
                fontStyle: Tokens.font.icon.extraLarge
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                StyledText {
                    Layout.fillWidth: true
                    text: root.headline
                    color: root.statusColour
                    font: Tokens.font.title.small
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: root.explanation
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.medium
                }
            }
        }
    }

    InfoRow {
        label: Tr.tr("Portal backend")
        subtext: "org.freedesktop.impl.portal.Desktop.wormhole"
        value: Wormhole.configured ? Tr.tr("Wormhole") : Tr.tr("Not selected")
    }

    InfoRow {
        label: Tr.tr("Portal service")
        subtext: "xdg-desktop-portal.service"
        value: Wormhole.checked ? root.portalServiceText : "…"
    }

    InfoRow {
        label: Tr.tr("Install location")
        subtext: "~/.local"
        value: Wormhole.installed ? Tr.tr("Installed") : Tr.tr("Not installed")
    }

    InfoRow {
        label: Tr.tr("Source cache")
        subtext: "~/.cache/cykler-caelestia/wormhole"
        value: Wormhole.sourceCached ? Tr.tr("Cached") : Tr.tr("Empty")
    }

    InfoRow {
        last: true
        label: Tr.tr("Created by")
        subtext: "AstraSuite/Wormhole on GitHub"
        value: "@dim-ghub"
    }

    ToggleRow {
        Layout.topMargin: Tokens.spacing.medium
        first: true
        last: true
        text: Tr.tr("Use Wormhole for desktop portals")
        subtext: Tr.tr("Write ~/.config/xdg-desktop-portal/portals.conf and restart the portal service; the previous file is kept as a backup")
        checked: Wormhole.configured
        enabled: Wormhole.installed && !Wormhole.busy
        onToggled: Wormhole.setEnabled(checked)
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.medium
        visible: Wormhole.installed || Wormhole.busy
        spacing: Tokens.spacing.small

        TextButton {
            visible: Wormhole.installed
            text: Tr.tr("Restart portals")
            type: TextButton.Tonal
            disabled: Wormhole.busy
            onClicked: Wormhole.restart()
        }

        Item {
            Layout.fillWidth: true
        }

        StyledText {
            visible: Wormhole.busy
            text: Tr.tr("Working…")
            color: Colours.palette.m3outline
            font: Tokens.font.label.medium
        }
    }

    // Output from a running or failed install, so a build error says what failed
    ConnectedRect {
        Layout.fillWidth: true
        first: true
        last: true
        visible: Wormhole.log.length > 0 && (Wormhole.state === "working" || Wormhole.errorText !== "")
        implicitHeight: visible ? logText.implicitHeight + Tokens.padding.large * 2 : 0
        color: Colours.tPalette.m3surfaceContainerHigh

        StyledText {
            id: logText

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large

            wrapMode: Text.Wrap
            text: Wormhole.log.slice(-12).join("\n")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.mono.small
        }
    }

    // Error
    ConnectedRect {
        Layout.fillWidth: true
        Layout.topMargin: Tokens.spacing.small
        first: true
        last: true
        visible: Wormhole.errorText !== ""
        implicitHeight: visible ? errorText.implicitHeight + Tokens.padding.large * 2 : 0
        color: Colours.palette.m3errorContainer

        StyledText {
            id: errorText

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large

            wrapMode: Text.Wrap
            text: Wormhole.errorText
            color: Colours.palette.m3onErrorContainer
            font: Tokens.font.label.medium
        }
    }
}
