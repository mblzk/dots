//@ pragma UseQApplication

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs
import qs.bar
import qs.services

ShellRoot {
    Variants {
        model: Quickshell.screens

        Bar {}
    }

    LazyLoader {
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
        value: Popups.open === "pwr"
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
                    pkgManager: Caps.pkgManager,
                    zone: Caps.zone,
                    lat: Caps.lat,
                    lon: Caps.lon
                },
                sampler: {
                    interval: Sampler.interval
                },
                dunst: {
                    paused: Dunst.paused,
                    waiting: Dunst.waiting
                }
            });
        }
    }
}
