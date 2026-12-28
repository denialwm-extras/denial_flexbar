// SPDX-License-Identifier: GPL-3.0-only
// A long title passes by without a frame at every refresh of the monitor.
import 'package:licorice_flexbar/modules/media.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget line(String text, {bool moving = true, bool shown = true}) =>
      MaterialApp(
        home: TickerMode(
          enabled: shown,
          child: Center(
            child: SizedBox(
              width: 60,
              child: MovingText(
                text,
                style: const TextStyle(fontSize: 10),
                scaler: TextScaler.noScaling,
                pixel: 0.5,
                moving: moving,
              ),
            ),
          ),
        ),
      );
  const long = 'A title that is much longer than its box';
  MovingTextState state(WidgetTester tester) =>
      tester.state(find.byType(MovingText));

  testWidgets('asks for no frame while it waits, then one for each pixel', (
    tester,
  ) async {
    await tester.pumpWidget(line(long));
    await tester.pump(const Duration(milliseconds: 500));
    expect(state(tester).isMoving, isTrue);
    expect(SchedulerBinding.instance.transientCallbackCount, 0);

    var painted = 0;
    // A monitor of 250 Hz for one second of the wait and one of the way.
    for (var i = 0; i < 250; i++) {
      await tester.binding.delayed(const Duration(milliseconds: 4));
      if (!tester.binding.hasScheduledFrame) continue;
      painted++;
      await tester.pump();
    }
    expect(painted, 0);
    await tester.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 250; i++) {
      await tester.binding.delayed(const Duration(milliseconds: 4));
      if (!tester.binding.hasScheduledFrame) continue;
      painted++;
      await tester.pump();
    }
    // 30 logical pixels a second, 2 device pixels each.
    expect(painted, closeTo(60, 3));
  });

  testWidgets('stands still when paused, short, held or out of sight', (
    tester,
  ) async {
    await tester.pumpWidget(line(long, moving: false));
    expect(state(tester).isMoving, isFalse);
    await tester.pumpWidget(line('Short'));
    expect(state(tester).isMoving, isFalse);
    await tester.pumpWidget(line(long, shown: false));
    expect(state(tester).isMoving, isFalse);
    await tester.pumpWidget(line(long));
    expect(state(tester).isMoving, isTrue);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(MovingText)));
    await tester.pump();
    expect(state(tester).isMoving, isFalse);
    await mouse.moveTo(Offset.zero);
    await tester.pump();
    expect(state(tester).isMoving, isTrue);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox());
  });
}
