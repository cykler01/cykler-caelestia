import QtQuick
import Quickshell
import Caelestia.Config
import qs.services

// NOTE(fork): one mirror window per screen, so it can open on the screen the menu was used on; only
// the one it was opened on is drawn. The camera is only on while that window is shown, so the light
// goes out when it closes (see services/Webcam.qml)
Variants {
    id: root

    model: GlobalConfig.plugins.webcam.enabled ? Screens.screens : []

    WebcamWindow {
        required property ShellScreen modelData

        screen: modelData
    }
}
