// SPDX-License-Identifier: GPL-3.0-only
/// Every change of the bar goes through here, so that Undo can take it back.
library;

import 'dart:convert';

import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../options.dart';
import '../panel_model.dart';
import 'bars.dart';

/// What Restore defaults puts back for one bar.
const _defaults = <PluginOption<Object>>[
  ...lookOptions,
  lastBackgroundOption,
  wideOption,
  tallOption,
];

/// Every bar as it was at one moment.
@immutable
class BarSnapshot {
  const BarSnapshot._({
    required this.options,
    required this.side,
    required this.monitors,
    required this.thickness,
    required this.desktops,
  });

  factory BarSnapshot.of(ShellSettings settings) => BarSnapshot._(
    options: {
      for (var number = 0; number < barCount; number++)
        if (settingsOfBar(settings, number) case final own)
          for (final option in ownOptions)
            barKey(number, option.id): option.read(own),
      seeThroughOption.id: seeThroughOption.read(settings),
      for (final option in panelOptions) option.id: option.read(settings),
    },
    side: settings.layout.systemBarSide,
    monitors: settings.layout.systemBarOutputNames,
    thickness: settings.layout.systemBarThickness,
    desktops: settings.layout.workspaceCount,
  );

  /// By the key where each is saved.
  final Map<String, Object> options;

  /// Where the first bar is. Null in the text of another bar.
  final PanelEdge? side;
  final List<String> monitors;
  final double thickness;
  final int desktops;

  /// Bar [number] alone, as text.
  String encode(int number) => jsonEncode({
    'options': {
      for (final option in [...ownOptions, seeThroughOption])
        option.id: options[barKey(number, option.id)],
    },
    'side': side?.name,
    'monitors': monitors,
    'thickness': thickness,
    'desktops': desktops,
  });

  /// Bar [number] from its text, and the other ones as they are in [now].
  /// Null for a text that is not a snapshot.
  static BarSnapshot? decode(String text, int number, BarSnapshot now) {
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      final options = json['options']! as Map<String, Object?>;
      final first = number == 0;
      return BarSnapshot._(
        options: {
          ...now.options,
          for (final option in [...ownOptions, seeThroughOption])
            barKey(number, option.id):
                option.accept(options[option.id]) ?? option.initial,
        },
        side: first
            ? PanelEdge.values
                  .where((side) => side.name == json['side'])
                  .firstOrNull
            : now.side,
        monitors: first
            ? [...(json['monitors']! as List).cast<String>()]
            : now.monitors,
        thickness: first
            ? (json['thickness']! as num).toDouble()
            : now.thickness,
        desktops: (json['desktops']! as num).toInt(),
      );
    } on Object {
      return null;
    }
  }

  /// Writes only what is different, because each write goes to Denial.
  void restore(WidgetRef ref) {
    final now = BarSnapshot.of(ref.read(shellSettingsProvider));
    final settings = ref.read(shellSettingsProvider.notifier);
    for (final MapEntry(:key, :value) in options.entries) {
      if (value != now.options[key]) settings.setPluginOption(key, value);
    }
    if ((side ?? PanelEdge.top) != (now.side ?? PanelEdge.top) ||
        !listEquals(monitors, now.monitors)) {
      settings.setSystemBarPlacement(
        side: side ?? PanelEdge.top,
        outputNames: monitors,
      );
    }
    if (thickness != now.thickness) settings.setSystemBarThickness(thickness);
    if (desktops != now.desktops) {
      settings.setWorkspaceCount(desktops.toDouble());
    }
  }
}

final barHistory = BarHistory();

class BarHistory extends ChangeNotifier {
  static const _most = 50;
  final _steps = <BarSnapshot>[];
  Object? _last;

  /// Whether a change from here is being written.
  bool get writes => _writes;
  var _writes = false;

  /// Runs [apply] as one step. Changes in a row with the same [key], such as
  /// the ones of a slider, are one step together.
  void change(WidgetRef ref, VoidCallback apply, {Object? key}) {
    if (key == null || key != _last || _steps.isEmpty) {
      _steps.add(BarSnapshot.of(ref.read(shellSettingsProvider)));
      if (_steps.length > _most) _steps.removeAt(0);
    }
    _last = key;
    _write(apply);
  }

  /// Runs [apply] to finish what was changed in another place, as one step
  /// with it. [before] is from before that change.
  void finish(ShellSettings before, VoidCallback apply) {
    _steps.add(BarSnapshot.of(before));
    if (_steps.length > _most) _steps.removeAt(0);
    _last = null;
    _write(apply);
  }

  void _write(VoidCallback apply) {
    _writes = true;
    try {
      apply();
    } finally {
      _writes = false;
    }
    notifyListeners();
  }

  /// The next change is a step of its own.
  void endStep() => _last = null;

  /// After a restart there are no steps, but the bar from before Restore
  /// defaults is still there for as long as nobody changed the defaults.
  BarSnapshot? _kept(ShellSettings settings, int number) {
    final own = settingsOfBar(settings, number);
    final text = beforeDefaultsOption.read(own);
    if (text.isEmpty ||
        !lookOptions.every((option) => option.read(own) == option.initial)) {
      return null;
    }
    return BarSnapshot.decode(text, number, BarSnapshot.of(settings));
  }

  /// [number] is the bar that Customize bar shows.
  bool canUndo(ShellSettings settings, int number) =>
      _steps.isNotEmpty || _kept(settings, number) != null;

  void undo(WidgetRef ref) {
    final number = ref.read(barNumberProvider);
    final step = _steps.isNotEmpty
        ? _steps.removeLast()
        : _kept(ref.read(shellSettingsProvider), number);
    if (step == null) return;
    _last = null;
    _write(() => step.restore(ref));
    final settings = ref.read(shellSettingsProvider);
    // What was kept is what the bar is now.
    if (beforeDefaultsOption.read(settingsOfBar(settings, number)) ==
        BarSnapshot.of(settings).encode(number)) {
      beforeDefaultsOption.keepForBar(ref, '');
    }
    notifyListeners();
  }

  /// The items, the look and the size of one bar, as at the start. The side,
  /// the monitors and the number of desktops stay.
  void restoreDefaults(WidgetRef ref) => change(ref, () {
    final all = ref.read(shellSettingsProvider);
    final before = ref.read(barSettingsProvider);
    final number = ref.read(barNumberProvider);
    beforeDefaultsOption.keepForBar(ref, BarSnapshot.of(all).encode(number));
    for (final option in _defaults) {
      if (option.read(before) != option.initial) {
        option.keepForBar(ref, option.initial);
      }
    }
    // The other bars use this one too.
    if (readBars(all).length == 1 &&
        seeThroughOption.read(all) != seeThroughOption.initial) {
      seeThroughOption.save(ref, seeThroughOption.initial);
    }
    if (number > 0) return;
    ref
        .read(shellSettingsProvider.notifier)
        .setSystemBarThickness(
          thicknessOption(
            horizontal:
                (before.layout.systemBarSide ?? PanelEdge.top).isHorizontal,
          ).initial,
        );
  });

  @visibleForTesting
  void forget() {
    _steps.clear();
    _last = null;
  }
}

/// Puts the bar on another side. Each direction has its own size.
void moveBar(WidgetRef ref, PanelEdge side) {
  final layout = ref.read(barSettingsProvider).layout;
  final number = ref.read(barNumberProvider);
  final old = layout.systemBarSide ?? PanelEdge.top;
  if (old == side) return;
  if (number == 0 && old.isHorizontal != side.isHorizontal) {
    thicknessOption(horizontal: old.isHorizontal)
        .keepForBar(ref, layout.systemBarThickness);
    ref
        .read(shellSettingsProvider.notifier)
        .setSystemBarThickness(
          thicknessOption(horizontal: side.isHorizontal)
              .read(ref.read(barSettingsProvider)),
        );
  }
  placeBar(ref, number, side, layout.systemBarOutputNames);
}

void resizeBar(WidgetRef ref, double thickness) {
  if (ref.read(barNumberProvider) > 0) {
    final side = ref.read(barSettingsProvider).layout.systemBarSide!;
    return thicknessOption(horizontal: side.isHorizontal).keepForBar(ref, thickness);
  }
  ref.read(shellSettingsProvider.notifier).setSystemBarThickness(thickness);
}
