import QtQuick
import qs

// The password as a constellation: every character adds a star, joined to the last, and the
// path wanders on across the sky. Stars and lines dim as the newest one moves away from them.
Item {
    id: root

    required property real unit
    // "", "checking" or "wrong"
    property string mood: ""
    readonly property alias count: stars.count

    readonly property color ink: mood === "wrong" ? Theme.red : mood === "checking" ? Theme.orange : "#e9ecf8"
    // The sky the path keeps to, in units of a 1080 high screen.
    readonly property var sky: ({ left: 330, right: Math.max(700, width / unit - 320), top: 150, bottom: 600 })
    property point start: _start()
    readonly property point head: count > 0 ? Qt.point(stars.get(count - 1).px, stars.get(count - 1).py) : start

    function grow(length) {
        while (stars.count > length)
            stars.remove(stars.count - 1);
        while (stars.count < length)
            stars.append(_next());
    }

    function reset() {
        stars.clear();
        start = _start();
    }

    function strength(index) {
        return 0.35 + 0.65 * Math.exp(-(count - 1 - index) / 6);
    }

    function _start() {
        return Qt.point(330, 285 + 180 * Math.random());
    }

    function _next() {
        const size = 9 + 10 * Math.random();
        if (stars.count === 0)
            return { px: start.x, py: start.y, fromX: start.x, fromY: start.y, way: 1, size: size };
        const last = stars.get(stars.count - 1);
        let x = last.px + last.way * 115 * (0.7 + 0.6 * Math.random()), y = last.py + (Math.random() - 0.5) * 340, way = last.way;
        if (x < sky.left || x > sky.right) {
            way = -way;
            x = Math.max(sky.left, Math.min(sky.right, x));
        }
        y = y < sky.top ? 2 * sky.top - y : y > sky.bottom ? 2 * sky.bottom - y : y;
        return { px: x, py: y, fromX: last.px, fromY: last.py, way: way, size: size };
    }

    ListModel {
        id: stars
    }

    Repeater {
        model: stars

        delegate: Rectangle {
            id: line

            required property int index
            required property real px
            required property real py
            required property real fromX
            required property real fromY
            property real drawn: 0

            visible: index > 0 && root.mood !== "wrong"
            x: fromX * root.unit
            y: fromY * root.unit - height / 2
            width: Math.hypot(px - fromX, py - fromY) * root.unit * drawn
            height: 2 * root.unit
            transformOrigin: Item.Left
            rotation: Math.atan2(py - fromY, px - fromX) * 180 / Math.PI
            antialiasing: true
            color: root.ink
            opacity: (root.mood === "checking" ? 0.9 : 0.5) * root.strength(index)

            NumberAnimation on drawn {
                to: 1
                duration: 160
                easing.type: Easing.OutQuad
            }
            Behavior on opacity {
                NumberAnimation {
                    duration: 200
                }
            }
        }
    }

    Repeater {
        model: stars

        delegate: Rectangle {
            required property int index
            required property real px
            required property real py
            required property real size

            x: px * root.unit - width / 2
            y: py * root.unit - height / 2
            width: size * root.unit
            height: width
            radius: width / 2
            antialiasing: true
            color: root.ink
            opacity: root.strength(index)

            Behavior on opacity {
                NumberAnimation {
                    duration: 200
                }
            }
        }
    }

    // Where the next character goes from.
    Rectangle {
        visible: root.mood === ""
        x: root.head.x * root.unit - width / 2
        y: root.head.y * root.unit - height / 2
        width: 36 * root.unit
        height: width
        radius: width / 2
        antialiasing: true
        color: "transparent"
        border.width: Math.max(1, 1.5 * root.unit)
        border.color: Theme.alpha(Theme.orange, 0.55)

        Rectangle {
            anchors.centerIn: parent
            width: Math.max(12, root.count > 0 ? stars.get(root.count - 1).size : 0) * root.unit
            height: width
            radius: width / 2
            antialiasing: true
            color: Theme.orange
        }
    }
}
