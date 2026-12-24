// SPDX-License-Identifier: GPL-3.0-only
/// The apps on a bar: the pinned ones, and every app with a window. SPEC 19.1.
///
/// Denial tells a bar about the windows on its monitor and desktop only. An
/// app with a window somewhere else is open too, so this joins that list with
/// the one of all windows.
library;

import 'dart:convert';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../modules/module.dart';
import '../options.dart';

@immutable
class AppWindow {
  const AppWindow({
    required this.id,
    required this.app,
    required this.monitorId,
    required this.desktop,
    this.here = true,
    this.active = false,
    this.minimized = false,
    this.attention = false,
  });

  final int id;

  /// As the window says it.
  final String app;
  final int monitorId, desktop;

  /// On the monitor of the bar and on its desktop now, or minimized there.
  final bool here;
  final bool active, minimized, attention;
}

@immutable
class OpenApp {
  const OpenApp({
    required this.key,
    required this.name,
    required this.icon,
    required this.pinned,
    this.launch,
    this.windows = const [],
  });

  /// One app has the same key with and without a window.
  final String key;
  final String name;

  /// The app id that Denial finds the icon with.
  final String icon;
  final bool pinned;

  /// What opens it. Null for a window that no installed app is known for.
  final String? launch;

  /// The ones here first, and the oldest first in both parts.
  final List<AppWindow> windows;

  List<AppWindow> get here => [
    for (final window in windows)
      if (window.here) window,
  ];
  List<AppWindow> get away => [
    for (final window in windows)
      if (!window.here) window,
  ];
  bool get closed => windows.isEmpty;
  bool get active => windows.any((window) => window.here && window.active);
  bool get minimized =>
      windows.isNotEmpty && windows.every((w) => w.here && w.minimized);
  bool get attention => windows.any((window) => window.attention);
}

/// An app id as it is compared: the case and the end of the file say nothing.
String sameApp(String id) {
  final small = id.toLowerCase();
  return small.endsWith('.desktop')
      ? small.substring(0, small.length - 8)
      : small;
}

/// A name for a window of an app that Denial does not know.
String appNameOf(String app) {
  final last = sameApp(app).split('.').last;
  return last.isEmpty ? 'App' : last[0].toUpperCase() + last.substring(1);
}

/// Pinned in the order of the person, and then the open ones in the order in
/// which they opened, so that nothing moves when the focus does.
List<OpenApp> joinApps({
  required List<String> pinned,
  required List<LaunchableApplication> installed,
  required List<AppWindow> windows,
}) {
  final known = <String, LaunchableApplication>{};
  for (final app in installed) {
    for (final id in [app.id, app.appId, ...app.windowAppIds]) {
      if (id.isNotEmpty) known.putIfAbsent(sameApp(id), () => app);
    }
  }
  String keyOf(String id) => sameApp(known[sameApp(id)]?.id ?? id);
  final open = <String, List<AppWindow>>{};
  final sorted = [...windows]..sort((a, b) => a.id.compareTo(b.id));
  for (final window in sorted) {
    open.putIfAbsent(keyOf(window.app), () => []).add(window);
  }
  final first = {for (final id in pinned) keyOf(id)};
  return [
    for (final key in {...first, ...open.keys})
      // A pinned app that is not there any more has nothing to show.
      if (known[key] != null || open[key] != null)
        OpenApp(
          key: key,
          name: known[key]?.name ?? appNameOf(open[key]!.first.app),
          icon: known[key]?.appId ?? open[key]!.first.app,
          launch: known[key]?.id,
          pinned: first.contains(key),
          windows: [
            ...?open[key]?.where((window) => window.here),
            ...?open[key]?.where((window) => !window.here),
          ],
        ),
  ];
}

/// A list that equals another one with the same content.
@immutable
class _Facts<T> {
  const _Facts(this.all);
  final List<T> all;
  @override
  bool operator ==(Object other) =>
      other is _Facts<T> && listEquals(other.all, all);
  @override
  int get hashCode => Object.hashAll(all);
}

/// Whose windows the item is about, whether it keeps the pinned apps that are
/// closed, and how large its icons are.
const windowsFrom = ItemChoice('windows', 'Windows from', {
  'all': 'Everywhere',
  'monitor': 'This monitor',
  'desktop': 'This desktop',
});
const closedApps = BarPart('closed', 'Closed pinned apps', content: false);
const appIcons = ItemLevel(
  'icon',
  'Icon size',
  initial: 100,
  min: 70,
  max: 120,
  step: 5,
  unit: '%',
);

/// The apps of the bar on a monitor. With [quiet] it is only about which ones
/// there are, and the focus or a minimized window is no news.
List<OpenApp> watchApps(
  WidgetRef ref,
  ShellServices services,
  int monitorId, {
  bool quiet = false,
}) {
  final here = ref.watch(
    services
        .windows(monitorId)
        .select(
          (windows) => _Facts([
            for (final w in windows)
              (
                id: w.id,
                app: w.appId,
                active: !quiet && w.active,
                minimized: !quiet && w.minimized,
                attention: !quiet && w.wantsAttention,
              ),
          ]),
        ),
  );
  final all = ref.watch(
    userAppWindowsProvider.select(
      (windows) => _Facts([
        for (final w in windows)
          (
            id: w.objectId,
            app: w.appId,
            monitor: w.monitorId,
            desktop: quiet ? 0 : w.workspaceId,
            minimized: !quiet && w.minimized,
            attention: !quiet && w.wantsAttention,
          ),
      ]),
    ),
  );
  final ids = {for (final window in here.all) window.id};
  final (from, closed) = ref.watch(
    barLayoutProvider.select((layout) {
      final entry = layout.entry('apps');
      return entry == null
          ? ('all', true)
          : (windowsFrom.of(entry), closedApps.of(entry));
    }),
  );
  final apps = joinApps(
    pinned: ref.watch(shellSettingsProvider.select(_pinnedText)).all,
    installed: ref.watch(services.applications),
    windows: [
      for (final w in here.all)
        AppWindow(
          id: w.id,
          app: w.app,
          monitorId: monitorId,
          desktop: 0,
          active: w.active,
          minimized: w.minimized,
          attention: w.attention,
        ),
      for (final w in all.all)
        if (!ids.contains(w.id) &&
            (from == 'all' || from == 'monitor' && w.monitor == monitorId))
          AppWindow(
            id: w.id,
            app: w.app,
            monitorId: w.monitor,
            desktop: w.desktop,
            here: false,
            minimized: w.minimized,
            attention: w.attention,
          ),
    ],
  );
  return closed
      ? apps
      : [
          for (final app in apps)
            if (!app.closed) app,
        ];
}

_Facts<String> _pinnedText(ShellSettings settings) =>
    _Facts(readPinned(settings));

/// The keys of the pinned apps, the same for every bar.
List<String> readPinned(ShellSettings settings) {
  final text = pinnedAppsOption.read(settings);
  if (text.isEmpty) return const [];
  try {
    return [
      ...{...(jsonDecode(text) as List).cast<String>()},
    ];
  } on Object {
    return const [];
  }
}

void _savePinned(WidgetRef ref, List<String> keys) => ref
    .read(shellSettingsProvider.notifier)
    .setPluginOption(pinnedAppsOption.id, keys.isEmpty ? '' : jsonEncode(keys));

/// Pins an app after the others, or takes the pin away.
void setPinned(WidgetRef ref, OpenApp app, {required bool pinned}) {
  final ids = {app.key, ?app.launch, app.icon}.map(sameApp);
  _savePinned(ref, [
    for (final key in readPinned(ref.read(shellSettingsProvider)))
      if (!ids.contains(sameApp(key))) key,
    if (pinned) app.launch ?? app.key,
  ]);
}

/// The pinned apps in a new order. [shown] are the ones that somebody could
/// see. The others, such as one that is not installed now, keep their place.
List<String> reorder(List<String> saved, List<String> shown) {
  final next = shown.iterator;
  return [
    for (final key in saved)
      if (shown.contains(key) && next.moveNext()) next.current else key,
  ];
}

void savePinnedOrder(WidgetRef ref, List<OpenApp> shown) {
  final saved = readPinned(ref.read(shellSettingsProvider));
  String savedKey(OpenApp app) => saved.firstWhere(
    (key) => {app.key, sameApp(app.icon)}.contains(sameApp(key)),
    orElse: () => app.key,
  );
  _savePinned(ref, reorder(saved, [for (final app in shown) savedKey(app)]));
}

/// The names of the monitors.
typedef MonitorNames = Map<int, String>;

MonitorNames watchMonitors(WidgetRef ref) => {
  for (final output
      in ref.watch(displayLayoutProvider.select((d) => d?.outputs)) ?? const [])
    output.monitorId: output.name,
};

/// Where a window is, as a title: "Desktop 3" or the name of its monitor.
String placeTitle(AppWindow window, int monitorId, MonitorNames monitors) =>
    window.monitorId == monitorId
    ? 'Desktop ${window.desktop}'
    : monitors[window.monitorId] ?? 'Other monitor';

/// Where windows that are not here are, after "2 windows".
String placeWords(List<AppWindow> away, int monitorId, MonitorNames monitors) {
  final first = away.first;
  if (away.every((w) => w.monitorId == monitorId)) {
    return away.every((w) => w.desktop == first.desktop)
        ? 'on desktop ${first.desktop}'
        : 'on other desktops';
  }
  if (away.every((w) => w.monitorId == first.monitorId)) {
    final name = monitors[first.monitorId];
    return monitors.length < 3 || name == null
        ? 'on the other monitor'
        : 'on $name';
  }
  return 'on other desktops';
}

String countWords(int windows) =>
    windows == 1 ? '1 window' : '$windows windows';

/// The name, and under it where windows are that one cannot see here.
String appTip(OpenApp app, int monitorId, MonitorNames monitors) {
  final here = app.here.length, away = app.away;
  if (away.isEmpty) return app.name;
  final place = placeWords(away, monitorId, monitors);
  return here == 0
      ? '${app.name}\n${countWords(away.length)} $place'
      : '${app.name}\n${countWords(here)} here, ${away.length} $place';
}

/// All of it in words, for a screen reader.
String appLabel(OpenApp app, int monitorId, MonitorNames monitors) {
  final away = app.away, all = app.windows.length;
  if (app.closed) return '${app.name}, not open';
  final place = away.isEmpty ? '' : placeWords(away, monitorId, monitors);
  return [
    app.name,
    if (away.length == all && all > 1)
      '${countWords(all)} $place'
    else
      countWords(all),
    if (away.length == all && all == 1) place,
    if (away.isNotEmpty && away.length < all) '${away.length} $place',
    if (app.minimized) 'minimized',
    if (app.attention) 'needs attention',
  ].join(', ');
}

/// What the menu can close, with its words.
List<({String label, List<int> windows, bool all})> closeChoices(
  OpenApp app,
  int monitorId,
  MonitorNames monitors,
) {
  List<int> ids(List<AppWindow> windows) => [for (final w in windows) w.id];
  String some(int count) => count == 1 ? 'window' : '$count windows';
  final here = app.here, away = app.away, all = app.windows;
  if (all.isEmpty) return const [];
  if (away.isEmpty) {
    return [
      (label: 'Close ${some(all.length)}', windows: ids(all), all: false),
    ];
  }
  if (here.isEmpty) {
    final place = placeWords(away, monitorId, monitors);
    return [
      (
        label: 'Close ${some(all.length)} $place',
        windows: ids(all),
        all: false,
      ),
    ];
  }
  return [
    (label: 'Close ${some(here.length)} here', windows: ids(here), all: false),
    (label: 'Close all ${all.length} windows', windows: ids(all), all: true),
  ];
}

/// Asks windows to close. Each app may still ask its own question.
void closeWindows(WidgetRef ref, List<int> ids) {
  final windows = [
    for (final window in ref.read(userAppWindowsProvider))
      if (ids.contains(window.objectId)) window,
  ];
  windows.forEach(ref.read(shellControllerProvider.notifier).closeWindow);
}

/// Brings the person to a window, also to one on another desktop or monitor.
void goToWindow(ShellServices services, AppWindow window) {
  if (!window.here) {
    services.switchWorkspace(
      monitorId: window.monitorId,
      workspaceId: window.desktop,
    );
  }
  services.activateWindow(window.id);
}

/// The next window of the app on this desktop, 1 for the one before.
AppWindow? nextWindow(OpenApp app, int step) {
  final windows = [
    for (final window in app.here)
      if (!window.minimized) window,
  ];
  if (windows.isEmpty) return null;
  final now = windows.indexWhere((window) => window.active);
  if (now < 0) return windows.first;
  final next = windows[(now - step) % windows.length];
  return next.active ? null : next;
}
