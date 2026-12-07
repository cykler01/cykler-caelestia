pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.I18n
import qs.modules.nexus.common

// The Wi-Fi networks in reach as a map round this computer (common/NearbyMap.qml). Bluetooth has
// the same map, showing its own devices (bluetooth/BtNearbyMapPage.qml)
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
            mode: "wifi"
            networkDetailsPage: 3
        }
    }
}
