// SPDX-License-Identifier: GPL-3.0-only
/// The room that the bars keep, as it gets to the compositor: with the real
/// layout controller of Denial, and an invented compositor below it.
library;

import 'dart:async';

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/state/bars.dart';
import 'package:licorice_flexbar/state/bars_room.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/platform.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

const _ours = <ShellWorkArea>[
  FlexBarWorkArea(),
  FlexBarWorkGap(),
  FlexBarWorkGap2(),
  FlexBarWorkGap3(),
  FlexBarWorkGap4(),
];

/// The compositor: remembers what it was told, and reports it with each
/// change of the monitors.
class Wire implements DenialBridge {
  Wire(this.outputs);
  List<DisplayOutput> outputs;
  int main = 1;
  final layouts = StreamController<DisplayLayout>.broadcast();
  final calls = <String>[];
  var ready = Completer<void>()..complete();
  PanelEdge side = PanelEdge.hidden;
  List<int> ids = const [];
  double thickness = 0, padding = 10;
  List<EdgeReservation> told = const [];

  void plug(List<DisplayOutput> now, {int main = 1}) {
    outputs = now;
    this.main = main;
    List<int> there(List<int> ids) => [
      for (final id in ids)
        if (now.any((output) => output.monitorId == id)) id,
    ];
    ids = there(ids);
    told = [
      for (final r in told)
        EdgeReservation(
          side: r.side,
          thickness: r.thickness,
          monitorIds: there(r.monitorIds),
        ),
    ];
    layouts.add(layout);
  }

  DisplayLayout get layout => DisplayLayout(
    epoch: 1,
    globalOrigin: Offset.zero,
    logicalSize: const Size(5760, 1080),
    pixelSize: const Size(5760, 1080),
    engineScale: 1,
    tickerMonitorId: main,
    systemBarMonitorId: ids.firstOrNull ?? -1,
    systemBarMonitorIds: ids,
    systemBarSide: side,
    systemBarThickness: thickness,
    edgeReservations: told,
    maximizePadding: padding,
    outputs: outputs,
  );

  @override
  Stream<DisplayLayout> get displayLayouts => layouts.stream;

  @override
  Future<DisplayLayout?> getDisplayLayout() async {
    await ready.future;
    return layout;
  }

  @override
  Future<DisplayLayout?> configureSystemBar({
    required PanelEdge side,
    required List<int> monitorIds,
    required double systemBarThickness,
    required double maximizePadding,
    required List<EdgeReservation> reservations,
  }) async {
    this.side = side;
    ids = monitorIds;
    thickness = systemBarThickness;
    padding = maximizePadding;
    told = reservations;
    String text(PanelEdge side, double thickness, List<int> ids) =>
        '${side.name} ${thickness.round()} @${ids.join('+')}';
    calls.add(
      [
        if (side != PanelEdge.hidden)
          text(side, systemBarThickness, monitorIds),
        for (final r in reservations) text(r.side, r.thickness, r.monitorIds),
      ].join(', '),
    );
    return null;
  }

  @override
  Future<DisplayLayout?> configureOutputWorkArea({
    required int monitorId,
    double? systemBarThickness,
    double? maximizePadding,
    List<double> reservationThicknesses = const [],
  }) async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => invocation.isGetter
      ? const Stream<Never>.empty()
      : Completer<Never>().future;
}

/// What another plugin keeps free.
class Foreign implements ShellWorkArea {
  const Foreign(this.edge, this.thickness, [this.names = const []]);
  final PanelEdge edge;
  final double thickness;
  final List<String> names;
  @override
  ShellWorkAreaReservation? reserve(ShellLayoutSettings settings) =>
      ShellWorkAreaReservation(
        edge: edge,
        thickness: thickness,
        outputNames: names,
      );
}

DisplayOutput output(int id) =>
    environment(monitorId: id, origin: Offset(1920.0 * (id - 1), 0)).output;

/// The screen of a laptop, where the shell is larger.
const _panel = DisplayOutput(
  monitorId: 1,
  name: 'eDP-1',
  logicalRect: Rect.fromLTWH(0, 0, 1920, 1080),
  pixelSize: Size(1920, 1080),
  scale: 1,
  refreshRate: 60,
);

class _Scaled extends Settings {
  _Scaled(super.layout, super.first);
  @override
  ShellSettings build() {
    final all = super.build();
    return all.copyWith(
      appearance: all.appearance.copyWith(shellScales: {_panel.name: 1.5}),
    );
  }
}

/// Asks for the room as Denial does: one step after its layout settings
/// change, all plugins in the same order, and nothing on other changes.
class Host extends ConsumerStatefulWidget {
  const Host(this.areas, {super.key, this.mobile = false});
  final List<ShellWorkArea> areas;
  final bool mobile;
  @override
  ConsumerState<Host> createState() => _HostState();
}

class _HostState extends ConsumerState<Host> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(
      shellSettingsProvider.select((settings) => settings.layout),
      (_, layout) => _sync(layout),
      fireImmediately: true,
    );
  }

  void _sync(ShellLayoutSettings layout) => scheduleMicrotask(() {
    if (!mounted) return;
    final all = [for (final area in widget.areas) ?area.reserve(layout)];
    ref
        .read(displayLayoutProvider.notifier)
        .applyShellConfiguration(
          side: all.firstOrNull?.edge ?? PanelEdge.hidden,
          outputNames: all.firstOrNull?.outputNames ?? const [],
          systemBarThickness: all.firstOrNull?.thickness ?? 0,
          reservations: [
            for (final r in all.skip(1))
              (
                side: r.edge,
                thickness: r.thickness,
                outputNames: r.outputNames,
              ),
          ],
          maximizePadding: layout.maximizePadding,
          shellScales: ref.read(shellSettingsProvider).appearance.shellScales,
          desktopPanels: !widget.mobile,
        );
  });

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Bar [number] on a side.
Map<String, Object> bar(
  int number,
  PanelEdge side, {
  double thickness = 40,
  String monitors = '',
  BarState state = BarState.on,
}) => {
  barKey(number, 'licorice_flexbar.bar'): state.name,
  barKey(number, 'licorice_flexbar.side'): side.name,
  barKey(number, 'licorice_flexbar.monitors'): monitors,
  barKey(number, thicknessOption(horizontal: side.isHorizontal).id): thickness,
};

class Rig {
  Rig(this.tester, this.wire, this.settings);
  final WidgetTester tester;
  final Wire wire;
  final Settings settings;
  late final ProviderContainer container;
  String get now => wire.calls.isEmpty ? '' : wire.calls.last;

  Future<void> rest() async {
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
  }

  Future<void> set(Map<String, Object> options) async {
    options.forEach(settings.setPluginOption);
    await rest();
  }

  Future<void> put(ShellLayoutSettings Function(ShellLayoutSettings) to) async {
    settings.put(to(settings.state.layout));
    await rest();
  }

  Future<void> plug(List<int> ids, {int main = 1}) async {
    wire.plug([for (final id in ids) output(id)], main: main);
    await rest();
  }

  /// What is free on a monitor, as the core counts it.
  Rect area([int monitor = 1]) {
    final layout = container.read(displayLayoutProvider)!;
    return layout
        .workAreaOf(layout.outputs.firstWhere((o) => o.monitorId == monitor))
        .shift(Offset(-1920.0 * (monitor - 1), 0));
  }
}

Future<Rig> start(
  WidgetTester tester, {
  Map<String, Object> options = const {},
  ShellLayoutSettings layout = const ShellLayoutSettings(
    systemBarSide: PanelEdge.top,
    systemBarThickness: 40,
    maximizePadding: 10,
  ),
  List<ShellWorkArea> others = const [],
  List<int> monitors = const [1],
  bool barFirst = false,
  bool mobile = false,
  bool panel = false,
  Completer<void>? wait,
}) async {
  barsRoom.forget();
  addTearDown(barsRoom.forget);
  final wire = Wire([
    if (panel) _panel else for (final id in monitors) output(id),
  ]);
  if (wait != null) wire.ready = wait;
  final rig = Rig(
    tester,
    wire,
    panel ? _Scaled(layout, options) : Settings(layout, options),
  );
  rig.container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      denialBridgeProvider.overrideWithValue(wire),
      shellSettingsProvider.overrideWith(() => rig.settings),
    ],
  );
  final plugin = Consumer(
    builder: (context, ref, _) {
      ref.watch(barsRoomProvider);
      return const SizedBox.shrink();
    },
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: rig.container,
      child: Column(
        key: UniqueKey(),
        children: [
          if (barFirst) plugin,
          Host([..._ours, ...others], mobile: mobile),
          if (!barFirst) plugin,
        ],
      ),
    ),
  );
  await rig.rest();
  return rig;
}

void main() {
  testWidgets('the room goes with the main monitor', (tester) async {
    final rig = await start(tester, monitors: [1, 2]);
    expect(rig.now, 'top 40 @1, top 50 @1');
    await rig.plug([1, 2], main: 2);
    expect(rig.now, 'top 40 @2, top 50 @2');
    expect(rig.area(1).top, 0 + 10);
    expect(rig.area(2).top, 50);
    // Also when the main one is gone, and back.
    await rig.plug([1]);
    expect(rig.now, 'top 40 @1, top 50 @1');
    await rig.plug([1, 2], main: 2);
    expect(rig.now, 'top 40 @2, top 50 @2');
    // And Denial gets the same when it asks.
    await rig.put((layout) => layout.copyWith(maximizePadding: 22));
    expect(rig.now, 'top 40 @2, top 62 @2');
  });

  testWidgets('a bar on a monitor by name stays with it', (tester) async {
    final rig = await start(
      tester,
      monitors: [1, 2],
      layout: const ShellLayoutSettings(
        systemBarSide: PanelEdge.top,
        systemBarThickness: 40,
        maximizePadding: 10,
        systemBarOutputNames: ['TEST-2'],
      ),
      others: const [Foreign(PanelEdge.right, 90)],
    );
    expect(rig.now, 'top 40 @2, top 50 @2, right 90 @1');
    await rig.plug([1, 2], main: 2);
    expect(rig.now, startsWith('top 40 @2, top 50 @2, right 90'));
    await rig.plug([1]);
    expect(rig.now, 'right 90 @1', reason: 'not on another monitor');
    await rig.plug([1, 2]);
    expect(rig.now, 'top 40 @2, top 50 @2, right 90 @1');
  });

  testWidgets('one to four bars, on, off, larger and gone, at once and '
      'without a word about what others keep', (tester) async {
    const other = 'bottom 90 @1';
    final rig = await start(
      tester,
      others: const [Foreign(PanelEdge.bottom, 90)],
    );
    expect(rig.now, 'top 40 @1, top 50 @1, $other');
    Future<void> check(Map<String, Object> options, String ours) async {
      await rig.set(options);
      final want = [if (ours.isNotEmpty) ours, other].join(', ');
      expect(rig.now, want);
      // The next question of Denial gets the same answer.
      for (final count in [5, 6]) {
        await rig.put((layout) => layout.copyWith(workspaceCount: count));
      }
      expect(rig.now, want, reason: 'asked by Denial');
    }

    await check(
      bar(1, PanelEdge.bottom, thickness: 48),
      'top 40 @1, top 50 @1, bottom 58 @1',
    );
    await check(
      bar(2, PanelEdge.left, thickness: 56),
      'top 40 @1, top 50 @1, bottom 58 @1, left 66 @1',
    );
    await check(
      bar(3, PanelEdge.right),
      'top 40 @1, top 50 @1, bottom 58 @1, left 66 @1, right 50 @1',
    );
    await check(
      bar(2, PanelEdge.left, thickness: 60),
      'top 40 @1, top 50 @1, bottom 58 @1, left 70 @1, right 50 @1',
    );
    // The first one off: another one takes its place in Denial.
    await check({
      barKey(0, 'licorice_flexbar.bar'): BarState.off.name,
    }, 'bottom 48 @1, bottom 58 @1, left 70 @1, right 50 @1');
    await check({
      barKey(1, 'licorice_flexbar.bar'): BarState.none.name,
      barKey(2, 'licorice_flexbar.bar'): BarState.off.name,
    }, 'right 40 @1, right 50 @1');
    await check({barKey(3, 'licorice_flexbar.bar'): BarState.none.name}, '');
    await check({
      barKey(0, 'licorice_flexbar.bar'): BarState.on.name,
    }, 'top 40 @1, top 50 @1');
  });

  testWidgets('the gap on four sides, with 0, 10 and 22 around windows', (
    tester,
  ) async {
    final rig = await start(tester);
    const sides = [
      PanelEdge.top,
      PanelEdge.bottom,
      PanelEdge.left,
      PanelEdge.right,
    ];
    for (final padding in [0.0, 10.0, 22.0]) {
      await rig.put((layout) => layout.copyWith(maximizePadding: padding));
      final least = padding < 10 ? 10 : padding;
      for (var count = 1; count <= 4; count++) {
        for (var number = 1; number < 4; number++) {
          await rig.set(
            bar(
              number,
              sides[number],
              thickness: 40.0 + number,
              state: number < count ? BarState.on : BarState.none,
            ),
          );
        }
        final area = rig.area(), reason = '$count bars, $padding';
        double at(int number) =>
            number < count ? 40.0 + number + least : padding;
        expect(area.top, at(0), reason: reason);
        expect(1080 - area.bottom, at(1), reason: reason);
        expect(area.left, at(2), reason: reason);
        expect(1920 - area.right, at(3), reason: reason);
      }
    }
  });

  testWidgets('another plugin with the same side and size keeps its room', (
    tester,
  ) async {
    final rig = await start(
      tester,
      options: bar(1, PanelEdge.bottom, monitors: '["TEST-1"]'),
      others: const [
        Foreign(PanelEdge.bottom, 50),
        Foreign(PanelEdge.bottom, 50, ['TEST-2']),
      ],
      monitors: [1, 2],
    );
    await rig.set({barKey(1, 'licorice_flexbar.bar'): BarState.none.name});
    expect(rig.now, 'top 40 @1, top 50 @1, bottom 50 @1, bottom 50 @2');
  });

  testWidgets('each monitor gets its own bar on the same side', (tester) async {
    final rig = await start(
      tester,
      options: bar(1, PanelEdge.top, thickness: 48, monitors: '["TEST-2"]'),
      layout: const ShellLayoutSettings(
        systemBarSide: PanelEdge.top,
        systemBarThickness: 40,
        maximizePadding: 10,
        systemBarOutputNames: ['TEST-1'],
      ),
      monitors: [1, 2],
    );
    expect(rig.now, 'top 40 @1, top 50 @1, top 58 @2');
    expect(rig.area(1).top, 50);
    expect(rig.area(2).top, 58);
  });

  testWidgets('at the start, whoever comes first and however late the '
      'monitors are', (tester) async {
    for (final barFirst in [true, false]) {
      for (final late in [true, false]) {
        final wait = Completer<void>();
        if (!late) wait.complete();
        final rig = await start(
          tester,
          options: bar(1, PanelEdge.bottom),
          others: const [Foreign(PanelEdge.right, 90)],
          barFirst: barFirst,
          wait: wait,
        );
        if (late) {
          expect(rig.wire.calls, isEmpty);
          wait.complete();
          await rig.rest();
        }
        expect(
          rig.now,
          'top 40 @1, top 50 @1, bottom 50 @1, right 90 @1',
          reason: 'bar first $barFirst, late $late',
        );
        expect(rig.wire.calls.length, 1, reason: 'one word is enough');
        await rig.set({barKey(1, 'licorice_flexbar.bar'): BarState.off.name});
        expect(rig.now, 'top 40 @1, top 50 @1, right 90 @1');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('nothing is told when nothing changed', (tester) async {
    final rig = await start(tester, options: bar(1, PanelEdge.bottom));
    final calls = rig.wire.calls.length;
    await rig.set({opacityOption.id: 40.0, barKey(1, opacityOption.id): 30.0});
    await rig.plug([1]);
    await rig.set(bar(2, PanelEdge.left, state: BarState.off));
    expect(rig.wire.calls.length, calls);
  });

  testWidgets('the mobile shell keeps its own scale', (tester) async {
    for (final mobile in [true, false]) {
      final rig = await start(tester, mobile: mobile, panel: true);
      bool scaled() => rig.container
          .read(displayLayoutProvider)!
          .shellMetrics
          .containsKey(1);
      expect(scaled(), !mobile);
      await rig.set(bar(1, PanelEdge.bottom));
      expect(rig.now, 'top 40 @1, top 50 @1, bottom 50 @1');
      expect(scaled(), !mobile, reason: 'mobile $mobile');
      await tester.pumpWidget(const SizedBox());
    }
  });
}
