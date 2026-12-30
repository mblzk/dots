-- Personal Hyprland configuration (Lua)
-- Ported from the legacy hyprland.conf for Hyprland 0.57+.
-- Docs: https://wiki.hypr.land/configuring/

------------------
---- MONITORS ----
------------------

-- TODO: multiple displays / hiDPI autodetection
hl.monitor({
    output   = "eDP-1",
    mode     = "3840x2160",
    position = "auto",
    scale    = 2,
})

---------------------
---- MY PROGRAMS ----
---------------------

local terminal = "kitty"
local menu     = "qs ipc call bar launcher"

------------------
---- AUTOSTART ----
------------------

hl.on("hyprland.start", function()
    hl.exec_cmd("easyeffects --gapplication-service")
    hl.exec_cmd("hyprpaper")
    hl.exec_cmd("nm-applet")

    -- Lock before suspend. No idle timeouts: no autolock, no autosuspend.
    -- -f: swayidle holds up the suspend until swaylock returns, which is once the screen is
    -- locked with it, but only on unlocking without it.
    hl.exec_cmd([[swayidle -w before-sleep 'swaylock -f -C ~/.config/swaylock/swaylock.conf']])

    -- Bar, notifications and the session's polkit agent (~/.config/quickshell/shell.qml).
    -- Runs as a user service so a crash restarts it. Exactly one of the two: a plain qs
    -- after a failed start raced the service into a second bar.
    hl.exec_cmd([[sh -c 'if systemctl --user cat quickshell.service >/dev/null 2>&1; then systemctl --user start quickshell.service; else exec qs -n; fi']])
end)

------------------------------
---- ENVIRONMENT VARIABLES ----
------------------------------

hl.env("XCURSOR_SIZE", "28")
hl.env("HYPRCURSOR_SIZE", "28")

-----------------------
---- LOOK AND FEEL ----
-----------------------

hl.config({
    general = {
        gaps_in     = 4,
        gaps_out    = 9,
        border_size = 2,

        col = {
            active_border   = "rgba(fca311ff)",
            inactive_border = "rgba(14213dff)",
        },

        layout = "dwindle",
    },

    decoration = {
        rounding = 12,

        blur = {
            enabled = false,
        },

        shadow = {
            enabled = false,
        },

        dim_inactive = true,
        dim_strength = 0.28,
    },

    animations = {
        enabled = true,
    },

    dwindle = {
        preserve_split = true,
        force_split    = 2, -- new windows go right (or below), wherever the cursor is
    },

    master = {
        new_status = "slave",
    },

    misc = {
        disable_hyprland_logo   = true,
        force_default_wallpaper = 0,
    },

    render = {
        new_render_scheduling = true,
    },
})

hl.curve("myBezier", { type = "bezier", points = { {0.05, 0.9}, {0.1, 1.05} } })

hl.animation({ leaf = "windows",     enabled = true, speed = 7,  bezier = "myBezier" })
hl.animation({ leaf = "windowsOut",  enabled = true, speed = 7,  bezier = "default", style = "popin 80%" })
hl.animation({ leaf = "border",      enabled = true, speed = 10, bezier = "default" })
hl.animation({ leaf = "borderangle", enabled = true, speed = 8,  bezier = "default" })
hl.animation({ leaf = "fade",        enabled = true, speed = 7,  bezier = "default" })
hl.animation({ leaf = "workspaces",  enabled = true, speed = 6,  bezier = "default" })

---------------
---- INPUT ----
---------------

hl.config({
    input = {
        kb_layout  = "pl",
        kb_variant = "",
        kb_model   = "pc105",
        kb_options = "",
        kb_rules   = "",

        follow_mouse = 1,
        sensitivity  = 0,

        touchpad = {
            natural_scroll = true,
            scroll_factor  = 0.5,
        },
    },
})

hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})

-------------------
---- KEYBINDS ----
-------------------

local mainMod = "SUPER"

hl.bind(mainMod .. " + T", hl.dsp.exec_cmd(terminal),    { description = "Terminal" })
hl.bind(mainMod .. " + F", hl.dsp.exec_cmd(menu),        { description = "Application launcher" })
hl.bind(mainMod .. " + C", hl.dsp.window.close(),        { description = "Close active window" })
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("qs ipc call bar power"), { description = "Power menu" })
hl.bind(mainMod .. " + V", hl.dsp.window.float(),        { description = "Toggle floating" })
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo(),       { description = "Toggle pseudo-tiling" })
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"), { description = "Toggle split direction (dwindle)" })

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))

-- Switch workspaces, and move the active window with SHIFT
for i = 1, 10 do
    local key = i % 10 -- 10 maps to key 0
    hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
    hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Scroll through workspaces with mainMod + scroll
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Screen lock and lid closure
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("swaylock -C ~/.config/swaylock/swaylock.conf"), { description = "Lock screen" })
hl.bind("switch:on:Lid Switch", hl.dsp.exec_cmd("swaylock -C ~/.config/swaylock/swaylock.conf"), { locked = true })

-- Screenshots (grim + slurp + wl-copy)
hl.bind("Print",               hl.dsp.exec_cmd("~/.config/hypr/scripts/screenshot.sh region"), { description = "Screenshot region" })
hl.bind(mainMod .. " + Print", hl.dsp.exec_cmd("~/.config/hypr/scripts/screenshot.sh full"),   { description = "Screenshot full screen" })

-- Brightness control, shown by the bar
-- -n5 stops just above off; -m prints "device,class,value,percent,max".
local function brightness(change)
    return hl.dsp.exec_cmd("level=$(brightnessctl -m -c backlight -n5 set " .. change .. " | cut -d, -f4); "
        .. "qs ipc call bar level Brightness ${level%\\%}")
end
hl.bind("XF86MonBrightnessDown", brightness("5%-"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp",   brightness("+5%"), { locked = true, repeating = true })

-- Volume control
local show_volume = [[qs ipc call bar level Volume $(amixer get Master | grep -oE '[0-9]+%' -m1 | tr -d '%')]]
local show_mute   = "if amixer get Master | grep -q '\\[off\\]'; then qs ipc call bar level Muted 0; else " .. show_volume .. "; fi"
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("amixer --quiet set Master 2%-; " .. show_volume), { locked = true, repeating = true })
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("amixer --quiet set Master 2%+; " .. show_volume), { locked = true, repeating = true })
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("amixer --quiet set Master toggle; " .. show_mute), { locked = true })

--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- kitty reopens maximized if its last window was, covering the other tiles
hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },

    suppress_event = "maximize",
})

-- Fix some dragging issues with XWayland
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },

    no_focus = true,
})

-- The launcher fades in and out by itself, and faster
hl.layer_rule({
    name    = "launcher-own-fade",
    match   = { namespace = "^quickshell-launcher$" },
    no_anim = true,
})
