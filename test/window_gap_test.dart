// SPDX-License-Identifier: GPL-3.0-only
/// The gap between the bar and the windows.
library;

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/state/bars_room.dart';
import 'package:licorice_flexbar/state/window_gap.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const _sides = [
  PanelEdge.top,
  PanelEdge.bottom,
  PanelEdge.left,
  PanelEdge.right,
];

/// The layout that Denial makes of the reservations: the first is the bar, the
/// others are beside it.
DisplayLayout displays(
  ShellSurfaceEnvironment environment, {
  List<ShellWorkArea> areas = const [FlexBarWorkArea(), FlexBarWorkGap()],
  List<DisplayOutput>? outputs,
  List<EdgeReservation> others = const [],
}) {
  final layout = environment.settings.layout;
  final all = [for (final area in areas) ?area.reserve(layout)];
  final bar = all.firstOrNull;
  return DisplayLayout(
    epoch: 1,
    globalOrigin: Offset.zero,
    logicalSize: environment.output.logicalRect.size,
    pixelSize: environment.output.pixelSize,
    engineScale: environment.output.scale,
    tickerMonitorId: 1,
    systemBarMonitorId: bar == null ? -1 : 1,
    systemBarSide: bar?.edge ?? PanelEdge.hidden,
    systemBarThickness: bar?.thickness ?? 0,
    maximizePadding: layout.maximizePadding,
    outputs: outputs ?? [environment.output],
    edgeReservations: [
      for (final other in all.skip(1))
        EdgeReservation(
          side: other.edge,
          thickness: other.thickness,
          monitorIds: const [1],
        ),
      ...others,
    ],
  );
}

/// The free pixels between [bar] on [side] and [window].
double gap(PanelEdge side, Rect bar, Rect window) => switch (side) {
  PanelEdge.bottom => bar.top - window.bottom,
  PanelEdge.left => window.left - bar.right,
  PanelEdge.right => bar.left - window.right,
  _ => window.top - bar.bottom,
};

/// A desktop without pictures: windows, a bar and the core.
class Room {
  Room(
    WidgetTester tester, {
    PanelEdge side = PanelEdge.top,
    List<DenialWindow> windows = const [],
    DisplayLayout? layout,
  }) {
    all = {for (final window in windows) window.windowId: window};
    shell = Shell(_state());
    screens = Displays(layout ?? displays(environment(side: side)));
    settings = Settings(environment(side: side).settings.layout);
    core.onPlaced = (id, content) => put(appWindow(id, rect: content));
    container = ProviderContainer.test(
      overrides: [
        denialBridgeProvider.overrideWithValue(core),
        shellControllerProvider.overrideWith(() => shell),
        displayLayoutProvider.overrideWith(() => screens),
        shellSettingsProvider.overrideWith(() => settings),
      ],
    );
    bar = container.listen(windowGapProvider, (_, _) {});
    addTearDown(container.dispose);
  }

  late Map<int, DenialWindow> all;
  late final Shell shell;
  late final Displays screens;
  late final Settings settings;
  late final ProviderContainer container;
  late final ProviderSubscription<void> bar;
  final core = Core();
  int _sequence = 1;

  ShellState _state() => ShellState(
    windows: [...all.values],
    windowSnapshotSequence: 1,
    locked: false,
  );

  void put(DenialWindow window) {
    all[window.windowId] = window;
    shell.put(_state());
  }

  void drag(
    int id,
    DenialWindowPlacementPhase phase, [
    Rect rect = Rect.zero,
  ]) => core.events.add(
    DenialWindowPlacementEvent(
      sequence: _sequence++,
      windowId: id,
      contentRect: rect,
      monitorId: 1,
      workspaceId: 1,
      phase: phase,
      change: DenialWindowPlacementChange.move,
    ),
  );

  /// The bar goes where it is in [now].
  void move(ShellSurfaceEnvironment now) {
    settings.put(now.settings.layout);
    screens.put(displays(now));
  }

  Rect rect(int id) => all[id]!.geometry!;
}

Future<void> calm(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final side in _sides) {
    for (final padding in [0.0, 10.0, 22.0]) {
      for (final scale in [1.0, 1.5]) {
        test('${side.name}, $padding around windows, scale $scale: Denial '
            'keeps windows off the bar', () {
          final now = environment(
            side: side,
            thickness: 41,
            padding: padding,
            scale: scale,
          );
          final layout = displays(now);
          final bar = barBounds(now)!;
          final area = layout.workAreaOf(now.output);
          expect(gap(side, bar, area), padding < 10 ? 10 : padding);
          // The bar itself has not moved, for Denial either.
          expect(layout.systemBarRectFor(now.output), bar);
          expect(layout.systemBarThickness, 41);
        });
      }
    }
  }

  test('a hidden bar keeps nothing', () {
    final settings = environment(side: PanelEdge.hidden).settings.layout;
    expect(const FlexBarWorkArea().reserve(settings), isNull);
    expect(const FlexBarWorkGap().reserve(settings), isNull);
  });

  test('two bars, each with its gap', () {
    final now = environment(thickness: 41, padding: 0);
    final area = displays(
      now,
      others: const [
        EdgeReservation(side: PanelEdge.bottom, thickness: 48, monitorIds: [1]),
        EdgeReservation(
          side: PanelEdge.bottom,
          thickness: 48 + leastWindowGap,
          monitorIds: [1],
        ),
      ],
    ).workAreaOf(now.output);
    expect(area, const Rect.fromLTRB(0, 51, 1920, 1080 - 58));
  });

  group('where a window goes', () {
    const screen = Rect.fromLTWH(0, 0, 1920, 1080);
    const area = Rect.fromLTRB(60, 50, 1860, 1030);
    BarredScreen on(Set<PanelEdge> bars) =>
        (output: screen, area: area, bars: bars);
    Rect clear(Rect frame, Set<PanelEdge> bars, {bool shrink = true}) =>
        clearOfBars(frame, [on(bars)], shrink: shrink);

    test('it stays where it is beside the bar', () {
      const away = Rect.fromLTWH(300, 50, 800, 600);
      expect(clear(away, {PanelEdge.top}), away);
      // An edge without a bar is free to use.
      const low = Rect.fromLTWH(-200, 700, 800, 600);
      expect(clear(low, {PanelEdge.top}), low);
    });

    test('it moves only away from the bar', () {
      const frame = Rect.fromLTWH(-5, -5, 800, 600);
      expect(clear(frame, {PanelEdge.top}).topLeft, const Offset(-5, 50));
      expect(clear(frame, {PanelEdge.left}).topLeft, const Offset(60, -5));
      const end = Rect.fromLTWH(1200, 500, 800, 600);
      expect(
        clear(end, {PanelEdge.bottom}).bottomRight,
        const Offset(2000, 1030),
      );
      expect(
        clear(end, {PanelEdge.right}).bottomRight,
        const Offset(1860, 1100),
      );
    });

    test('a window larger than the room gets as large as the room', () {
      const frame = Rect.fromLTWH(0, 0, 1000, 1080);
      const fits = Rect.fromLTRB(0, 50, 1000, 1030);
      for (final bars in [
        {PanelEdge.top},
        {PanelEdge.bottom},
        {PanelEdge.top, PanelEdge.bottom},
      ]) {
        expect(clear(frame, bars), fits, reason: '$bars');
      }
      // An app that does not want to be smaller leaves the bar free.
      expect(clear(frame, {PanelEdge.top}, shrink: false).top, 50);
      expect(clear(frame, {PanelEdge.bottom}, shrink: false).bottom, 1030);
    });

    test('between two monitors it takes the shorter way', () {
      const right = Rect.fromLTWH(1920, 0, 1920, 1080);
      final screens = <BarredScreen>[
        on({PanelEdge.right}),
        (output: right, area: right.deflate(10), bars: {}),
      ];
      // Most of it is on the right one, and it reaches over the bar.
      expect(
        clearOfBars(const Rect.fromLTWH(1880, 300, 800, 600), screens),
        const Rect.fromLTWH(1930, 300, 800, 600),
      );
      // Most of it is on the monitor with the bar.
      expect(
        clearOfBars(const Rect.fromLTWH(1400, 300, 800, 600), screens),
        const Rect.fromLTWH(1060, 300, 800, 600),
      );
    });
  });

  testWidgets('a window that opens over the bar moves off it, on each side', (
    tester,
  ) async {
    for (final side in _sides) {
      final now = environment(side: side);
      final room = Room(tester, side: side);
      room.core.title = 30;
      final near = switch (side) {
        PanelEdge.bottom => const Rect.fromLTWH(500, 470, 800, 600),
        PanelEdge.right => const Rect.fromLTWH(1110, 200, 800, 600),
        _ => const Rect.fromLTWH(10, 40, 800, 600),
      };
      room.put(appWindow(1, rect: near));
      await calm(tester);
      final content = room.rect(1);
      final frame = Rect.fromLTRB(
        content.left,
        content.top - 30,
        content.right,
        content.bottom,
      );
      expect(gap(side, barBounds(now)!, frame), 10, reason: side.name);
      expect(content.size, near.size, reason: side.name);
      expect(room.core.placed, hasLength(1), reason: side.name);
    }
  });

  testWidgets('a drag is left alone until the user lets go', (tester) async {
    final room = Room(
      tester,
      windows: [appWindow(1, rect: const Rect.fromLTWH(100, 300, 800, 600))],
    );
    await calm(tester);
    expect(room.core.placed, isEmpty);
    const over = Rect.fromLTWH(100, 5, 800, 600);
    room.drag(1, DenialWindowPlacementPhase.begin);
    room.drag(1, DenialWindowPlacementPhase.update, over);
    room.put(appWindow(1, rect: over));
    await calm(tester);
    expect(room.core.placed, isEmpty);
    room.drag(1, DenialWindowPlacementPhase.end, over);
    await calm(tester);
    expect(room.rect(1), const Rect.fromLTWH(100, 43, 800, 600));

    // The same drag again has the same end.
    room.drag(1, DenialWindowPlacementPhase.begin);
    room.put(appWindow(1, rect: over));
    room.drag(1, DenialWindowPlacementPhase.end, over);
    await calm(tester);
    expect(room.rect(1).top, 43);
  });

  testWidgets('a splash that opens in the middle stays there, and stays where '
      'the user drops it', (tester) async {
    for (final side in _sides) {
      final room = Room(tester, side: side);
      room.core.title = 30;
      room.put(appWindow(1, rect: const Rect.fromLTWH(640, 360, 640, 360)));
      await calm(tester);
      expect(room.core.placed, isEmpty, reason: side.name);
      const lower = Rect.fromLTWH(700, 500, 640, 360);
      room.drag(1, DenialWindowPlacementPhase.begin);
      room.drag(1, DenialWindowPlacementPhase.update, lower);
      room.drag(1, DenialWindowPlacementPhase.end, lower);
      room.put(appWindow(1, rect: lower));
      await calm(tester);
      expect(room.core.placed, isEmpty, reason: side.name);
      expect(room.rect(1), lower, reason: side.name);
    }
  });

  testWidgets('a dialog, and a window that fills the monitor without saying '
      'so, are left alone', (tester) async {
    final room = Room(
      tester,
      windows: [
        appWindow(1, rect: const Rect.fromLTWH(300, 200, 800, 600)),
        appWindow(2, rect: const Rect.fromLTWH(400, 10, 300, 200), parent: 1),
        appWindow(3, rect: const Rect.fromLTWH(0, 0, 1920, 1080)),
        appWindow(4, rect: const Rect.fromLTWH(0, 0, 1919, 1080)),
      ],
    );
    await calm(tester);
    expect(room.core.placed, isEmpty);
    // Only as wide as the monitor is not a game.
    room.put(appWindow(5, rect: const Rect.fromLTWH(0, 0, 1920, 600)));
    await calm(tester);
    expect(room.rect(5).top, 43);
  });

  testWidgets('a drop that Denial places itself stays as it is', (
    tester,
  ) async {
    final room = Room(tester);
    const over = Rect.fromLTWH(100, 0, 800, 600);
    room.drag(1, DenialWindowPlacementPhase.begin);
    room.put(appWindow(1, rect: over));
    room.drag(1, DenialWindowPlacementPhase.end, over);
    await tester.pump(const Duration(milliseconds: 60));
    room.put(appWindow(1, rect: over, maximized: true));
    await calm(tester);
    expect(room.core.placed, isEmpty);
  });

  testWidgets('maximized, fullscreen, minimized and tiled windows are not '
      'moved, and a restored one is', (tester) async {
    const over = Rect.fromLTWH(0, 0, 1920, 1080);
    final room = Room(
      tester,
      windows: [
        appWindow(1, rect: over, maximized: true),
        appWindow(2, rect: over, fullscreen: true),
        appWindow(3, rect: over, minimized: true),
        appWindow(4, rect: over),
      ],
    );
    room.core.tiled.add(4);
    await calm(tester);
    expect(room.core.placed, isEmpty);

    const small = Rect.fromLTWH(200, 0, 800, 600);
    for (final id in [1, 2, 3]) {
      room.put(appWindow(id, rect: small));
    }
    await calm(tester);
    for (final id in [1, 2, 3]) {
      expect(room.rect(id).top, 43, reason: '$id');
    }
    expect(room.rect(4), over);
  });

  testWidgets('an app that wants to be larger than the room leaves the bar '
      'free, and nobody asks again and again', (tester) async {
    for (final side in [PanelEdge.top, PanelEdge.bottom]) {
      final room = Room(tester, side: side);
      room.core.least = const Size(400, 1070);
      room.put(appWindow(1, rect: const Rect.fromLTWH(0, 0, 800, 1080)));
      await calm(tester);
      await calm(tester);
      final bar = barBounds(environment(side: side))!;
      expect(gap(side, bar, room.rect(1)), greaterThanOrEqualTo(10));
      expect(room.core.placed.length, lessThanOrEqualTo(2));
    }
    // An app that goes back every time.
    final room = Room(tester);
    const over = Rect.fromLTWH(0, 0, 800, 600);
    room.core.onPlaced = (id, _) {
      room.put(appWindow(id, rect: const Rect.fromLTWH(0, 1, 800, 600)));
      room.put(appWindow(id, rect: over));
    };
    room.put(appWindow(1, rect: over));
    for (var i = 0; i < 6; i++) {
      await calm(tester);
    }
    expect(room.core.placed, hasLength(1));
  });

  testWidgets('a bar that moves, or gets thicker, pushes the windows', (
    tester,
  ) async {
    final room = Room(
      tester,
      windows: [appWindow(1, rect: const Rect.fromLTWH(0, 300, 800, 600))],
    );
    await calm(tester);
    expect(room.core.placed, isEmpty);
    room.move(environment(side: PanelEdge.left));
    await calm(tester);
    expect(room.rect(1).left, 43);
    room.move(environment(side: PanelEdge.left, thickness: 60, padding: 22));
    await calm(tester);
    expect(room.rect(1).left, 82);
  });

  testWidgets('nothing is asked for windows that only change their picture, '
      'and nothing after the bar left', (tester) async {
    final room = Room(
      tester,
      windows: [appWindow(1, rect: const Rect.fromLTWH(0, 300, 800, 600))],
    );
    await calm(tester);
    final asked = room.core.questions;
    for (var i = 0; i < 5; i++) {
      room.put(appWindow(1, rect: const Rect.fromLTWH(0, 300, 800, 600)));
    }
    await calm(tester);
    expect(room.core.questions, asked);
    room.bar.close();
    await tester.pump(const Duration(milliseconds: 1));
    expect(room.core.events.hasListener, isFalse);
    room.put(appWindow(1));
    await calm(tester);
    expect(room.core.placed, isEmpty);
  });

  testWidgets('the bar on the screen looks after the windows, and not under a '
      'fullscreen app', (tester) async {
    final desk = Desk();
    await desk.show(tester);
    expect(desk.core.events.hasListener, isTrue);
    await desk.change(tester, environment(fullscreen: true));
    await tester.pump(const Duration(seconds: 1));
    expect(desk.core.events.hasListener, isFalse);
    expect(const FlexBarSurface().place(desk.now)!.visible, isFalse);
    await desk.change(tester, environment());
    expect(desk.core.events.hasListener, isTrue);
  });
}
