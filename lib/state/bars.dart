// SPDX-License-Identifier: GPL-3.0-only
/// The bars, up to one on each side of a monitor.
///
/// The first bar has its side, thickness and monitors in the settings of
/// Denial, and the keys that this plugin always had. Each other bar keeps the
/// same things under keys of its own. [settingsOfBar] gives the settings as if
/// that bar were the only one, so nothing that reads them has to know which
/// bar it is for.
library;

import 'dart:convert';

import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../options.dart';

/// Denial learns of the surfaces and the reservations when it is built, so
/// there is a fixed number of them.
const barCount = 4;

/// Whether a bar is there. One that is off keeps its side and its items.
enum BarState { none, off, on }

const _prefix = 'licorice_flexbar.';

/// Empty is on for the first bar, and no bar for the others.
const barStateOption = ChoiceOption('${_prefix}bar', initial: '');

/// These two are not used by the first bar.
const _sideOption = ChoiceOption('${_prefix}side', initial: 'bottom');
const _monitorsOption = TextOption('${_prefix}monitors');

/// What each bar has of its own.
const ownOptions = <PluginOption<Object>>[
  ...lookOptions,
  lastBackgroundOption,
  wideOption,
  tallOption,
  barStateOption,
  _sideOption,
  _monitorsOption,
];

final _ownIds = {
  for (final option in ownOptions) option.id,
  layoutBackup.id,
  beforeDefaultsOption.id,
};

/// Where the option [id] of bar [number] is saved.
String barKey(int number, String id) => number == 0 || !_ownIds.contains(id)
    ? id
    : '$_prefix${number + 1}.${id.substring(_prefix.length)}';

/// The settings as if bar [number] were the only bar.
ShellSettings settingsOfBar(ShellSettings settings, int number) {
  if (number == 0) return settings;
  final saved = settings.plugins.values;
  final own = settings.copyWith(
    plugins: ShellPluginSettings(
      values: {
        for (final MapEntry(:key, :value) in saved.entries)
          if (!_ownIds.contains(key)) key: value,
        for (final id in _ownIds) id: ?saved[barKey(number, id)],
      },
    ),
  );
  final side = PanelEdge.values
      .where((side) => side.name == _sideOption.read(own))
      .firstWhere((side) => side != PanelEdge.hidden, orElse: () => .bottom);
  return own.copyWith(
    layout: settings.layout.copyWith(
      systemBarSide: side,
      systemBarThickness: thicknessOption(horizontal: side.isHorizontal)
          .read(own),
      systemBarOutputNames: _names(_monitorsOption.read(own)),
    ),
  );
}

List<String> _names(String text) {
  if (text.isEmpty) return const [];
  try {
    return [...(jsonDecode(text) as List).cast<String>()];
  } on Object {
    return const [];
  }
}

@immutable
class BarPlace {
  const BarPlace({
    required this.number,
    required this.on,
    required this.side,
    required this.thickness,
    required this.monitors,
  });

  /// From 0. The bars keep it when another one goes.
  final int number;
  final bool on;
  final PanelEdge side;
  final double thickness;

  /// The names of the monitors. Without one it is the main monitor.
  final List<String> monitors;

  bool isOn(String monitor, {required bool main}) =>
      monitors.isEmpty ? main : monitors.contains(monitor);
}

BarState barState(ShellSettings settings, int number) {
  final saved = settings.plugins.values[barKey(number, barStateOption.id)];
  return BarState.values.where((state) => state.name == saved).firstOrNull ??
      (number == 0 ? BarState.on : BarState.none);
}

/// Bar [number], or null when there is none.
BarPlace? readBar(ShellSettings settings, int number) {
  final state = barState(settings, number);
  if (state == BarState.none) return null;
  final layout = settingsOfBar(settings, number).layout;
  final hidden = layout.systemBarSide == PanelEdge.hidden;
  return BarPlace(
    number: number,
    on: state == BarState.on && !hidden,
    side: hidden ? PanelEdge.top : layout.systemBarSide ?? PanelEdge.top,
    thickness: layout.systemBarThickness,
    monitors: layout.systemBarOutputNames,
  );
}

/// Every bar there is, also the ones that are off.
List<BarPlace> readBars(ShellSettings settings) => [
  for (var number = 0; number < barCount; number++) ?readBar(settings, number),
];

/// The bars that show on one monitor. A side has one bar: when the monitors
/// changed so that two of them meet, the first one stays.
Map<PanelEdge, BarPlace> barsOn(
  ShellSettings settings,
  String monitor, {
  required bool main,
}) {
  final bars = <PanelEdge, BarPlace>{};
  for (final bar in readBars(settings)) {
    if (bar.on && bar.isOn(monitor, main: main)) {
      bars.putIfAbsent(bar.side, () => bar);
    }
  }
  return bars;
}

/// Which bar the widgets below are for.
final barNumberProvider = Provider<int>((_) => 0, dependencies: const []);

class OfBar extends StatelessWidget {
  const OfBar(this.number, {super.key, required this.child});
  final int number;
  final Widget child;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [barNumberProvider.overrideWithValue(number)],
    child: child,
  );
}

/// The settings of the bar that the widget is for.
final barSettingsProvider = Provider<ShellSettings>(
  (ref) => settingsOfBar(
    ref.watch(shellSettingsProvider),
    ref.watch(barNumberProvider),
  ),
  dependencies: [barNumberProvider],
);

extension SaveForBar<T extends Object> on PluginOption<T> {
  /// Saves the option for the bar that the widget is for.
  void keepForBar(WidgetRef ref, T value) => ref
      .read(shellSettingsProvider.notifier)
      .setPluginOption(barKey(ref.read(barNumberProvider), id), value);
}

/// Where bar [number] is. The first bar is the one that Denial knows.
void placeBar(WidgetRef ref, int number, PanelEdge side, List<String> names) {
  final settings = ref.read(shellSettingsProvider.notifier);
  if (number == 0) {
    return settings.setSystemBarPlacement(side: side, outputNames: names);
  }
  settings
    ..setPluginOption(barKey(number, _sideOption.id), side.name)
    ..setPluginOption(
      barKey(number, _monitorsOption.id),
      names.isEmpty ? '' : jsonEncode(names),
    );
}

void setBarState(WidgetRef ref, int number, BarState state) => ref
    .read(shellSettingsProvider.notifier)
    .setPluginOption(barKey(number, barStateOption.id), state.name);
