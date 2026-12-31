// SPDX-License-Identifier: GPL-3.0-only
/// Adds, names and removes bars, and says which sides are free for them.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../layout_model.dart';
import '../options.dart';
import 'bars.dart';
import 'history.dart';
import 'old_names.dart';

/// The sides of a monitor, in the order in which they are named.
const barSides = [
  PanelEdge.top,
  PanelEdge.bottom,
  PanelEdge.left,
  PanelEdge.right,
];

String sideName(PanelEdge side) => switch (side) {
  PanelEdge.top || PanelEdge.hidden => 'Top',
  PanelEdge.bottom => 'Bottom',
  PanelEdge.left => 'Left',
  PanelEdge.right => 'Right',
};

PanelEdge _opposite(PanelEdge side) => switch (side) {
  PanelEdge.top || PanelEdge.hidden => PanelEdge.bottom,
  PanelEdge.bottom => PanelEdge.top,
  PanelEdge.left => PanelEdge.right,
  PanelEdge.right => PanelEdge.left,
};

/// 'Top, Bottom and Left'.
String inWords(List<String> names) => switch (names) {
  [] => '',
  [final one] => one,
  _ => '${names.take(names.length - 1).join(', ')} and ${names.last}',
};

/// The monitors that can have a bar.
List<DisplayOutput> barOutputs(DisplayLayout? layout) => [
  for (final output in layout?.outputs ?? const <DisplayOutput>[])
    if (!output.inputOnly) output,
];

/// The monitors behind the saved [names]. Without one it is the main monitor.
Set<String> monitorsOf(List<String> names, DisplayLayout? layout) =>
    names.isEmpty ? {layout?.mainOutput?.name ?? ''} : {...names};

/// The other bars that already have a side of one of these [monitors], also
/// the ones that are off. [but] is the bar that asks.
Map<PanelEdge, BarPlace> sidesTaken(
  ShellSettings settings,
  DisplayLayout? layout,
  List<String> monitors, {
  int? but,
}) {
  final wanted = monitorsOf(monitors, layout);
  final taken = <PanelEdge, BarPlace>{};
  for (final bar in readBars(settings)) {
    if (bar.number == but) continue;
    if (monitorsOf(bar.monitors, layout).any(wanted.contains)) {
      taken.putIfAbsent(bar.side, () => bar);
    }
  }
  return taken;
}

/// Why some sides cannot be chosen, or null when all of them can.
String? takenReason(Map<PanelEdge, BarPlace> taken) {
  final names = [
    for (final side in barSides)
      if (taken[side] case final bar?)
        bar.on ? sideName(side) : '${sideName(side)} (off)',
  ];
  return switch (names.length) {
    0 => null,
    1 => '${names.single} already has a bar on this monitor.',
    _ => '${inWords(names)} already have a bar on this monitor.',
  };
}

/// The best free side for a new bar, or null when there is none: across from
/// the first bar, or else the first one that is free.
PanelEdge? freeSide(
  ShellSettings settings,
  DisplayLayout? layout,
  List<String> monitors,
) {
  final taken = sidesTaken(settings, layout, monitors);
  final first = readBars(settings).firstOrNull;
  return [
    if (first != null) _opposite(first.side),
    PanelEdge.bottom,
    PanelEdge.top,
    PanelEdge.left,
    PanelEdge.right,
  ].where((side) => !taken.containsKey(side)).firstOrNull;
}

/// Where a new bar can go: the [preferred] monitors, or else the first one
/// that has a free side. Null when there is no room for one more bar.
({PanelEdge side, List<String> monitors})? roomForBar(
  ShellSettings settings,
  DisplayLayout? layout,
  List<String> preferred,
) {
  if (readBars(settings).length >= barCount) return null;
  for (final monitors in [
    preferred,
    for (final output in barOutputs(layout)) [output.name],
  ]) {
    if (freeSide(settings, layout, monitors) case final side?) {
      return (side: side, monitors: monitors);
    }
  }
  return null;
}

/// Why no bar can be added, or null when one can.
String? noRoomForBar(ShellSettings settings, DisplayLayout? layout) {
  if (roomForBar(settings, layout, const []) != null) return null;
  final one = readBars(settings).map((bar) => bar.side).toSet().length;
  return one == barCount && _together(settings, layout)
      ? 'Every side has a bar. Remove one to add another.'
      : 'Four bars is the most. Remove one to add another.';
}

/// Whether all bars are on the same monitors.
bool _together(ShellSettings settings, DisplayLayout? layout) {
  final sets = [
    for (final bar in readBars(settings)) monitorsOf(bar.monitors, layout),
  ];
  return sets.every((set) => setEquals(set, sets.first));
}

/// 'Monitor 2', as they are in order, or the name of one that is not there.
String monitorName(String name, DisplayLayout? layout) {
  final at = barOutputs(layout).indexWhere((output) => output.name == name);
  return at < 0 ? name : 'Monitor ${at + 1}';
}

/// What the screen to change a bar is called for a Taskbar.
const taskbarSettings = 'Taskbar settings';

bool isTaskbar(ShellSettings settings, BarPlace bar) =>
    readStyle(settingsOfBar(settings, bar.number)) == BarStyle.taskbar;

/// The name of a bar: its side, or Taskbar for one of that style. Where that
/// says too little comes its monitor, or the side of a second Taskbar there.
String barName(ShellSettings settings, DisplayLayout? layout, BarPlace bar) {
  final monitors = monitorsOf(bar.monitors, layout);
  final taskbar = isTaskbar(settings, bar), side = sideName(bar.side);
  final name = taskbar ? BarStyle.taskbar.label : side;
  if (taskbar &&
      readBars(settings).any(
        (other) =>
            other.number != bar.number &&
            isTaskbar(settings, other) &&
            monitorsOf(other.monitors, layout).any(monitors.contains),
      )) {
    return '$name · $side';
  }
  if (_together(settings, layout)) return name;
  return '$name · ${switch (monitors.length) {
    1 => monitorName(monitors.single, layout),
    final many => '$many monitors',
  }}';
}

/// What a new bar begins with.
enum BarStart {
  taskbar('Taskbar', 'App launcher and your open apps'),
  info('Info bar', 'Clock, tray, sound and network'),
  copy('Copy of this bar', ''),
  empty('Empty bar', 'Choose every item yourself');

  const BarStart(this.label, this.note);
  final String label, note;
}

/// A Taskbar, or an Info bar when there is a Taskbar already.
BarStart suggestedStart(ShellSettings settings) =>
    readBars(settings).any((bar) => isTaskbar(settings, bar))
    ? BarStart.info
    : BarStart.taskbar;

/// How thick a Taskbar begins: a bit less than the main bar, to leave more
/// room for the windows. [but] is the bar that becomes one. From then on it
/// has a size of its own.
double taskbarSize(
  ShellSettings settings, {
  required bool horizontal,
  int? but,
}) {
  final option = thicknessOption(horizontal: horizontal);
  final main = readBars(settings)
      .where((bar) => bar.number != but && !isTaskbar(settings, bar))
      .firstOrNull;
  final size = switch (main) {
    null => option.initial,
    _ when main.side.isHorizontal == horizontal => main.thickness,
    _ => option.read(settingsOfBar(settings, main.number)),
  };
  return max(option.min, size - 4);
}

/// Only these items, in this order.
BarLayout onlyItems(Map<BarZone, List<String>> items) {
  List<BarEntry> off(List<BarEntry> list) => [
    for (final entry in list) entry.withEnabled(false),
  ];
  const all = BarLayout.initial;
  var layout = BarLayout(
    start: off(all.start),
    center: off(all.center),
    end: off(all.end),
  );
  for (final MapEntry(key: zone, value: ids) in items.entries) {
    for (final (at, id) in ids.indexed) {
      layout = layout.moveShown(id, zone, at, (entry) => entry.enabled);
    }
  }
  return layout;
}

Map<PluginOption<Object>, Object> _startOf(
  ShellSettings settings,
  BarStart start,
  int copied,
) => switch (start) {
  BarStart.taskbar => {
    styleOption: BarStyle.taskbar.name,
    wideOption: taskbarSize(settings, horizontal: true),
    tallOption: taskbarSize(settings, horizontal: false),
    layoutOption: onlyItems(const {
      BarZone.center: ['launcher', 'apps'],
    }).encode(),
  },
  BarStart.info => {
    layoutOption: onlyItems(const {
      BarZone.center: ['clock'],
      BarZone.end: ['tray', 'audio', 'network'],
    }).encode(),
  },
  BarStart.empty => {layoutOption: onlyItems(const {}).encode()},
  BarStart.copy => () {
    final from = settingsOfBar(settings, copied);
    final side = from.layout.systemBarSide ?? PanelEdge.top;
    final horizontal = side.isHorizontal || side == PanelEdge.hidden;
    return <PluginOption<Object>, Object>{
      for (final option in [
        ...lookOptions,
        lastBackgroundOption,
        wideOption,
        tallOption,
      ])
        option: option.read(from),
      thicknessOption(horizontal: horizontal): from.layout.systemBarThickness,
    };
  }(),
};

/// Puts one more bar on the screen and gives its number, or null when there
/// is no room. [copied] is the bar for [BarStart.copy].
int? addBar(
  WidgetRef ref, {
  required BarStart start,
  required PanelEdge side,
  required List<String> monitors,
  required int copied,
}) {
  final settings = ref.read(shellSettingsProvider);
  final layout = ref.read(displayLayoutProvider);
  final number = [
    for (var number = 0; number < barCount; number++)
      if (barState(settings, number) == BarState.none) number,
  ].firstOrNull;
  if (number == null ||
      sidesTaken(settings, layout, monitors).containsKey(side)) {
    return null;
  }
  barHistory.change(ref, () {
    final save = ref.read(shellSettingsProvider.notifier);
    final own = _startOf(settings, start, copied);
    for (final option in ownOptions) {
      if (option.id == barStateOption.id) continue;
      save.setPluginOption(
        barKey(number, option.id),
        own[option] ?? option.initial,
      );
    }
    save.setPluginOption(barKey(number, beforeDefaultsOption.id), '');
    if (number == 0) {
      final size = thicknessOption(horizontal: side.isHorizontal);
      save.setSystemBarThickness((own[size] ?? size.initial) as double);
    }
    placeBar(ref, number, side, monitors);
    // Last, so that it comes with all it has.
    setBarState(ref, number, BarState.on);
  });
  return number;
}

/// Its settings stay for Undo, until another bar takes the place.
void removeBar(WidgetRef ref, int number) =>
    barHistory.change(ref, () => setBarState(ref, number, BarState.none));

void turnBar(WidgetRef ref, int number, bool on) => barHistory.change(ref, () {
  final layout = ref.read(shellSettingsProvider).layout;
  // Denial can have its own bar hidden.
  if (on && number == 0 && layout.systemBarSide == PanelEdge.hidden) {
    placeBar(ref, 0, PanelEdge.top, layout.systemBarOutputNames);
  }
  setBarState(ref, number, on ? BarState.on : BarState.off);
});

/// Gives the bar in reach a style. See [_furnishTaskbar].
void setStyle(WidgetRef ref, BarStyle style) {
  if (readStyle(ref.read(barSettingsProvider)) == style) return;
  styleOption.keepForBar(ref, style.name);
  if (style != BarStyle.taskbar) return;
  _furnishTaskbar(
    ref.read(shellSettingsProvider.notifier),
    ref.read(shellSettingsProvider),
    ref.read(barNumberProvider),
  );
}

/// A Taskbar without the open apps gets them in its middle, and it gets the
/// size of one where nobody had chosen another. Nothing else goes or comes.
void _furnishTaskbar(
  ShellSettingsController save,
  ShellSettings all,
  int number,
) {
  final own = settingsOfBar(all, number);
  final side = own.layout.systemBarSide ?? PanelEdge.top;
  for (final horizontal in [true, false]) {
    final option = thicknessOption(horizontal: horizontal);
    final size = taskbarSize(all, horizontal: horizontal, but: number);
    if (number == 0 &&
        side.isHorizontal == horizontal &&
        own.layout.systemBarThickness == option.initial) {
      save.setSystemBarThickness(size);
    }
    if (option.read(own) == option.initial) {
      save.setPluginOption(barKey(number, option.id), size);
    }
  }
  final layout = BarLayout.decode(layoutOption.read(own));
  if (layout.entry('apps')?.enabled ?? false) return;
  final center = layout.center.where((entry) => entry.enabled).length;
  final writes = layoutWrites(
    own,
    layout.moveShown('apps', BarZone.center, center, (entry) => entry.enabled),
  );
  for (final MapEntry(key: option, :value) in writes.entries) {
    save.setPluginOption(barKey(number, option.id), value);
  }
}

/// The page in Settings writes the style of the first bar and nothing else, so
/// the rest of a Taskbar comes from here, for as long as something listens.
final taskbarFromSettingsProvider = Provider<void>((ref) {
  ref.listen(shellSettingsProvider, (before, now) {
    if (before == null ||
        barHistory.writes ||
        OldNames.copying ||
        // What the shell reads when it starts is not a change of somebody.
        ref.read(shellSettingsSyncStatusProvider).phase !=
            ShellSettingsSyncPhase.ready ||
        readStyle(before) == BarStyle.taskbar ||
        readStyle(now) != BarStyle.taskbar ||
        layoutOption.read(before) != layoutOption.read(now)) {
      return;
    }
    scheduleMicrotask(() {
      if (!ref.mounted) return;
      final all = ref.read(shellSettingsProvider);
      if (readStyle(all) != BarStyle.taskbar) return;
      barHistory.finish(
        before,
        () => _furnishTaskbar(ref.read(shellSettingsProvider.notifier), all, 0),
      );
    });
  });
});
