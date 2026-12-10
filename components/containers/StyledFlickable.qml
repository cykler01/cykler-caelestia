import QtQuick
import qs.components

Flickable {
    id: root

    // Whether the wheel/trackpad scroller is driving the content right now,
    // the equivalent of `moving` for a drag or a flick
    readonly property alias wheelScrolling: scroller.active

    maximumFlickVelocity: 3000

    rebound: Transition {
        // Only when the content really was pulled past an edge, so a rebound that Qt starts for
        // anything else does not move it
        enabled: Math.abs(root.verticalOvershoot) >= 0.5 || Math.abs(root.horizontalOvershoot) >= 0.5

        onRunningChanged: {
            if (running)
                return;

            // Nudging the content a pixel and back makes the views lay out again. Flicking one way
            // and the other here used to loop at the end of a list and swallow the click that
            // stopped the scroll
            const x = root.contentX;
            const y = root.contentY;
            root.contentX = x + 1;
            root.contentY = y + 1;
            root.contentX = x;
            root.contentY = y;
        }

        Anim {
            properties: "x,y"
        }
    }

    WheelScroller {
        id: scroller

        flickable: root
    }
}
