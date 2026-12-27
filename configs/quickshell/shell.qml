//@ pragma UseQApplication

import Quickshell
import Quickshell.Io
import qs
import qs.services

// The base desktop: a plain bar and what a session cannot do without. The looks of a style
// go into styles/<name>/quickshell, which shares services/ with this one.
ShellRoot {
    Variants {
        id: bars
        model: Quickshell.screens

        Bar {
            onPowerClicked: power.toggle()
        }
    }

    Variants {
        model: Quickshell.screens

        NoticeCards {}
    }

    PasswordPrompt {}

    PowerMenu {
        id: power
        bars: bars.instances
    }

    Launcher {
        id: launcher
    }

    // Called by the keys in configs/hypr/hyprland.lua, so every style's shell has these.
    IpcHandler {
        target: "bar"

        function power(): void {
            power.toggle();
        }

        function launcher(): void {
            launcher.toggle();
        }

        function level(name: string, percent: int): void {
            Level.show(name, percent);
        }
    }
}
