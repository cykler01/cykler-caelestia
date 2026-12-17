pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.nexus.common

// NOTE(fork): exports and imports the shell config folder. See services/ConfigTransfer.qml
// and scripts/caelestia-config.py.
PageBase {
    id: root

    property string pendingImport: ""

    title: Tr.tr("Configs")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Export")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("Save the shell config folder (%1) as a .tar.gz archive. Copy it to another computer or share it online. API key files are left out.").arg(Paths.shortenHome(ConfigTransfer.configPath))
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        RowButton {
            first: true
            last: true
            icon: "download"
            // SEARCH: backup archive share copy save
            text: Tr.tr("Export configuration")
            subtext: Tr.tr("Choose a folder for the .tar.gz archive")
            trailingIcon: "chevron_right"
            disabled: ConfigTransfer.busy
            onClicked: exportDialog.open()
        }

        FileDialog {
            id: exportDialog

            title: Tr.tr("Choose where to save the archive")
            folderMode: true
            onAccepted: path => ConfigTransfer.exportTo(path)
        }

        SectionHeader {
            text: Tr.tr("Import")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.bottomMargin: Tokens.spacing.small
            text: Tr.tr("Replace your shell config with an archive from another computer or another person. Your current config is backed up first.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        RowButton {
            first: true
            last: true
            icon: "upload"
            // SEARCH: restore backup archive load apply
            text: Tr.tr("Import configuration")
            subtext: Tr.tr("Choose a .tar.gz config archive")
            trailingIcon: "chevron_right"
            disabled: ConfigTransfer.busy
            onClicked: importDialog.open()
        }

        FileDialog {
            id: importDialog

            title: Tr.tr("Choose a config archive")
            filterLabel: Tr.tr("Config archives")
            filters: ["gz", "tgz"]
            onAccepted: path => {
                root.pendingImport = path;
                ConfigTransfer.reset();
            }
        }

        // Confirmation before replacing the current config
        ConnectedRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            first: true
            last: true
            visible: root.pendingImport !== "" && !ConfigTransfer.busy
            implicitHeight: visible ? importConfirm.implicitHeight + Tokens.padding.large * 2 : 0
            color: Colours.palette.m3errorContainer

            ColumnLayout {
                id: importConfirm

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.medium

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Import %1?").arg(Paths.shortenHome(root.pendingImport))
                    color: Colours.palette.m3onErrorContainer
                    font: Tokens.font.title.small
                    elide: Text.ElideMiddle
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: Tr.tr("This replaces your current shell config. Your current config is backed up first, and your local API key files are kept.")
                    color: Colours.palette.m3onErrorContainer
                    font: Tokens.font.label.medium
                }

                RowLayout {
                    spacing: Tokens.spacing.small

                    TextButton {
                        text: Tr.trCtx("Import", "button")
                        type: TextButton.Filled
                        onClicked: {
                            const path = root.pendingImport;
                            root.pendingImport = "";
                            ConfigTransfer.importFrom(path);
                        }
                    }

                    TextButton {
                        text: Tr.tr("Cancel")
                        type: TextButton.Text
                        onClicked: root.pendingImport = ""
                    }
                }
            }
        }

        // Progress, result or error
        ConnectedRect {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.small
            first: true
            last: true
            visible: ConfigTransfer.state !== "idle" && root.pendingImport === ""
            implicitHeight: visible ? statusColumn.implicitHeight + Tokens.padding.large * 2 : 0
            color: ConfigTransfer.state === "error" ? Colours.palette.m3errorContainer : Colours.tPalette.m3surfaceContainerHigh

            ColumnLayout {
                id: statusColumn

                anchors.fill: parent
                anchors.margins: Tokens.padding.large
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (ConfigTransfer.state === "exporting")
                            return Tr.tr("Exporting configuration…");
                        if (ConfigTransfer.state === "importing")
                            return Tr.tr("Importing configuration…");
                        if (ConfigTransfer.state === "error")
                            return Tr.tr("Config transfer failed");
                        if (ConfigTransfer.state === "done" && ConfigTransfer.lastExport !== "")
                            return Tr.tr("Configuration exported");
                        if (ConfigTransfer.state === "done" && ConfigTransfer.lastImport !== "")
                            return Tr.tr("Configuration imported");
                        return "";
                    }
                    color: ConfigTransfer.state === "error" ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSurface
                    font: Tokens.font.title.small
                }

                StyledText {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: text !== ""
                    text: {
                        if (ConfigTransfer.state === "error")
                            return ConfigTransfer.errorText;
                        if (ConfigTransfer.state === "exporting")
                            return Tr.tr("Writing a .tar.gz archive of %1.").arg(Paths.shortenHome(ConfigTransfer.configPath));
                        if (ConfigTransfer.state === "importing")
                            return Tr.tr("Saving your current settings and unpacking the archive.");
                        if (ConfigTransfer.state === "done" && ConfigTransfer.lastExport !== "")
                            return Paths.shortenHome(ConfigTransfer.lastExport);
                        if (ConfigTransfer.state === "done" && ConfigTransfer.lastImport !== "")
                            return ConfigTransfer.lastBackup !== "" ? Tr.tr("Restart the shell to load it. Your previous config is backed up at %1.").arg(Paths.shortenHome(ConfigTransfer.lastBackup)) : Tr.tr("Restart the shell to load it.");
                        return "";
                    }
                    color: ConfigTransfer.state === "error" ? Colours.palette.m3onErrorContainer : Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                }

                TextButton {
                    visible: ConfigTransfer.state === "done" && ConfigTransfer.lastImport !== "" && !ConfigTransfer.busy
                    text: Tr.tr("Restart shell")
                    type: TextButton.Filled
                    onClicked: ShellUpdater.restartAndReopen("configs")
                }
            }
        }
    }
}
