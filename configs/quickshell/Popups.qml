pragma Singleton

import QtQuick
import Quickshell

// At most one bar popup is open at a time; "" means none.
Singleton {
    property string open: ""

    function toggle(name) {
        open = open === name ? "" : name;
    }
}
