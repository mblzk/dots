import QtQuick

// A fixed-length history with a timestamp per sample. `average()` folds what was added
// since the last call, which is how short samples become long-history points.
QtObject {
    property int length: 90
    property var values: []
    property var times: []
    readonly property real last: values.length ? values[values.length - 1] : 0

    property real _sum: 0
    property int _n: 0

    function push(v) {
        times = times.concat([Date.now()]).slice(-length);
        values = values.concat([v]).slice(-length);
    }

    function accumulate(v) {
        _sum += v;
        _n++;
    }

    function pushAverage() {
        if (_n === 0)
            return;
        push(_sum / _n);
        _sum = 0;
        _n = 0;
    }
}
