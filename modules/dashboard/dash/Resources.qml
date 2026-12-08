import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.Services
import qs.components
import qs.components.controls
import qs.services

// NOTE(fork): the gauges follow the tile's shape: one above the other in a tall tile, side by
// side in a wide one, each as large as that leaves room for. They used to be a column whatever the
// tile, so stretching it sideways only left empty space either side of three small rings
Item {
    id: root

    readonly property int count: Config.dashboard.performance.showStorage ? 3 : 2
    // Less room round the edge, and between the gauges, in a small tile, so a strip a row tall still
    // has gauges worth the name
    readonly property real margin: Math.min(Tokens.padding.large, Math.min(root.width, root.height) * 0.12)
    readonly property real gap: Math.min(Tokens.spacing.medium, Math.min(root.width, root.height) * 0.1)
    readonly property real innerW: Math.max(0, root.width - root.margin * 2)
    readonly property real innerH: Math.max(0, root.height - root.margin * 2)
    readonly property bool wide: root.width > root.height * 1.2
    readonly property real size: Math.max(0, root.wide ? Math.min(root.innerH, (root.innerW - root.gap * (root.count - 1)) / root.count) : Math.min(root.innerW, (root.innerH - root.gap * (root.count - 1)) / root.count))

    anchors.fill: parent
    implicitWidth: root.size + root.margin * 2

    ServiceRef {
        service: Cpu
    }

    ServiceRef {
        service: Memory
    }

    ServiceRef {
        service: Storage
    }

    Grid {
        id: layout

        anchors.centerIn: parent
        columns: root.wide ? root.count : 1
        spacing: root.gap

        Resource {
            icon: "memory"
            value: Cpu.percentage
        }

        Resource {
            icon: "memory_alt"
            value: Memory.percentage
            fgColour: Colours.palette.m3tertiary
        }

        Resource {
            visible: Config.dashboard.performance.showStorage
            icon: "hard_disk"
            value: Storage.percentage
            fgColour: Colours.palette.m3secondary
        }
    }

    component Resource: CircularProgress {
        id: res

        required property string icon

        width: root.size
        height: root.size
        implicitSize: root.size
        // Thinner on a small gauge, so the ring doesn't swallow it
        strokeWidth: Math.max(3, Math.min(Tokens.sizes.dashboard.resourceProgressThickness, root.size * 0.07))

        Behavior on clampedVal {
            Anim {}
        }

        MaterialIcon {
            anchors.centerIn: parent
            text: res.icon
            font: Tokens.font.icon.large
            scale: Math.min(1, root.size / 64)
            color: res.fgColour
        }
    }
}
