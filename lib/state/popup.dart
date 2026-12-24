// SPDX-License-Identifier: GPL-3.0-only
/// Which popup is open, and next to what. The bar asks here and the surface
/// above the windows shows it: the bar's own surface is below them and is cut
/// at the edge of the bar.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/panels.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

enum BarPopupKind {
  player(360),
  usage(340),
  sound(320),
  network(300),
  bluetooth(320),
  notifications(360),
  power(232),
  updates(340),

  /// As wide as its columns.
  panel(double.infinity),
  tray(232),
  more(260),

  /// The menu of one item, or of the bar.
  menu(248),

  /// The windows of an app, as wide as their pictures.
  windows(double.infinity),

  /// The menu of an app.
  app(248),

  /// What can be chosen for one item.
  options(360),

  /// The screen to change the bar, in the middle of the monitor.
  customize(1000);

  const BarPopupKind(this.width);
  final double width;
}

/// In the place of an item: the screen to change the bar begins with the
/// Taskbar, or with adding one.
const taskbarPage = 'taskbar';

@immutable
class BarPopup {
  const BarPopup({
    required this.kind,
    required this.monitorId,
    this.bar = 0,
    this.side = PanelEdge.hidden,
    this.anchor,
    this.barEdge = 0,
    this.fused = false,
    this.corner = 0,
    this.cornerEnd,
    this.solidStart = true,
    this.solidEnd = true,
    this.round = popupNeck,
    this.item,
    this.passing = false,
  });

  final BarPopupKind kind;
  final int? monitorId;

  /// The number of the bar that it belongs to.
  final int bar;

  /// The side of the bar, and the item on it from the corner of the monitor.
  /// Without an item the popup is in the middle.
  final PanelEdge side;
  final Rect? anchor;

  /// Where the bar ends toward the desktop, on the axis across it.
  final double barEdge;

  /// Grows out of the bar, in place of standing beside it.
  final bool fused;

  /// The curve of the bar into the desktop, at its two ends. They are the
  /// same without a [cornerEnd].
  final double corner;
  final double? cornerEnd;

  /// Whether it can go all the way to an end of the free room: to the edge of
  /// the screen, or to a bar that it can join.
  final bool solidStart, solidEnd;

  /// The corners of a popup in this theme.
  final double round;

  /// The id of the item that a menu or the options are for, or the key of an
  /// app.
  final String? item;

  /// It opened under a pointer that rested, so it goes when the pointer does
  /// and leaves the keyboard where it is.
  final bool passing;

  /// Another popup in the same place.
  BarPopup to(BarPopupKind kind, {String? item, bool passing = false}) =>
      BarPopup(
        kind: kind,
        monitorId: monitorId,
        bar: bar,
        side: side,
        anchor: anchor,
        barEdge: barEdge,
        fused: fused,
        corner: corner,
        cornerEnd: cornerEnd,
        solidStart: solidStart,
        solidEnd: solidEnd,
        round: round,
        item: item,
        passing: passing,
      );

  /// The same popup beside or out of a bar that looks different now.
  BarPopup fit({
    required bool fused,
    required double corner,
    required double cornerEnd,
    required bool solidStart,
    required bool solidEnd,
    required double round,
  }) => BarPopup(
    kind: kind,
    monitorId: monitorId,
    bar: bar,
    side: side,
    anchor: anchor,
    barEdge: barEdge,
    fused: fused,
    corner: corner,
    cornerEnd: cornerEnd,
    solidStart: solidStart,
    solidEnd: solidEnd,
    round: round,
    item: item,
    passing: passing,
  );

  /// Whether [other] is the same one, which only stays now.
  bool stays(BarPopup other) =>
      other.passing &&
      !passing &&
      other.kind == kind &&
      other.item == item &&
      other.monitorId == monitorId &&
      other.bar == bar;

  /// The screen to change the bar, on the same monitor.
  /// [item] is the page to start with.
  BarPopup customize({String? item}) => BarPopup(
    kind: BarPopupKind.customize,
    monitorId: monitorId,
    bar: bar,
    item: item,
  );
}

final barPopup = BarPopupController();

class BarPopupController extends ChangeNotifier {
  BarPopup? get popup => _popup;
  BarPopup? _popup;

  /// The bar that Customize bar showed last.
  int edited = 0;

  /// How long a passing popup waits for the pointer to come back.
  static const _away = Duration(milliseconds: 200);
  Timer? _leaving;

  /// The pointer is on a passing popup, or on what it belongs to.
  void stay() => _leaving?.cancel();

  /// The pointer left one of them.
  void leave() {
    _leaving?.cancel();
    if (_popup?.passing ?? false) _leaving = Timer(_away, close);
  }

  void _set(BarPopup? value) {
    _leaving?.cancel();
    if (identical(value, _popup)) return;
    _popup = value;
    notifyListeners();
  }

  void open(BarPopup popup) {
    barTip.hide();
    _set(popup);
  }

  void close() => _set(null);
}

/// The name of an item beside it, while the pointer or the focus is on it.
@immutable
class BarTip {
  const BarTip({required this.place, required this.lines});

  /// Where it stands. The kind says nothing here.
  final BarPopup place;
  final List<String> lines;
}

final barTip = BarTipController();

/// Shows the first name after a moment, and the one of a neighbor at once.
class BarTipController extends ChangeNotifier {
  static const wait = Duration(milliseconds: 500),
      near = Duration(milliseconds: 300);

  BarTip? get tip => _tip;
  BarTip? _tip;
  Object? _owner;
  Timer? _timer;
  bool _recent = false;

  /// [owner] is what the pointer is on. [make] runs when the time is over.
  void enter(Object owner, BarTip? Function() make) {
    _owner = owner;
    _timer?.cancel();
    if (_tip != null || _recent) return _show(make());
    _timer = Timer(wait, () => _show(make()));
  }

  /// The words changed while they show.
  void refresh(Object owner, BarTip? Function() make) {
    if (_owner == owner && _tip != null) _show(make());
  }

  void leave(Object owner) {
    if (_owner != owner) return;
    final showed = _tip != null;
    hide();
    if (!showed) return;
    _recent = true;
    _timer = Timer(near, () => _recent = false);
  }

  /// After a click, a turn of the wheel, or with a popup.
  void hide() {
    _timer?.cancel();
    _owner = null;
    _recent = false;
    _show(null);
  }

  void _show(BarTip? tip) {
    if (tip == null && _tip == null) return;
    _tip = tip;
    notifyListeners();
  }
}

/// Where a popup is, and at which end it touches the edge of the monitor.
/// [neck] is the curve into the bar that has room at both ends.
typedef PopupPlace = ({
  Offset offset,
  bool flushStart,
  bool flushEnd,
  double neck,
});

/// Between a popup and the bar, or the edge of the monitor.
const popupGap = 8.0;

/// The curve that joins a popup to the bar.
const popupNeck = 19.0;

/// What a panel in the middle leaves free at each side of the monitor. Beside
/// one bar it is in the middle of the monitor, and with more of them in the
/// middle of what they leave.
EdgeInsets panelRoom(EdgeInsets taken) {
  final bars = [taken.left, taken.top, taken.right, taken.bottom];
  if (bars.where((bar) => bar > 0).length > 1) {
    return taken + const EdgeInsets.all(popupGap);
  }
  double room(double a, double b) => max(2 * popupGap, max(a, b) + popupGap);
  return EdgeInsets.symmetric(
    horizontal: room(taken.left, taken.right),
    vertical: room(taken.top, taken.bottom),
  );
}

/// Puts a popup of [size] beside the bar, in the middle of its item, inside a
/// monitor of [screen]. The bars leave it the room inside of [taken]. All of
/// its edges are on device pixels when the ones of the bar are, so that the
/// bar and the popup join without a seam.
PopupPlace placePopup({
  required PanelEdge side,
  required Rect? anchor,
  required double barEdge,
  required bool fused,
  required Size size,
  required Size screen,
  EdgeInsets taken = EdgeInsets.zero,
  double corner = 0,
  double? cornerEnd,
  bool solidStart = true,
  bool solidEnd = true,
  double round = popupNeck,
  double pixel = 1,
}) {
  double snap(double v) => (v / pixel).roundToDouble() * pixel;
  final free = (anchor == null ? panelRoom(taken) : taken).deflateRect(
    Offset.zero & screen,
  );
  if (anchor == null) {
    return (
      offset: Offset(
        snap(max(free.left, free.center.dx - size.width / 2)),
        snap(max(free.top, free.center.dy - size.height / 2)),
      ),
      flushStart: false,
      flushEnd: false,
      neck: 0,
    );
  }
  final horizontal = side.isHorizontal || side == PanelEdge.hidden;
  final from = horizontal ? free.left : free.top;
  final to = horizontal ? free.right : free.bottom;
  final extent = horizontal ? size.width : size.height;
  final middle = horizontal ? anchor.center.dx : anchor.center.dy;
  var along = snap(middle - extent / 2);
  var flushStart = false, flushEnd = false, neck = popupNeck;
  if (fused) {
    // Too near to the end, the popup goes all the way to the edge and covers
    // the curve of the bar.
    final last = cornerEnd ?? corner;
    double least(bool solid, double corner) =>
        solid ? max(round, corner + popupGap) : popupGap;
    if (along < from + least(solidStart, corner)) {
      along = snap(solidStart ? from : from + popupGap);
      flushStart = solidStart;
    } else if (along + extent > to - least(solidEnd, last)) {
      along = max(from, snap(solidEnd ? to - extent : to - extent - popupGap));
      flushEnd = solidEnd;
    }
    // The two curves never cross.
    if (!flushStart) neck = min(neck, along - from - corner);
    if (!flushEnd) neck = min(neck, to - along - extent - last);
    neck = max0(neck);
  } else {
    final first = from + popupGap, last = to - extent - popupGap;
    along = snap(
      last < first
          ? from + max0(to - from - extent) / 2
          : along.clamp(first, last),
    );
  }
  final gap = fused ? 0 : popupGap;
  final across = switch (side) {
    PanelEdge.top || PanelEdge.hidden || PanelEdge.left => barEdge + gap,
    PanelEdge.bottom => barEdge - gap - size.height,
    PanelEdge.right => barEdge - gap - size.width,
  };
  return (
    offset: horizontal
        ? Offset(along, snap(across))
        : Offset(snap(across), along),
    flushStart: flushStart,
    flushEnd: flushEnd,
    neck: neck,
  );
}

double max0(double value) => value < 0 ? 0 : value;

/// The items that have no room on a bar of a monitor, for the More popup.
final barHidden = BarHidden();

class BarHidden extends ChangeNotifier {
  final _items = <(int, int), List<String>>{};
  List<String> of(int? monitorId, [int bar = 0]) =>
      _items[(monitorId, bar)] ?? const [];

  /// The bar calls this while it builds, so the news waits for its end.
  void update(int monitorId, List<String> items, [int bar = 0]) {
    if (listEquals(of(monitorId, bar), items)) return;
    _items[(monitorId, bar)] = items;
    scheduleMicrotask(notifyListeners);
  }
}
