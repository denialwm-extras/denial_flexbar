// SPDX-License-Identifier: GPL-3.0-only
/// How the bars of one monitor meet. The ones at the top and at the bottom go
/// from side to side, and the ones at the sides stand between them.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'options.dart';
import 'space.dart';
import 'state/bars.dart';
import 'state/popup.dart';

/// What a bar finds at one of its ends.
enum BarMeeting {
  /// The edge of the screen.
  screen,

  /// Another bar, and the two look like one shape.
  joined,

  /// Another bar that it touches without a curve.
  touching,

  /// Another bar, with room between the two.
  apart,
}

@immutable
class BarEnd {
  const BarEnd(this.meeting, {this.thickness = 0, this.hug = 0});
  final BarMeeting meeting;

  /// The thickness of the other bar.
  final double thickness;

  /// The curve into the desktop at this end.
  final double hug;

  /// Whether a popup can go all the way to this end.
  bool get solid =>
      meeting == BarMeeting.screen || meeting == BarMeeting.joined;

  /// How far a bar at the side of the screen, with this [margin], stays away.
  double inset(double margin) =>
      meeting == BarMeeting.apart ? max(0, popupGap - margin) : 0;

  @override
  bool operator ==(Object other) =>
      other is BarEnd &&
      other.meeting == meeting &&
      other.thickness == thickness &&
      other.hug == hug;
  @override
  int get hashCode => Object.hash(meeting, thickness, hug);
}

typedef BarEnds = ({BarEnd start, BarEnd end});

/// What the others have to know about how a bar looks.
typedef _Face = ({bool straight, bool opaque, double hug});

_Face _faceOf(ShellSettings settings, ShellThemeData theme, double thickness) {
  final background = readBackground(settings), style = readStyle(settings);
  final straight = style.straight || background == BarBackground.none;
  final opaque = switch (background) {
    BarBackground.system => theme.effectivePanelOpacity > 0.995,
    BarBackground.own => opacityOption.read(settings) > 99.5,
    BarBackground.none => false,
  };
  return (
    straight: straight,
    opaque: opaque,
    hug: straight && opaque
        ? BarSpace.hugOf(style, readBarCorners(settings), theme, thickness)
        : 0,
  );
}

/// The two ends of the bar on [side], next to the other [bars] of the same
/// monitor.
BarEnds barEnds(
  ShellSettings settings,
  ShellThemeData theme, {
  required PanelEdge side,
  required Map<PanelEdge, BarPlace> bars,
}) {
  _Face face(BarPlace bar) =>
      _faceOf(settingsOfBar(settings, bar.number), theme, bar.thickness);
  final own = switch (bars[side]) {
    final bar? => face(bar),
    null => (straight: true, opaque: false, hug: 0.0),
  };
  BarEnd end(PanelEdge at) {
    final bar = bars[at];
    if (bar == null) return BarEnd(BarMeeting.screen, hug: own.hug);
    final other = face(bar);
    final meeting = !own.straight || !other.straight
        ? BarMeeting.apart
        : own.opaque && other.opaque
        ? BarMeeting.joined
        : BarMeeting.touching;
    return BarEnd(
      meeting,
      thickness: bar.thickness,
      hug: meeting == BarMeeting.joined ? min(own.hug, other.hug) : 0,
    );
  }

  return side.isHorizontal || side == PanelEdge.hidden
      ? (start: end(PanelEdge.left), end: end(PanelEdge.right))
      : (start: end(PanelEdge.top), end: end(PanelEdge.bottom));
}

BarEnds watchBarEnds(
  BuildContext context,
  WidgetRef ref, {
  required PanelEdge side,
  required Map<PanelEdge, BarPlace> bars,
}) {
  final theme = ShellTheme.of(context);
  return ref.watch(
    shellSettingsProvider.select(
      (settings) => barEnds(settings, theme, side: side, bars: bars),
    ),
  );
}

/// How solid a popup of the bar with these [settings] is, and the Media panel
/// and the Task Manager too: as that bar. Without a background the bar says
/// nothing, so there it is as Denial's own panels.
double popupOpacity(ShellSettings settings, ShellThemeData theme) {
  if (!seeThroughOption.read(settings)) return 1;
  // An item gets a background of its own on a clear bar, and a popup does not.
  final opacity = readBackground(settings) == BarBackground.own
      ? max(leastPopupOpacity, opacityOption.read(settings) / 100)
      : theme.effectivePanelOpacity;
  // From where the bar is solid too.
  return opacity > 0.995 ? 1 : opacity.clamp(0.0, 1.0);
}

/// For a bar with its own opacity, which goes down to nothing.
const leastPopupOpacity = 0.4;

/// Whether a popup grows out of the bar with these [settings]. Both parts have
/// the same solid color, or there is a seam between them.
bool joinsBar(ShellSettings settings, ShellThemeData theme) {
  final face = _faceOf(settings, theme, 0);
  return face.straight && face.opaque && popupOpacity(settings, theme) == 1;
}

/// The settings of the bar that the Task Manager looks like. It stays open far
/// from any bar, so it is the first one that is on.
ShellSettings settingsOfFirstBar(ShellSettings settings) => settingsOfBar(
  settings,
  readBars(settings).where((bar) => bar.on).firstOrNull?.number ?? 0,
);

/// What the bars take from each side of a monitor.
EdgeInsets takenBy(Map<PanelEdge, BarPlace> bars) => EdgeInsets.fromLTRB(
  bars[PanelEdge.left]?.thickness ?? 0,
  bars[PanelEdge.top]?.thickness ?? 0,
  bars[PanelEdge.right]?.thickness ?? 0,
  bars[PanelEdge.bottom]?.thickness ?? 0,
);
