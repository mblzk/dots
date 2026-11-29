import QtQuick
import qs

Text {
    property bool icon: false

    color: Theme.gray
    font.family: Theme.font
    font.pixelSize: icon ? Theme.iconSize : Theme.fontSize
    textFormat: Text.PlainText
    verticalAlignment: Text.AlignVCenter
}
