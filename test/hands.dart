// SPDX-License-Identifier: GPL-3.0-only
/// The input as Denial sends it. A notch of the wheel is a scroll of 120, and
/// two fingers on a touchpad are a pan with a start and an end.
library;

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:denial_flutter_sdk/actions.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// Lets a popup open or close.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
}

Future<void> wheelAt(WidgetTester tester, Offset at, double delta) async {
  final mouse = TestPointer(9, PointerDeviceKind.mouse)..hover(at);
  await tester.sendEventToBinding(mouse.scroll(Offset(0, delta)));
  await tester.pump();
}

Future<void> wheel(WidgetTester tester, Finder at, double delta) =>
    wheelAt(tester, tester.getCenter(at), delta);

/// The fingers move by [by], in some pieces.
Future<void> swipeAt(
  WidgetTester tester,
  Offset at,
  Offset by, {
  int pieces = 10,
}) async {
  final fingers = await tester.createGesture(kind: PointerDeviceKind.trackpad);
  await fingers.panZoomStart(at);
  for (var i = 1; i <= pieces; i++) {
    await fingers.panZoomUpdate(at, pan: by * (i / pieces));
    await tester.pump(const Duration(milliseconds: 8));
  }
  await fingers.panZoomEnd();
  await tester.pump();
}

Future<void> swipe(
  WidgetTester tester,
  Finder at,
  Offset by, {
  int pieces = 10,
}) => swipeAt(tester, tester.getCenter(at), by, pieces: pieces);

/// Inside of the cover of the player, away from its buttons.
const inPlayer = Offset(20, 16);

/// The shortcut "Open bar settings".
void openSettings(Desk desk) => const OpenBarSettings().invoke(
  ShellActionContext(services: desk.computer, monitorId: 1),
);
