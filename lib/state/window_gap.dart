// SPDX-License-Identifier: GPL-3.0-only
/// The gap between the bars and the windows. Denial keeps it for the windows
/// that it places. A window that the user or an app places is moved here,
/// when it opens or after the user lets go of it.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/platform.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bars.dart';

/// A monitor, the area that is free on it, and the edges that have a bar.
typedef BarredScreen = ({Rect output, Rect area, Set<PanelEdge> bars});

List<BarredScreen> barredScreens(
  DisplayLayout layout,
  ShellSettings settings,
) => [
  for (final output in layout.outputs)
    if (!output.inputOnly)
      (
        output: output.logicalRect,
        area: _whole(layout.workAreaOf(output)),
        bars: {
          ...barsOn(
            settings,
            output.name,
            main: output.monitorId == layout.mainOutput?.monitorId,
          ).keys,
        },
      ),
];

/// Denial places windows on whole pixels.
Rect _whole(Rect area) => Rect.fromLTRB(
  area.left.ceilToDouble(),
  area.top.ceilToDouble(),
  area.right.floorToDouble(),
  area.bottom.floorToDouble(),
);

/// Where a window at [frame] has to be to leave every bar free. It is [frame]
/// itself when nothing is in the way. The window only gets smaller when it
/// does not fit beside the bar, and never without [shrink].
Rect clearOfBars(Rect frame, List<BarredScreen> screens, {bool shrink = true}) {
  BarredScreen? home;
  var most = 0.0;
  for (final screen in screens) {
    final shared = _shared(frame, screen.output);
    if (shared > most) (home, most) = (screen, shared);
  }
  if (home == null) return frame;
  var next = _inside(frame, home, shrink);
  for (final screen in screens) {
    if (screen == home ||
        screen.bars.isEmpty ||
        _shared(next, screen.output) == 0) {
      continue;
    }
    // It only reaches into this monitor: the shorter way is the better one,
    // on to the free area or back to its own monitor.
    final there = _inside(next, screen, shrink);
    if (there == next) continue;
    final back = _backTo(next, home, screen.output);
    next = back != null && _way(next, back) < _way(next, there) ? back : there;
  }
  return next;
}

/// A game that fills the monitor by its size alone does not say fullscreen. A
/// scale like 1.5 can leave it a pixel short.
bool _coversMonitor(Rect content, List<BarredScreen> screens) =>
    screens.any((screen) {
      final whole = screen.output.deflate(1);
      return content.left <= whole.left &&
          content.top <= whole.top &&
          content.right >= whole.right &&
          content.bottom >= whole.bottom;
    });

double _shared(Rect a, Rect b) {
  final both = a.intersect(b);
  return both.width <= 0 || both.height <= 0 ? 0 : both.width * both.height;
}

double _way(Rect from, Rect to) => (to.topLeft - from.topLeft).distance;

Rect _inside(Rect frame, BarredScreen screen, bool shrink) {
  final (:output, :area, :bars) = screen;
  final (left, width) = _along(
    frame.left,
    frame.width,
    area.left,
    area.right,
    before: bars.contains(PanelEdge.left),
    after: bars.contains(PanelEdge.right),
    shrink: shrink,
  );
  final (top, height) = _along(
    frame.top,
    frame.height,
    area.top,
    area.bottom,
    before: bars.contains(PanelEdge.top),
    after: bars.contains(PanelEdge.bottom),
    shrink: shrink,
  );
  return Rect.fromLTWH(left, top, width, height);
}

/// The start and the length of a window on one axis.
(double, double) _along(
  double start,
  double length,
  double from,
  double to, {
  required bool before,
  required bool after,
  required bool shrink,
}) {
  final hitsBefore = before && start < from;
  final hitsAfter = after && start + length > to;
  if (!hitsBefore && !hitsAfter) return (start, length);
  final next = shrink ? min(length, to - from) : length;
  if (hitsBefore || before && to - next < from) return (from, next);
  return (to - next, next);
}

/// [frame] moved off the monitor [other], to the side of [home].
Rect? _backTo(Rect frame, BarredScreen home, Rect other) {
  final own = home.output, area = home.area;
  if (own.left >= other.right) {
    return frame.shift(Offset(area.left - frame.left, 0));
  }
  if (own.right <= other.left) {
    return frame.shift(Offset(area.right - frame.right, 0));
  }
  if (own.top >= other.bottom) {
    return frame.shift(Offset(0, area.top - frame.top));
  }
  if (own.bottom <= other.top) {
    return frame.shift(Offset(0, area.bottom - frame.bottom));
  }
  return null;
}

/// One for all bars. It runs while a bar is on a screen.
final windowGapProvider = Provider.autoDispose<void>((ref) {
  final keeper = _WindowGap(ref);
  ref.onDispose(keeper.dispose);
});

class _WindowGap {
  _WindowGap(this._ref) {
    _moves = _bridge.windowEvents.listen(_moved);
    _ref.listen(
      shellControllerProvider.select((shell) => shell.openAppWindows),
      (_, windows) => _look(windows),
      fireImmediately: true,
    );
    _ref.listen(displayLayoutProvider, (_, _) {
      _tried.clear();
      _later(_seen.keys);
    });
  }

  /// Denial places a window that is dropped on an edge of the screen itself.
  /// This is long enough to see that.
  static const _calm = Duration(milliseconds: 150);

  final Ref _ref;
  late final DenialBridge _bridge = _ref.read(denialBridgeProvider);
  late final StreamSubscription<DenialWindowEvent> _moves;
  Timer? _timer;
  bool _gone = false;

  /// The windows by id: where they were at the last look, the ones in the
  /// hand of the user, and the ones to check.
  final _seen = <int, (Rect, bool)>{};
  final _held = <int>{};
  final _waiting = <int>{};

  /// What was asked last. An app can refuse, and asking again and again would
  /// be a fight.
  final _tried = <int, Rect>{};

  void dispose() {
    _gone = true;
    _timer?.cancel();
    _moves.cancel();
  }

  /// A dialog belongs to its window, and is where Denial or the app wants it.
  static bool _placedFreely(DenialWindow window) =>
      !window.minimized &&
      !window.maximized &&
      !window.fullscreen &&
      window.transientParentObjectId == null;

  /// Where the content of a window is on the screen. Its content rectangle is
  /// not that: it is inside of the picture of the window, so mostly at 0, 0.
  static Rect? _placeOf(DenialWindow window) => window.geometry;

  void _look(List<DenialWindow> windows) {
    final open = {for (final window in windows) window.windowId};
    _seen.removeWhere((id, _) => !open.contains(id));
    _tried.removeWhere((id, _) => !open.contains(id));
    _held.retainAll(open);
    _waiting.retainAll(open);
    final changed = <int>[];
    for (final window in windows) {
      final place = _placeOf(window);
      if (place == null) continue;
      final now = (place, _placedFreely(window));
      if (_seen[window.windowId] == now) continue;
      _seen[window.windowId] = now;
      if (now.$2) changed.add(window.windowId);
    }
    _later(changed);
  }

  void _moved(DenialWindowEvent event) {
    if (event is! DenialWindowPlacementEvent) return;
    if (event.phase != DenialWindowPlacementPhase.end) {
      _held.add(event.windowId);
      return;
    }
    _held.remove(event.windowId);
    _tried.remove(event.windowId);
    _later([event.windowId]);
  }

  void _later(Iterable<int> ids) {
    if (ids.isEmpty) return;
    _waiting.addAll(ids);
    _timer?.cancel();
    _timer = Timer(_calm, () {
      final ready = _waiting.difference(_held);
      _waiting.clear();
      for (final id in ready) {
        unawaited(_check(id));
      }
    });
  }

  DenialWindow? _free(int id) {
    if (_gone || _held.contains(id)) return null;
    for (final window in _ref.read(shellControllerProvider).openAppWindows) {
      if (window.windowId == id) return _placedFreely(window) ? window : null;
    }
    return null;
  }

  Future<void> _check(int id) async {
    final layout = _ref.read(displayLayoutProvider);
    final window = _free(id);
    if (layout == null || window == null) return;
    final screens = barredScreens(layout, _ref.read(shellSettingsProvider));
    if (screens.every((screen) => screen.bars.isEmpty)) return;

    // Denial alone knows the title bar around the content, and refuses for a
    // window that it places itself.
    final content = _placeOf(window);
    if (content == null || _coversMonitor(content, screens)) return;
    final asked = await _bridge.resolveWindowPlace(
      window,
      DenialWindowPlace.free(content),
    );
    final still = _free(id);
    if (asked.refused || still == null || _placeOf(still) != content) return;
    final frame = Rect.fromLTRB(
      content.left - (asked.contentRect.left - asked.frame.left),
      content.top - (asked.contentRect.top - asked.frame.top),
      content.right + (asked.frame.right - asked.contentRect.right),
      content.bottom + (asked.frame.bottom - asked.contentRect.bottom),
    );
    final next = clearOfBars(frame, screens);
    if (next == frame) {
      _tried.remove(id);
      return;
    }
    if (_tried[id] == next) return;
    _tried[id] = next;
    final placed = await _bridge.placeWindow(
      window,
      DenialWindowPlace.free(next),
    );
    // The app can want to be larger than the room.
    final again = _free(id);
    if (placed.refused || again == null) return;
    final moved = clearOfBars(placed.frame, screens, shrink: false);
    if (moved != placed.frame) {
      await _bridge.placeWindow(again, DenialWindowPlace.free(moved));
    }
  }
}
