# spacer

A night sky. Dark navy with one orange, IBM Plex Mono, thin lines and stars.

## Bar and desktop (`quickshell`)
- **Bar:** workspaces as a constellation, the sun's course as a line along the lower edge, and
  panels for processor, memory, network, power and calendar. Volume and brightness keys draw their
  level along the same edge.
- **Observatory:** the desktop on empty workspaces, with system readings and the journal.
- **Notifications:** they stack up under the bell, each with a ring that empties as its time runs
  out; critical ones stay. Pointing at one opens it in full and stops its clock, a click does what
  the app offers (usually going to its window), a right-click dismisses it. The bell lists past
  ones, which can still be opened while the app waits for an answer; right-clicking it pauses new
  ones. The list starts empty after a restart.
- **Power button:** on the desktop, under any windows; Super+M opens its menu over them. Log out,
  reboot and shut down have to be held. Each opening turns the button into another of the shapes in
  `quickshell/shapes.js`; drop one from `names` to retire it.
- **Launcher:** Super+F. You type above a planet's edge, and a flight path comes down from it with a
  star for each match. Before typing it lists the applications you use most. Right branches the path
  to what else an application can do, such as a private window or going to its open one; Left folds
  that back. It also finds symbols by name (Enter copies one) and runs anything else, or whatever
  follows `:sh`, as a shell command.
- **Device manager:** power control for single devices, opened from the power panel.

`quickshell/services` is a link to the services every style shares.

## Login screen (`greeter`)
Every character typed adds a star to a constellation that drifts across the sky, and the older stars
dim behind it. Its theme, shapes and wallpaper are links to the ones in this style.

## Lock screen (`swaylock`)
Shows `wallpapers/before-sunrise.jxl`.

## Terminal (`kitty`)
The active tab is a solid orange block, the others navy. Only `colors.conf` is this style's own; the
config and the tab bar are links to the base.

## Wallpapers
Six original renders at 3840x2160.
