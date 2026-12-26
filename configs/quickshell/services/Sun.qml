pragma Singleton

import QtQuick
import Quickshell

// Sunrise and sunset from local maths (the suncalc algorithm) and the discovered location;
// recomputed once a day, never fetched.
Singleton {
    id: root

    property date sunrise: new Date(NaN)
    property date sunset: new Date(NaN)
    // Minutes of daylight today, and the change since yesterday.
    property real dayLength: 0
    property real dayDelta: 0
    // "day" or "night" when the sun doesn't cross the horizon today (polar latitudes).
    property string polar: ""
    readonly property string lengthText: Math.floor(Math.round(dayLength) / 60) + "h " + String(Math.round(dayLength) % 60).padStart(2, "0") + "m"
    readonly property string deltaText: {
        const s = Math.round(Math.abs(dayDelta) * 60);
        return (dayDelta < 0 ? "−" : "+") + (s >= 60 ? Math.floor(s / 60) + "m " + String(s % 60).padStart(2, "0") + "s" : s + "s");
    }
    // The sun's highest point today, and its angle north of the equator in degrees.
    property real noonMinutes: 720
    property real declination: 0
    readonly property real tilt: 23.44
    readonly property bool valid: !isNaN(sunrise.getTime()) && !isNaN(sunset.getTime())
    readonly property real nowMinutes: clock.hours * 60 + clock.minutes
    readonly property bool isDay: {
        if (polar !== "")
            return polar === "day";
        if (!valid)
            return true;
        const r = minutesOf(sunrise), s = minutesOf(sunset);
        // Near the solstice at high latitudes the sunset falls after local midnight.
        return s > r ? nowMinutes > r && nowMinutes < s : nowMinutes > r || nowMinutes < s;
    }

    property string _computedFor: ""

    function minutesOf(d) {
        return d.getHours() * 60 + d.getMinutes() + d.getSeconds() / 60;
    }

    // Degrees above the horizon at a minute of the local day, for a given declination.
    function altitude(minutes, declination) {
        const rad = Math.PI / 180, phi = rad * Caps.lat, dec = rad * declination;
        const hourAngle = rad * (minutes - noonMinutes) / 4;
        return Math.asin(Math.sin(phi) * Math.sin(dec) + Math.cos(phi) * Math.cos(dec) * Math.cos(hourAngle)) / rad;
    }

    function times(date, lat, lon) {
        const rad = Math.PI / 180, dayMs = 864e5, J1970 = 2440588, J2000 = 2451545;
        const d = date.valueOf() / dayMs - 0.5 + J1970 - J2000;
        const lw = rad * -lon, phi = rad * lat;
        const n = Math.round(d - 0.0009 - lw / (2 * Math.PI));
        const ds = 0.0009 + lw / (2 * Math.PI) + n;
        const M = rad * (357.5291 + 0.98560028 * ds);
        const C = rad * (1.9148 * Math.sin(M) + 0.02 * Math.sin(2 * M) + 0.0003 * Math.sin(3 * M));
        const L = M + C + rad * 102.9372 + Math.PI;
        const dec = Math.asin(Math.sin(L) * Math.sin(rad * 23.4397));
        const transit = J2000 + ds + 0.0053 * Math.sin(M) - 0.0069 * Math.sin(2 * L);
        const w = Math.acos((Math.sin(rad * -0.833) - Math.sin(phi) * Math.sin(dec)) / (Math.cos(phi) * Math.cos(dec)));
        const setJ = J2000 + ds + w / (2 * Math.PI) + 0.0053 * Math.sin(M) - 0.0069 * Math.sin(2 * L);
        const fromJ = j => new Date((j + 0.5 - J1970) * dayMs);
        if (isNaN(w))
            return {
                polar: Math.sin(phi) * Math.sin(dec) + Math.cos(phi) * Math.cos(dec) > Math.sin(rad * -0.833) ? "day" : "night",
                noon: fromJ(transit),
                declination: dec / rad
            };
        return {
            rise: fromJ(transit - (setJ - transit)),
            set: fromJ(setJ),
            noon: fromJ(transit),
            declination: dec / rad
        };
    }

    function _update() {
        if (!Caps.hasLocation)
            return;
        const now = clock.date, key = now.toDateString() + Caps.lat + Caps.lon;
        if (key === _computedFor)
            return;
        _computedFor = key;
        // Local noon: suncalc rounds to the nearest solar day, so midnight can land on yesterday.
        const noon = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 12);
        const t = times(noon, Caps.lat, Caps.lon), y = times(new Date(noon.getTime() - 864e5), Caps.lat, Caps.lon);
        polar = t.polar ?? "";
        sunrise = t.rise ?? new Date(NaN);
        sunset = t.set ?? new Date(NaN);
        noonMinutes = minutesOf(t.noon);
        declination = t.declination;
        const len = d => d.polar ? (d.polar === "day" ? 1440 : 0) : (d.set - d.rise) / 6e4;
        dayLength = len(t);
        dayDelta = dayLength - len(y);
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
        onDateChanged: root._update()
    }

    Connections {
        target: Caps
        function onReadyChanged() {
            root._update();
        }
    }
}
