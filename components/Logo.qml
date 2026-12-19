import QtQuick

// the shell's mark, taken from the shell's assets so the installer and every
// other caller show the same artwork
Item {
    id: root

    readonly property real designWidth: 128
    readonly property real designHeight: 128

    implicitWidth: designWidth
    implicitHeight: designHeight

    Image {
        anchors.fill: parent
        source: Qt.resolvedUrl("../assets/logo.png")
        sourceSize: Qt.size(Math.max(64, Math.round(root.width * 2)), Math.max(64, Math.round(root.height * 2)))
        fillMode: Image.PreserveAspectFit
        asynchronous: true
        smooth: true
        mipmap: true
    }
}
