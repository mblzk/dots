//@ pragma UseQApplication

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs
import qs.bar
import qs.observatory
import qs.polkit
import qs.devices
import qs.services

ShellRoot {
    id: root

    readonly property bool observatoryShown: Hyprland.monitors.values.some(m => m.activeWorkspace && m.activeWorkspace.toplevels.values.length === 0)

    Variants {
        model: Quickshell.screens

        Bar {}
    }

    Variants {
        model: Quickshell.screens

        Observatory {}
    }

    PolkitPrompt {}

    DeviceManager {}

    Launcher {
        id: launcher
    }

    LazyLoader {
        id: power
        active: Quickshell.screens.length > 0

        PowerWidget {
            screen: Quickshell.screens[0]
        }
    }

    // On-demand sampling: each runs only while the panel that shows it is open.
    Binding {
        target: Processes
        property: "active"
        value: Popups.open === "cpu"
    }
    Binding {
        target: Processes
        property: "appsActive"
        value: Popups.open === "mem"
    }
    Binding {
        target: Net
        property: "detailed"
        value: Popups.open === "net"
    }
    Binding {
        target: BatteryHistory
        property: "active"
        value: Battery.available && (Popups.open === "pwr" || root.observatoryShown)
    }
    Binding {
        target: Journal
        property: "active"
        value: root.observatoryShown
    }

    Binding {
        target: Notices
        property: "listOpen"
        value: Popups.open === "notices"
    }

    IpcHandler {
        target: "bar"

        function focusedScreen(): string {
            return Hyprland.focusedMonitor?.name ?? Quickshell.screens[0]?.name ?? "";
        }

        function toggleCpu(): void {
            Popups.toggle("cpu", focusedScreen());
        }

        function toggleCalendar(): void {
            Popups.toggle("calendar", focusedScreen());
        }

        function toggle(name: string): void {
            Popups.toggle(name, focusedScreen());
        }

        function power(): void {
            power.item?.toggle();
        }

        function launcher(): void {
            launcher.toggle();
        }

        function devices(): void {
            Devices.toggle();
        }

        function level(name: string, percent: int): void {
            Level.show(name, percent);
        }

        function state(): string {
            return JSON.stringify({
                cpu: {
                    usage: Cpu.usage,
                    temp: Cpu.temp,
                    avgMhz: Cpu.avgMhz,
                    cores: Cpu.coreUsage.length,
                    history: Cpu.history.values.length,
                    longHistory: Cpu.longHistory.values.length
                },
                memory: {
                    used: Memory.used,
                    total: Memory.total,
                    swapUsed: Memory.swapUsed,
                    swapTotal: Memory.swapTotal
                },
                net: {
                    iface: Net.iface,
                    up: Net.up,
                    down: Net.down,
                    ssid: Net.ssid,
                    signal: Net.signal
                },
                battery: {
                    available: Battery.available,
                    percent: Battery.percent,
                    charging: Battery.charging,
                    discharging: Battery.discharging,
                    watts: Battery.watts,
                    secondsLeft: Battery.secondsLeft
                },
                caps: {
                    ready: Caps.ready,
                    cpuModel: Caps.cpuModel,
                    threads: Caps.threads,
                    batteries: Caps.batteries,
                    interfaces: Caps.interfaces,
                    radios: Caps.radios,
                    tempPath: Caps.tempPath,
                    zone: Caps.zone,
                    lat: Caps.lat,
                    lon: Caps.lon
                },
                sampler: {
                    interval: Sampler.interval
                },
                notices: {
                    paused: Notices.paused,
                    waiting: Notices.waiting,
                    live: Notices.live.length,
                    past: Notices.past.length
                }
            });
        }
    }
}
