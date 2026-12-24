# Provenance

`denial_flexbar` is GPL-3.0-only. This page lists what came from other projects.

## minflair

- Author: Omar Obregon (`t4lentles5`)
- Source: https://github.com/t4lentles5/minflair, commit `ac28d26`
- License: GPL-3.0

The QML was read and behavior of it was written again in Dart. The files with
behavior adapted from it name it in their header.

| Here | From | What |
| --- | --- | --- |
| `lib/modules/workspaces.dart` | `Workspaces.qml` | the click area is larger than the dot; wheel up goes to the previous desktop; no wrap at the ends |
| `lib/state/player_hold.dart` | `MediaButton.qml` | the last title stays for 350 ms when a player has none, so the module does not flicker |
| `lib/state/updates.dart` | `UpdateService.qml` | which programs are asked for updates, and that each source can fail alone |

These ideas were used without adapted code: modules found by type, with an empty
one taking no room (`BarWidgetLoader`); the look behind an interface (`Bar.qml`,
`BarStyleConfig`); a tray that leaves when it is empty (`SystemTrayGroup.qml`);
the states of the bell (`NotificationsButton`); the item under the keyboard is
ready when a popup opens (`OverlayWindow.qml`, `ActionMenu.qml`); rows of the
settings that open in place (`BarSettings.qml`); one panel with the profile, the
date, the player and the updates (`Dashboard`); cards with the use of the
processor, the memory and the disks.

Its icons, images, fonts and scripts are not here.

## end-4 / dots-hyprland

Commit `cbd6bd0`. It was read for its behavior only. No code and no assets of it
are here.

## KDE System Monitor

`plasma-systemmonitor` (commit `37a0beb`) and `libksysguard` (commit `8960db9`)
were read for their behavior only: which pages, columns and signals there are and
when to ask before a process is ended. No code, text or image of them is here.

## denial_sidebar

`lib/smooth.dart` is an unchanged copy from the `denial_sidebar` plugin,
revision E3.5.3, GPL-3.0-only. `lib/state/denial_profile.dart` and
`lib/state/photo_picker.dart` began as copies from the same plugin and were
changed.

## Denial

`assets/branding/denial-mark-dark.svg` is an unchanged file from
https://github.com/denialwm/denial, `assets/branding`. It is a mark of the Denial
project and is used as `TRADEMARKS.md` of that project says: neither redrawn nor
recolored, and only to name what this plugin is for. The license of this plugin
does not cover the mark.
