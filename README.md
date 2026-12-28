# Flex Bar for Denial

One to four bars for the [Denial](https://github.com/denialwm/denial) shell, on
any side of the monitor, from
[Licorice Plugins](https://github.com/licorice-plugins).

## Screenshots

<p align="center">
  <img src="docs/screenshots/bar.png" width="100%" alt="A floating bar across the top of the screen">
  <img src="docs/screenshots/bar-workspaces.png" width="36%" alt="The workspaces item on a floating bar">
  <img src="docs/screenshots/bar-media-clock.png" width="32%" alt="The Media Clock item with the time and the date">
  <img src="docs/screenshots/bar-tray-power.png" width="22%" alt="The tray and power items">
  <img src="docs/screenshots/settings.png" width="49%" alt="The Flex Bar page: style, background, opacity, shapes and roundness">
  <img src="docs/screenshots/settings-more.png" width="49%" alt="More of the Flex Bar page: bar shape, see-through popups, separators and content size">
</p>

Real captures. The settings page is shown in [Desktop Settings for Denial](https://github.com/licorice-plugins/licorice_desktop_settings).

## Install

Tested with Denial 0.7.10. `denial_top_bar` uses the same side of the screen, so
turn it off first. With Denial running:

```sh
denial-plugins remove denial_top_bar
denial-plugins add https://github.com/licorice-plugins/licorice_flexbar.git && denial-plugins apply
```

### If you had it as `denial_flexbar`

The package was renamed, so Denial sees a new plugin. Swap the two in one go;
your settings and shortcuts are kept:

```sh
denial-plugins remove denial_flexbar && denial-plugins add https://github.com/licorice-plugins/licorice_flexbar.git && denial-plugins apply
```

### Optional programs

`parec` lets the ropes follow the sound; `checkupdates`
(from `pacman-contrib`) and `paru` or `yay` are used by the update checks.

## Use

Right click a bar and open "Customize bar" to change bars, items, shapes and
colors. Click the "Media Clock" item to open the media panel; add it in
"Customize bar" if it is not on your bar.

## Rollback

```sh
denial-plugins undo
```

goes back to the plugins that ran before the last change. To take Flex Bar out
later and get the standard top bar again:

```sh
denial-plugins remove licorice_flexbar
denial-plugins add denial_top_bar
denial-plugins apply
```

`denial-plugins off` switches to the standard desktop and keeps your selection.

## Known limits

- With little opacity, a light theme over a dark wallpaper, or the opposite,
  makes faint texts hard to read. Turn "See-through popups" off.
- Not yet checked: GPU cost of the blur, several monitors being plugged and
  unplugged, `paru` and `yay`, screen readers, and games or X11 apps.

## Features

The side, the thickness and the monitors of the first bar are the ones in the
settings of Denial. "Customize bar" adds the others, and each has its own side,
size, monitors, style and items. A side of a monitor has room for one bar.
Windows stay clear of every bar, by 10 px or more.

A bar has three zones. Items can be in any of them, in any order, on or off,
and so can the parts of an item. When there is no room, items get smaller first
and then move to "More". No value is cut.

The background follows the system, has an opacity of its own, or is not there.
A bar can be attached to the edge, floating, in islands or a Taskbar. The shape
of the bar, of its items and of the desktops are three separate options.

Popups, the Media panel and the Task Manager are as see-through as the bar, with
one blur behind each. Turn "See-through popups" off for solid backgrounds.

The item "Apps" has the pinned apps and the open ones: a click goes to the
window, or opens the app. A Taskbar is a thin bar that begins with it.

A right click on a Taskbar, on a free part or on "Apps", opens "Taskbar settings".

The item "Media Clock" shows the time, and the date if you want it, and opens a
panel with the profile, the player, the calendar and the updates of the system.
The calendar shows this week, and its arrow opens the month in the place of the
player. Each block can be turned off. A right click on the player picks another
one. The profile can have a phrase of up to 80 characters, written in the panel
itself.

All colors of the panel come from the theme and the accent of the system, and
follow them while it is open. The cover is only a picture. Around it, three ropes
follow the sound the computer plays, and sway slowly without music. The sound is
read from the output of the speakers, never from the microphone, only while the
panel is open and the music plays, and it is never written or sent anywhere. That
needs `parec`; without it the ropes only sway. With "Moving ropes" off in the
settings of the panel there are no ropes and nothing reads the sound, and the
cover is larger. Power saver mode and reduced motion do the same.

The panel asks for updates only after somebody turns the checks on. To install
them it opens your terminal with the command in sight, and that starts only when
you confirm it there. The password is asked for in the terminal, never here.

The item "Task Manager" opens a window with an overview of the computer, the
apps, the processes and a history. It reads `/proc`, `/sys` and `statvfs`, in an
isolate of its own, and only while it is open. It ends, pauses and signals
processes of the same user only, and asks first for the ones the desktop needs.
When a process does not close, it offers "Force quit": after about 5 seconds, or
after 3 seconds when the request itself gets no answer. A reading that takes more
than 10 seconds is given up, and after three in a row the next try is yours, with
"Try again".
The item is off at the start; the menu of the bar and a middle click on "Usage"
open the window too. No network use or GPU use is shown for what the system does
not tell it for.

With every item off, the action "Open bar settings" and the page of the plugin
in the settings of Denial still open the bar settings.

## Code map

- `lib/layout_model.dart` the saved layout; `lib/options.dart` where it is saved
- `lib/space.dart` the measures of a side and size; `lib/fit.dart` the place of
  every item
- `lib/state/bars.dart` which bars there are and the settings of each;
  `lib/state/bars_room.dart` the room they take from the windows
- `lib/state/bar_setup.dart` adds, moves and removes a bar
- `lib/modules/` what an item reads and does, and what draws it
- `lib/look.dart`, `lib/colors.dart`, `lib/fused_shape.dart` the backgrounds
- `lib/popups/` the popups, on their own surface above the windows;
  `customize.dart` and `shapes.dart` are the settings of the bar
- `lib/popups/panel_card.dart` the panel; `media_block.dart` its player,
  `cover_view.dart` and `lib/cover_look.dart` the round cover, `ropes.dart` the
  ropes, `calendar.dart` the time and the month, `phrase.dart` the phrase,
  `lib/state/sound_levels.dart` the sound
- `lib/smooth.dart`, `lib/pictures.dart` soft edges where Denial has none
- `lib/tasks/` the Task Manager: `reading.dart` reads, `worker.dart` does it in an
  isolate, `ending.dart` ends processes, `window.dart` is the window
- `lib/state/` the open popup, the steps of Undo and what is read from the system

## Tests

The tests need the Material fonts of Flutter:

    FLEXBAR_FONT_ROOT=<flutter>/bin/cache/artifacts/material_fonts flutter test -j 2

## Trademarks

Licorice Plugins is not affiliated with the Denial project. Denial™ and the
Denial logo are trademarks of Doctor Logix. See the
[trademark policy](https://github.com/denialwm/denial/blob/main/TRADEMARKS.md).

## License

GPL-3.0-only. See `PROVENANCE.md` for what came from other projects.
