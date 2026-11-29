import QtQuick
import qs
import qs.services

// The bar's bottom hairline doubles as a 24-hour day line: the lit span runs from sunrise
// to sunset and a dot marks the current time.
Item {
    id: root

    readonly property real _rise: Sun.valid ? Sun.minutesOf(Sun.sunrise) : 0
    readonly property real _set: Sun.valid ? Sun.minutesOf(Sun.sunset) : 0

    function _x(minutes) {
        return Math.round(minutes / 1440 * width);
    }

    height: 1

    Rectangle {
        width: parent.width
        height: 1
        color: Theme.g07
    }

    component DaySpan: Rectangle {
        height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop {
                position: 0
                color: Theme.alpha(Theme.orange, 0.2)
            }
            GradientStop {
                position: 0.5
                color: Theme.alpha(Theme.orange, 0.6)
            }
            GradientStop {
                position: 1
                color: Theme.alpha(Theme.orange, 0.2)
            }
        }
    }

    // The lit span; split in two when the sunset falls after midnight, whole on polar days.
    DaySpan {
        visible: Sun.polar === "day" || (Sun.valid && root._set > root._rise)
        x: Sun.polar === "day" ? 0 : root._x(root._rise)
        width: Sun.polar === "day" ? root.width : root._x(root._set) - x
    }
    DaySpan {
        visible: Sun.valid && root._set < root._rise
        x: root._x(root._rise)
        width: root.width - x
    }
    DaySpan {
        visible: Sun.valid && root._set < root._rise
        width: root._x(root._set)
    }

    Repeater {
        model: 23

        delegate: Rectangle {
            required property int index
            x: root._x((index + 1) * 60)
            y: -1
            width: 1
            height: 2
            color: Theme.g12
        }
    }

    Repeater {
        model: Sun.valid ? [root._rise, root._set] : []

        delegate: Rectangle {
            required property real modelData
            x: root._x(modelData)
            y: -3
            width: 1
            height: 4
            color: Theme.alpha(Theme.orange, 0.6)
        }
    }

    Rectangle {
        x: root._x(Sun.nowMinutes) - 2
        y: -4
        width: 5
        height: 5
        radius: 2.5
        color: Sun.isDay ? Theme.orange : "#9fb4e0"
    }
}
