pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
import qs.components
import qs.components.controls
import qs.components.filedialog
import qs.services
import qs.utils
import qs.modules.background

// --- Photo: a picture from a folder, one at a time ---
WidgetCard {
    id: photo

    // NOTE(fork): this card's own saved settings, for its chosen photos and how often it moves on
    readonly property var entryCfg: photo.gridHost ? photo.gridHost.widgetConfig.entries.at(photo.entryIndex) : null
    // The photos picked for this card by hand; none means the whole folder
    readonly property list<string> chosen: photo.entryCfg?.photos ?? []
    // The ones picked by hand where there are any, with the folder's details for those in it (the
    // framed style shows the date); one from elsewhere gets its name and no date
    readonly property var files: photo.chosen.length === 0 ? images.entries : photo.chosen.map(p => {
        const known = images.entries.find(f => f.path === p);
        return known ?? {
            path: p,
            baseName: p.split("/").pop().replace(/\.[^.]+$/, ""),
            lastModified: null
        };
    })
    readonly property int interval: photo.entryCfg?.photoInterval ?? 0
    readonly property bool isChosen: photo.chosen.includes(photo.current)
    // The photo showing, by path, so the card can find its place in the folder again after a rescan
    property string current

    readonly property int position: photo.files.findIndex(f => f.path === photo.current)

    // The print and the shape (PhotoFramed.qml, PhotoShaped.qml) are the picture and nothing else, so they
    // go without the header
    readonly property string style: ["framed", "shaped"].includes(photo.variant) ? photo.variant : ""

    function pick(): void {
        if (photo.files.length === 0) {
            photo.current = "";
            return;
        }

        photo.current = photo.files[Math.floor(Math.random() * photo.files.length)].path;
    }

    function step(delta: int): void {
        const n = photo.files.length;
        if (n === 0)
            return;

        // Stepping from a photo that has since left the folder starts again from the top
        const i = photo.position < 0 ? 0 : photo.position;
        photo.current = photo.files[(i + delta + n) % n].path;
    }

    function setChosen(list: var): void {
        if (photo.entryCfg)
            photo.entryCfg.photos = list;
    }

    // Shows the one showing now and nothing else
    function onlyThis(): void {
        if (photo.current !== "")
            photo.setChosen([photo.current]);
    }

    // Adds the one showing to the card's own photos, or takes it out of them
    function toggleThis(): void {
        if (photo.current === "")
            return;
        if (photo.isChosen)
            photo.setChosen(photo.chosen.filter(p => p !== photo.current));
        else
            photo.setChosen([...photo.chosen, photo.current]);
    }

    function addPhoto(path: string): void {
        if (path && !photo.chosen.includes(path)) {
            photo.setChosen([...photo.chosen, path]);
            photo.current = path;
        }
    }

    readonly property list<int> intervals: [0, 1, 5, 15, 60]

    function cycleInterval(): void {
        if (!photo.entryCfg)
            return;
        const i = photo.intervals.indexOf(photo.interval);
        photo.entryCfg.photoInterval = photo.intervals[(i + 1) % photo.intervals.length];
    }

    title: photo.style === "" ? Tr.tr("Pictures") : ""
    icon: photo.style === "" ? "photo" : ""

    // A random photo to start with, and another whenever the one showing is no longer there
    Component.onCompleted: photo.pick()
    onFilesChanged: {
        if (photo.position < 0)
            photo.pick();
    }

    FileSystemModel {
        id: images

        path: GlobalConfig.background.desktopWidgets.photoDir
        recursive: true
        watchChanges: true
        filter: FileSystemModel.Images
    }

    // The photo area. The picture is scaled to fit and centred, its own corners rounded, and the
    // space around it left unpainted so the card's plate, tint and wallpaper blur show through
    // exactly as they do beside the header
    Item {
        id: frame

        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumHeight: 100
        visible: photo.style === ""

        // How much the picture has to shrink to fit the area, so the rounded frame can be cut to
        // the picture rather than to the area
        readonly property real fit: pic.sourceSize.width > 0 && pic.sourceSize.height > 0 ? Math.min(width / pic.sourceSize.width, height / pic.sourceSize.height) : 0

        ClipRect {
            anchors.centerIn: parent
            width: Math.round(pic.sourceSize.width * frame.fit)
            height: Math.round(pic.sourceSize.height * frame.fit)
            radius: Tokens.rounding.large

            Image {
                id: pic

                anchors.fill: parent
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                source: photo.current !== "" ? Paths.absolutePath(photo.current) : ""
            }

            // Text buttons carry no plate, so nothing frames the arrows against the picture
            IconButton {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.spacing.small
                visible: photo.files.length > 1
                icon: "chevron_left"
                type: IconButton.Text
                inactiveOnColour: Colours.palette.m3onSurface
                onClicked: photo.step(-1)
            }

            IconButton {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: Tokens.spacing.small
                visible: photo.files.length > 1
                icon: "chevron_right"
                type: IconButton.Text
                inactiveOnColour: Colours.palette.m3onSurface
                onClicked: photo.step(1)
            }
        }

        StyledText {
            anchors.centerIn: parent
            width: parent.width - Tokens.padding.medium * 2
            visible: photo.files.length === 0
            horizontalAlignment: Text.AlignHCenter
            text: Tr.tr("No photos in the folder")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.medium
            wrapMode: Text.Wrap
        }
    }

    Loader {
        Layout.fillWidth: true
        Layout.fillHeight: true
        active: photo.style !== ""
        visible: active

        sourceComponent: photo.style === "framed" ? framedStyle : shapedStyle
    }

    Component {
        id: framedStyle

        PhotoFramed {
            entry: photo.position >= 0 ? photo.files[photo.position] : null
            count: photo.files.length
            onStep: delta => photo.step(delta)
        }
    }

    Component {
        id: shapedStyle

        PhotoShaped {
            entry: photo.position >= 0 ? photo.files[photo.position] : null
            count: photo.files.length
            onStep: delta => photo.step(delta)
        }
    }

    // Moves on by itself every few minutes, if the card is told to
    Timer {
        interval: Math.max(1, photo.interval) * 60000
        running: photo.interval > 0 && photo.files.length > 1 && !photo.preview
        repeat: true
        onTriggered: photo.step(1)
    }

    FileDialog {
        id: photoDialog

        title: Tr.tr("Add a photo")
        filterLabel: Tr.tr("Image files")
        filters: Images.validImageExtensions
        cwd: (GlobalConfig.background.desktopWidgets.photoDir || "").split("/")
        onAccepted: path => photo.addPhoto(path)
    }

    // NOTE(fork): which photos the card shows and how often it moves on, from a small button in the
    // corner that comes up while the pointer is over the card. Laid over the whole card, whichever
    // of its styles is showing, rather than built into each of them
    Item {
        id: options

        property bool open

        parent: photo
        anchors.fill: parent
        z: 10
        visible: !photo.preview && !(photo.gridHost?.editMode ?? false)

        HoverHandler {
            id: cardHover
        }

        onVisibleChanged: if (!visible)
            open = false

        IconButton {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Tokens.spacing.small
            z: 2
            visible: opacity > 0
            opacity: cardHover.hovered || options.open ? 1 : 0
            icon: options.open ? "close" : "tune"
            type: IconButton.Tonal
            font: Tokens.font.icon.small
            onClicked: options.open = !options.open

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }
        }

        StyledRect {
            anchors.fill: parent
            visible: opacity > 0
            opacity: options.open ? 1 : 0
            radius: Tokens.rounding.large
            color: Qt.alpha(Colours.palette.m3surfaceContainer, 0.94)

            Behavior on opacity {
                Anim {
                    type: Anim.FastEffects
                }
            }

            // Takes the presses meant for what is behind it while it is up
            MouseArea {
                anchors.fill: parent
            }

            ColumnLayout {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.margins: Tokens.padding.medium
                spacing: Tokens.spacing.extraSmall

                StyledText {
                    Layout.fillWidth: true
                    Layout.bottomMargin: Tokens.spacing.extraSmall
                    text: photo.chosen.length === 0 ? Tr.tr("Showing the whole folder") : photo.chosen.length === 1 ? Tr.tr("Showing one photo") : Tr.tr("Showing %1 chosen photos").arg(photo.chosen.length)
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.label.medium
                    elide: Text.ElideRight
                }

                IconTextButton {
                    Layout.fillWidth: true
                    visible: photo.current !== "" && !(photo.chosen.length === 1 && photo.isChosen)
                    icon: "push_pin"
                    text: Tr.tr("Only this photo")
                    type: IconTextButton.Tonal
                    onClicked: {
                        photo.onlyThis();
                        options.open = false;
                    }
                }

                IconTextButton {
                    Layout.fillWidth: true
                    visible: photo.current !== ""
                    icon: photo.isChosen ? "remove" : "add"
                    text: photo.isChosen ? Tr.tr("Remove this one") : Tr.tr("Add this one")
                    type: IconTextButton.Tonal
                    onClicked: photo.toggleThis()
                }

                IconTextButton {
                    Layout.fillWidth: true
                    icon: "add_photo_alternate"
                    text: Tr.tr("Add a photo…")
                    type: IconTextButton.Tonal
                    onClicked: photoDialog.open()
                }

                IconTextButton {
                    Layout.fillWidth: true
                    visible: photo.chosen.length > 0
                    icon: "folder"
                    text: Tr.tr("Use the whole folder")
                    type: IconTextButton.Tonal
                    onClicked: photo.setChosen([])
                }

                IconTextButton {
                    Layout.fillWidth: true
                    icon: "timer"
                    text: photo.interval === 0 ? Tr.tr("Change: off") : photo.interval < 60 ? Tr.tr("Change every %1 min").arg(photo.interval) : Tr.tr("Change every hour")
                    type: IconTextButton.Tonal
                    onClicked: photo.cycleInterval()
                }
            }
        }
    }
}
