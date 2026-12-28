// SPDX-License-Identifier: GPL-3.0-only
/// A bar that comes and goes. SPEC 21.7.
library;

import 'package:licorice_flexbar/bar.dart';
import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/state/bars.dart';
import 'package:licorice_flexbar/state/bars_room.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'hands.dart';

Map<String, Object> bar(int number, PanelEdge side) => {
  barKey(number, barStateOption.id): 'on',
  if (number > 0) barKey(number, 'licorice_flexbar.side'): side.name,
};

void main() {
  setUpAll(loadFonts);

  Finder of(int number) => find.descendant(
    of: find.byKey(
      ValueKey('licorice_flexbar.bar${number == 0 ? '' : '_${number + 1}'}'),
    ),
    matching: find.byType(FlexBar),
  );
  void turn(Desk desk, int number, bool on) => desk.settings.setPluginOption(
    barKey(number, barStateOption.id),
    on ? 'on' : 'off',
  );

  for (final side in [PanelEdge.bottom, PanelEdge.left, PanelEdge.right]) {
    testWidgets('it comes over the ${side.name} edge and goes there', (
      tester,
    ) async {
      final desk = Desk(
        first: environment(thickness: 40),
        options: bar(1, side),
      );
      await desk.show(tester);
      // Not when the shell starts.
      final home = tester.getRect(of(1));
      expect(home, barBounds(desk.now, 1));
      double out() {
        final at = tester.getRect(of(1));
        return (at.topLeft - home.topLeft).distance;
      }

      Offset way() {
        final d = tester.getRect(of(1)).topLeft - home.topLeft;
        return d / d.distance;
      }

      final thickness = side.isHorizontal ? home.height : home.width;
      turn(desk, 1, false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(out(), inExclusiveRange(0, thickness));
      expect(way(), switch (side) {
        PanelEdge.bottom => const Offset(0, 1),
        PanelEdge.left => const Offset(-1, 0),
        _ => const Offset(1, 0),
      });
      expect(barsRoom.waits, isTrue);
      expect(barsRoom.reserve(2, desk.settings.state.layout), isNotNull);
      await tester.pump(const Duration(milliseconds: 90));
      await tester.pump();
      expect(barsRoom.waits, isFalse);
      expect(barsRoom.reserve(2, desk.settings.state.layout), isNull);
      expect(of(1), findsNothing);

      turn(desk, 1, true);
      // The windows go at once.
      await tester.pump();
      expect(barsRoom.reserve(2, desk.settings.state.layout), isNotNull);
      expect(out(), closeTo(thickness, .01));
      await tester.pump(const Duration(milliseconds: 60));
      expect(out(), inExclusiveRange(0, thickness));
      await tester.pump(const Duration(milliseconds: 150));
      expect(out(), 0);
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('a bar that turns back halfway stays', (tester) async {
    final desk = Desk(options: bar(1, PanelEdge.bottom));
    await desk.show(tester);
    final home = tester.getRect(of(1));
    turn(desk, 1, false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    turn(desk, 1, true);
    await tester.pump();
    expect(barsRoom.waits, isFalse);
    await tester.pump(const Duration(milliseconds: 210));
    expect(tester.getRect(of(1)), home);
    turn(desk, 1, false);
    await settle(tester);
    expect(of(1), findsNothing);
  });

  testWidgets('with reduced motion, or unseen, it is there or not', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final desk = Desk(options: bar(1, PanelEdge.bottom));
    await desk.show(tester);
    final home = tester.getRect(of(1));
    turn(desk, 1, false);
    await tester.pump();
    expect(barsRoom.waits, isFalse);
    await tester.pump();
    expect(of(1), findsNothing);
    turn(desk, 1, true);
    await tester.pump();
    expect(tester.getRect(of(1)), home);
  });

  testWidgets('over a fullscreen app nothing waits', (tester) async {
    final desk = Desk(
      first: environment(fullscreen: true),
      options: bar(1, PanelEdge.bottom),
    );
    await desk.show(tester);
    turn(desk, 1, false);
    await tester.pump();
    expect(barsRoom.waits, isFalse);
  });
}
