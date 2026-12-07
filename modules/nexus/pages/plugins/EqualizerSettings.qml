import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus.common

// NOTE(fork): the system-wide equalizer plugin's details, moved here from the Audio page. The bands
// themselves are tuned in the dashboard's media tab; all this has to say is whether PipeWire is
// actually running the filter chain, since installing it before that does nothing audible
ConnectedRect {
    Layout.fillWidth: true
    first: true
    last: true
    implicitHeight: row.implicitHeight + Tokens.padding.large * 2

    RowLayout {
        id: row

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        MaterialIcon {
            text: Equalizer.available ? "check_circle" : "error"
            color: Equalizer.available ? Colours.palette.m3primary : Colours.palette.m3error
        }

        StyledText {
            Layout.fillWidth: true
            text: Equalizer.available ? Tr.tr("Running. Tune the bands and pick a preset in the dashboard's media tab.") : Tr.tr("PipeWire hasn't loaded the filter chain yet — copy assets/pipewire/caelestia-eq.conf to ~/.config/pipewire/pipewire.conf.d and restart PipeWire.")
            color: Equalizer.available ? Colours.palette.m3onSurfaceVariant : Colours.palette.m3error
            font: Tokens.font.body.small
            wrapMode: Text.Wrap
        }
    }
}
