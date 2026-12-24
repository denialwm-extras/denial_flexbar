// SPDX-License-Identifier: GPL-3.0-only
/// The room that the bars keep free.
///
/// Denial asks for it when its own settings change, and gives only its layout
/// settings. A change of another bar, or of the main monitor, is told to it
/// here, together with what other plugins reserved.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bars.dart';

/// Never less than this, also when the user wants no room around windows. The
/// focus border is painted outside of the window and can be up to 8 wide. Its
/// width is not in the layout settings, all that a reservation is given, so
/// this leaves 2 free beside the widest one.
const leastWindowGap = 10.0;

/// What a bar keeps free on its edge: its own thickness and the gap, which is
/// the same as on the edges without a bar.
double keptByBar(double thickness, ShellLayoutSettings layout) =>
    thickness + max(layout.maximizePadding, leastWindowGap);

final barsRoom = BarsRoom();

class BarsRoom {
  ShellSettings? _settings;
  DisplayLayout? _layout;

  /// What Denial was last given, by number of the reservation.
  var _given = <int, ShellEdgeReservation>{};

  /// The bars that somebody just turned on, and that slide in.
  final _entering = <int>{};

  /// What can slide out, by number of the bar, and what still does. The room
  /// stays as it was until all of it is gone: the windows move once, after it.
  final _slides = <int, Set<Object>>{}, _leaving = <int, Set<Object>>{};
  void Function()? _later;

  bool enters(int number) => _entering.contains(number);
  void entered(int number) => _entering.remove(number);

  /// Whether a bar that is off still slides out.
  bool get waits => _leaving.isNotEmpty;

  void canSlide(int number, Object bar, bool can) {
    if (can) {
      (_slides[number] ??= {}).add(bar);
      return;
    }
    _slides[number]?.remove(bar);
    left(number, bar);
  }

  void left(int number, Object bar) {
    final still = _leaving[number];
    if (still == null || !still.remove(bar) || still.isNotEmpty) return;
    _leaving.remove(number);
    _later?.call();
  }

  void _follow(ShellSettings settings, {required bool animate}) {
    final before = _settings;
    _settings = settings;
    if (before == null) return;
    Set<int> on(ShellSettings settings) => {
      for (final bar in readBars(settings))
        if (bar.on) bar.number,
    };
    final old = on(before), now = on(settings);
    _leaving.removeWhere((number, _) => now.contains(number));
    _entering.removeWhere((number) => !now.contains(number));
    if (!animate) return;
    _entering.addAll(now.difference(old));
    for (final number in old.difference(now)) {
      if (_slides[number] case final bars? when bars.isNotEmpty) {
        _leaving[number] = {...bars};
      }
    }
  }

  /// The reservations by number. The first is one bar alone, as other parts
  /// of the shell read the thickness of the bar from it. After it there is
  /// one for each bar with its gap: Denial uses the largest on an edge.
  Map<int, ShellEdgeReservation> _wanted(ShellSettings settings) {
    final bars = [
      for (final bar in readBars(settings))
        if (bar.on)
          if (_monitorsOf(bar, settings) case final names?) (bar, names),
    ];
    return {
      if (bars.firstOrNull case (final bar, final names)?)
        0: (side: bar.side, thickness: bar.thickness, outputNames: names),
      for (final (bar, names) in bars)
        bar.number + 1: (
          side: bar.side,
          thickness: keptByBar(bar.thickness, settings.layout),
          outputNames: names,
        ),
    };
  }

  /// Null for a bar that is on none of the monitors. Denial would keep the
  /// room of it on the main one.
  List<String>? _monitorsOf(BarPlace bar, ShellSettings settings) {
    final layout = _layout;
    if (layout == null) return bar.monitors;
    final names = [
      for (final output in layout.outputs)
        if (!output.inputOnly &&
            barsOn(
                  settings,
                  output.name,
                  main: output.monitorId == layout.mainOutput?.monitorId,
                )[bar.side]?.number ==
                bar.number)
          output.name,
    ];
    return names.isEmpty ? null : names;
  }

  /// The answer to Denial.
  ShellWorkAreaReservation? reserve(int number, ShellLayoutSettings layout) {
    final room = _leaving.isNotEmpty
        ? _given[number]
        : _wanted(
            _settings?.copyWith(layout: layout) ??
                ShellSettings(layout: layout),
          )[number];
    if (room == null) {
      _given.remove(number);
      return null;
    }
    _given[number] = room;
    return ShellWorkAreaReservation(
      edge: room.side,
      thickness: room.thickness,
      outputNames: room.outputNames,
    );
  }

  void _apply(Ref ref) {
    final settings = _settings, layout = _layout;
    // Without a layout nobody knows what the others reserved, and to pass
    // nothing would take their room away.
    if (settings == null || layout == null || _leaving.isNotEmpty) return;
    final next = _wanted(settings);
    if (next.length == _given.length &&
        next.entries.every((e) => _same(e.value, _given[e.key]))) {
      return;
    }
    final all = [...next.values, ..._ofOthers(layout)];
    _given = next;
    final first = all.firstOrNull;
    final scales = settings.appearance.shellScales;
    ref
        .read(displayLayoutProvider.notifier)
        .applyShellConfiguration(
          side: first?.side ?? PanelEdge.hidden,
          outputNames: first?.outputNames ?? const [],
          systemBarThickness: first?.thickness ?? 0,
          reservations: [...all.skip(1)],
          maximizePadding: layout.maximizePadding,
          shellScales: scales,
          desktopPanels: !_mobile(layout, scales),
        );
  }

  static bool _same(ShellEdgeReservation a, ShellEdgeReservation? b) =>
      b != null &&
      a.side == b.side &&
      a.thickness == b.thickness &&
      listEquals(a.outputNames, b.outputNames);

  List<ShellEdgeReservation> _ofOthers(DisplayLayout layout) {
    final all = [
      if (layout.systemBarSide != PanelEdge.hidden)
        (
          side: layout.systemBarSide,
          thickness: layout.systemBarThickness,
          ids: layout.effectiveSystemBarMonitorIds.toSet(),
        ),
      for (final r in layout.edgeReservations)
        (side: r.side, thickness: r.thickness, ids: r.monitorIds.toSet()),
    ];
    for (final own in _given.values) {
      final ids = {
        for (final output in layout.outputs)
          if (own.outputNames.contains(output.name)) output.monitorId,
      };
      bool like(({PanelEdge side, double thickness, Set<int> ids}) r) =>
          r.side == own.side && r.thickness == own.thickness;
      // The same monitors first: another plugin may have the same size.
      var at = all.indexWhere((r) => like(r) && setEquals(r.ids, ids));
      if (at < 0) at = all.indexWhere(like);
      if (at >= 0) all.removeAt(at);
    }
    return [
      for (final r in all)
        (
          side: r.side,
          thickness: r.thickness,
          outputNames: [
            for (final output in layout.outputs)
              if (r.ids.contains(output.monitorId)) output.name,
          ],
        ),
    ];
  }

  /// Whether the mobile shell has the built-in screens. Denial does not say
  /// it, but the scale that such a screen should have is missing then.
  static bool _mobile(DisplayLayout layout, Map<String, double> scales) =>
      layout.outputs.any(
        (output) =>
            ShellScale.forDesktop(output, scales, desktopPanels: true) != 1 &&
            ShellScale.forDesktop(output, scales, desktopPanels: false) == 1 &&
            !layout.shellMetrics.containsKey(output.monitorId),
      );

  @visibleForTesting
  void forget() {
    _settings = null;
    _layout = null;
    _given = {};
    _entering.clear();
    _slides.clear();
    _leaving.clear();
  }
}

/// Keeps the room right for as long as something listens.
final barsRoomProvider = Provider<void>((ref) {
  var asked = false;
  // After Denial itself, that also waits one step after a change.
  void later() {
    if (asked) return;
    asked = true;
    scheduleMicrotask(
      () => scheduleMicrotask(() {
        asked = false;
        if (ref.mounted) barsRoom._apply(ref);
      }),
    );
  }

  barsRoom._later = later;
  ref
    ..onDispose(() => barsRoom._later = null)
    ..listen(shellSettingsProvider, fireImmediately: true, (_, settings) {
      // What the shell reads when it starts is not a change of somebody.
      final status = ref.read(shellSettingsSyncStatusProvider);
      barsRoom._follow(
        settings,
        animate: status.phase == ShellSettingsSyncPhase.ready,
      );
      later();
    })
    ..listen(displayLayoutProvider, fireImmediately: true, (_, layout) {
      barsRoom._layout = layout;
      later();
    });
});
