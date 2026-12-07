pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.I18n
import qs.modules.nexus.common

// The Bluetooth devices in reach as a map round this computer (common/NearbyMap.qml), the same
// map the network page opens, showing Bluetooth only
PageBase {
    id: root

    title: Tr.tr("Nearby")
    isSubPage: true

    Item {
        width: root.width
        implicitHeight: Math.max(420, root.flickable.height - root.flickable.topMargin - root.flickable.bottomMargin)

        NearbyMap {
            anchors.fill: parent
            nState: root.nState
            mode: "bluetooth"
            deviceDetailsPage: 1
        }
    }
}
