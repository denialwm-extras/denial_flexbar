// SPDX-License-Identifier: GPL-3.0-only
import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bar_checks.dart';
import 'fakes.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('an upright bar stacks its parts, it is not turned', (
    tester,
  ) async {
    final desk = Desk(first: environment(side: PanelEdge.left, thickness: 48));
    await desk.show(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('licorice_flexbar.bar')),
        matching: find.byType(RotatedBox),
      ),
      findsNothing,
    );
    final hour = tester.getRect(find.text('14')),
        minute = tester.getRect(find.text('32'));
    expect(hour.bottom, lessThanOrEqualTo(minute.top));
    expect(hour.center.dx, closeTo(minute.center.dx, 1));
    final one = tester.getRect(desktop(1)), two = tester.getRect(desktop(2));
    expect(one.bottom, lessThanOrEqualTo(two.top));
  });

  testWidgets('the clock is in the middle of the monitor', (tester) async {
    // The last zone is short enough to leave the middle alone.
    final layout = BarLayout.initial.withEnabled('usage', false);
    for (final side in sides) {
      final desk = Desk(
        first: environment(side: side),
        options: layoutOf(layout),
      );
      await desk.show(tester);
      final center = tester.getRect(module('clock')).center;
      side.isHorizontal
          ? expect(center.dx, closeTo(monitor.width / 2, 1))
          : expect(center.dy, closeTo(monitor.height / 2, 1));
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('two graphics cards, no battery, no player', (tester) async {
    final desk = Desk(
      first: environment(thickness: 48),
      options: layoutOf(BarLayout.initial.withOption('usage', 'gpu', true)),
    );
    await desk.show(tester);
    expect(module('battery'), findsOneWidget);
    final before = tester.getSize(module('usage')).width;
    desk.container.read(desk.computer.gpuCell.notifier).set(const [
      GpuLoad(id: 'a', label: 'GPU 1'),
      GpuLoad(id: 'b', label: 'GPU 2'),
    ]);
    desk.container
        .read(desk.computer.batteryCell.notifier)
        .set(BatteryStatus.unknown);
    desk.container
        .read(desk.computer.mediaCell.notifier)
        .set(AsyncValue.data(MprisPlaybackState.unavailable()));
    await tester.pump();
    expect(tester.getSize(module('usage')).width, greaterThan(before));
    expect(module('battery'), findsNothing);
    // Many players have no track for a moment between two of them.
    expect(module('player'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(module('player'), findsNothing);
    checkBar(tester, desk);
  });

  testWidgets('a layout changes the bar at once', (tester) async {
    final desk = Desk();
    await desk.show(tester);
    desk.settings.setPluginOption(
      layoutOption.id,
      BarLayout.initial
          .withEnabled('usage', false)
          .move('clock', BarZone.start, 0)
          .encode(),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(module('usage'), findsNothing);
    expect(
      tester.getRect(module('clock')).left,
      lessThan(tester.getRect(module('tray')).left),
    );
    desk.settings.setPluginOption(layoutOption.id, 'broken');
    await tester.pump();
    expect(desk.layout, BarLayout.initial);
  });

  testWidgets('a part that is off takes no room and reads nothing', (
    tester,
  ) async {
    final desk = Desk(
      options: layoutOf(
        BarLayout.initial
            .withOption('usage', 'ram', false)
            .withEnabled('network', false),
      ),
    );
    await desk.show(tester);
    await tester.pump(const Duration(seconds: 6));
    expect((desk.memoryReads, desk.netReads, desk.batteryReads), (0, 0, 0));
    final wide = tester.getSize(module('usage')).width;
    desk.settings.setPluginOption(
      layoutOption.id,
      desk.layout
          .withOption('usage', 'temp', false)
          .withOption('usage', 'graph', false)
          .encode(),
    );
    // The others slide to their new places.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.getSize(module('usage')).width, lessThan(wide));
    desk.settings.setPluginOption(
      layoutOption.id,
      desk.layout
          .withOption('usage', 'cpu', false)
          .withOption('usage', 'gpu', false)
          .encode(),
    );
    await tester.pump();
    expect(module('usage'), findsNothing);
  });

  test('the surface and the work area follow the settings of Denial', () {
    const surface = FlexBarSurface(), area = FlexBarWorkArea();
    final hidden = environment(side: PanelEdge.hidden);
    expect(surface.place(hidden), isNull);
    expect(area.reserve(hidden.settings.layout), isNull);
    expect(surface.place(environment(outputs: ['TEST-2'])), isNull);
    expect(
      surface.place(environment(outputs: ['TEST-2'], monitorId: 2)),
      isNotNull,
    );
    final right = environment(
      side: PanelEdge.right,
      thickness: 48,
      origin: const Offset(1920, 0),
    );
    expect(
      surface.place(right)!.bounds,
      const Rect.fromLTWH(3840 - 48, 0, 48, 1080),
    );
    final reserved = area.reserve(right.settings.layout)!;
    expect((reserved.edge, reserved.thickness), (PanelEdge.right, 48));
    expect(area.reserve(environment(side: null).settings.layout), isNotNull);
    expect(surface.place(environment(fullscreen: true))!.visible, isFalse);
    expect(
      surface.place(environment(fullscreen: true, overview: true))!.visible,
      isTrue,
    );
    expect(surface.place(environment(locked: true))!.visible, isFalse);
  });

  testWidgets('a hidden bar reads and rebuilds nothing', (tester) async {
    final desk = Desk();
    await desk.show(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(desk.memoryReads, greaterThan(1));
    await desk.change(tester, environment(fullscreen: true));
    await tester.pump(const Duration(seconds: 1));
    final before = desk.memoryReads;
    await tester.pump(const Duration(seconds: 20));
    expect(desk.memoryReads, before);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await desk.change(tester, environment());
    await tester.pump(const Duration(seconds: 5));
    expect(desk.memoryReads, greaterThan(before));
  });

  testWidgets('a bar at rest draws no frame by itself', (tester) async {
    final off = BarLayout.initial.withEnabled('usage', false);
    final desk = Desk(options: layoutOf(off));
    await desk.show(tester);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
