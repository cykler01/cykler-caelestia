pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus

Singleton {
    id: root

    function create(parent: Item, props: var): void {
        nexusComp.createObject(parent ?? dummy, props);
    }

    QtObject {
        id: dummy
    }

    Component {
        id: nexusComp

        FloatingWindow {
            id: win

            // Key of the settings page to open on (see PageRegistry), e.g. "updates"; empty for the default page
            property string startPage
            // NOTE(fork): sub-pages to open on that page, as indices into its stack the way a
            // settings search result's path is, e.g. [26] for Panels > Right-click menu
            property list<int> startSubPages

            // NOTE(fork): a window sits over other windows rather than the wallpaper, and in light mode
            // the usually darker apps behind it came through as smudges, so it is close to solid there
            color: Colours.light && Colours.transparency.enabled ? Qt.alpha(Colours.palette.m3surface, Math.max(Colours.transparency.base, 0.94)) : Colours.tPalette.m3surface
            surfaceFormat.opaque: false

            onVisibleChanged: {
                if (!visible)
                    destroy();
            }

            implicitWidth: nexus.implicitWidth
            implicitHeight: nexus.implicitHeight

            minimumSize.width: contentItem.Tokens.sizes.nexus.minWidth
            minimumSize.height: contentItem.Tokens.sizes.nexus.minHeight

            contentItem.Config.screen: screen.name
            contentItem.Tokens.screen: screen.name

            title: Tr.tr("Nexus — %1").arg(PageRegistry.pages[nexus.nState.currentPageIdx].label)

            Component.onCompleted: {
                if (startPage)
                    nexus.nState.currentPageIdx = Math.max(0, PageRegistry.indexOfKey(startPage));
                // The page may already be built by now, so it is rebuilt to take the sub-pages in,
                // the way a settings search result on the open page is
                if (startSubPages.length > 0) {
                    nexus.nState.subPageIdxStack = [...startSubPages];
                    nexus.nState.reloadPage();
                }
            }

            Nexus {
                id: nexus

                anchors.fill: parent
                nState.screen: win.screen
                nState.isWindow: true
                onClose: win.destroy()
            }

            Behavior on color {
                CAnim {}
            }
        }
    }
}
