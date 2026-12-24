// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../look.dart';
import '../space.dart';
import '../state/meminfo.dart';
import '../state/popup.dart';
import '../state/views.dart';
import '../tasks/manager.dart';
import 'button.dart';
import 'module.dart';

const cpuPart = BarPart('cpu', 'Processor'),
    gpuPart = BarPart('gpu', 'Graphics'),
    ramPart = BarPart('ram', 'Memory'),
    namePart = BarPart('name', 'Name', content: false),
    heatPart = BarPart('temp', 'Temperature', content: false),
    graphPart = BarPart('graph', 'Graph', content: false);

/// One graphics card. Without a choice of its own it is as [gpuPart].
class CardPart extends BarPart {
  const CardPart(this.card, [String label = '', String? note])
    : super('gpu:$card', label, note: note);
  final String card;
  @override
  bool of(BarEntry entry) => entry.shows(id, initial: gpuPart.of(entry));
}

/// Whether any graphics card can show. Without one, none is read.
bool readsCards(BarEntry entry) =>
    gpuPart.of(entry) ||
    entry.options.entries.any(
      (option) => option.key.startsWith('gpu:') && option.value == true,
    );

/// The meters in the order of the bar.
List<String> meterOrder(BarEntry entry) {
  const all = ['cpu', 'gpu', 'ram'];
  final saved = entry.options['order'];
  return {
    if (saved is List)
      for (final id in saved)
        if (all.contains(id)) id as String,
    ...all,
  }.toList();
}

/// The meters that are on. One that is off is not read at all: Denial and
/// this plugin measure only what somebody watches.
List<MeterView> watchMeters(
  WidgetRef ref,
  ShellServices services,
  ShellStrings strings,
  BarEntry entry,
) => [
  for (final id in meterOrder(entry))
    ...switch (id) {
      'cpu' when cpuPart.of(entry) => [
        MeterView(name: strings.metricCpu, series: ref.watch(services.cpu)),
      ],
      'ram' when ramPart.of(entry) => [
        MeterView(
          name: 'RAM',
          series: ref.watch(memoryProvider),
          icon: Icons.straighten_rounded,
        ),
      ],
      'gpu' when readsCards(entry) => [
        for (final gpu in ref.watch(services.gpus))
          if (CardPart(gpu.id).of(entry))
            MeterView(
              name: gpu.label,
              series: gpu.series,
              icon: Icons.developer_board_rounded,
            ),
      ],
      _ => const <MeterView>[],
    },
];

/// The load of the computer. A click opens the numbers with their history.
class UsageModule extends BarModule {
  const UsageModule()
    : super(
        'usage',
        'Usage',
        Icons.speed_rounded,
        leave: 1,
        popup: BarPopupKind.usage,
      );

  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) {
    // The names only, as one text: a new reading changes nothing here.
    final names = ref.watch(
      services.gpus.select(
        (all) => jsonEncode([
          for (final gpu in all) [gpu.id, gpu.label],
        ]),
      ),
    );
    return [
      cpuPart,
      for (final (i, card) in (jsonDecode(names) as List).indexed)
        if (card case [final String id, final String label])
          CardPart(id, 'Graphics ${i + 1}', label),
      ramPart,
      const ItemHeading('For each one'),
      namePart,
      heatPart,
      graphPart,
    ];
  }

  /// With every card off, the cards are not even looked for.
  @override
  BarEntry tidy(BarEntry entry, List<ItemOption> options) {
    final cards = options.whereType<CardPart>();
    return cards.isEmpty || cards.any((card) => card.of(entry))
        ? entry
        : BarEntry(
            entry.id,
            enabled: entry.enabled,
            extra: entry.extra,
            options: {
              for (final option in entry.options.entries)
                if (!option.key.startsWith('gpu:')) option.key: option.value,
              gpuPart.id: false,
            },
          );
  }

  /// The name of each meter, and whether it has a temperature.
  List<(String, bool)> _shape(
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
  ) => [
    for (final id in meterOrder(entry))
      ...switch (id) {
        'cpu' when cpuPart.of(entry) => [
          (
            scope.strings.metricCpu,
            ref.watch(scope.services.cpu.select((s) => s.temperatureC != null)),
          ),
        ],
        'ram' when ramPart.of(entry) => const [('RAM', false)],
        // As one text, because a list never equals another one.
        'gpu' when readsCards(entry) =>
          ref
              .watch(
                scope.services.gpus.select(
                  (all) => [
                    for (final gpu in all)
                      if (CardPart(gpu.id).of(entry))
                        '${gpu.series.temperatureC != null}${gpu.label}',
                  ].join('\n'),
                ),
              )
              .split('\n')
              .where((line) => line.isNotEmpty)
              .map(
                (line) => line.startsWith('true')
                    ? (line.substring(4), true)
                    : (line.substring(5), false),
              ),
        _ => const <(String, bool)>[],
      },
  ];

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    final meters = _shape(ref, scope, entry);
    if (meters.isEmpty) return const [0];
    final heat = heatPart.of(entry), graph = graphPart.of(entry);
    final name = namePart.of(entry);
    final m = _Measures(scope.space, [
      if (name)
        for (final meter in meters) meter.$1,
    ]);
    double length({
      required bool withGraph,
      required bool withHeat,
      int? only,
    }) {
      final shown = meters.take(only ?? meters.length);
      return scope.space.up(
        2 * m.pad +
            (shown.length - 1) * m.between +
            shown.fold(
              0,
              (sum, meter) =>
                  sum +
                  m.length(
                    name ? meter.$1 : null,
                    heat: withHeat && meter.$2,
                    graph: withGraph,
                  ),
            ),
      );
    }

    return [
      length(withGraph: graph, withHeat: heat),
      length(withGraph: false, withHeat: heat),
      length(withGraph: false, withHeat: false),
      length(withGraph: false, withHeat: false, only: 1),
      0,
    ];
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) {
    final all = watchMeters(ref, scope.services, scope.strings, entry);
    if (all.isEmpty) return const SizedBox.shrink();
    final name = namePart.of(entry);
    // By the names of all of them, so that a step does not change the rest.
    final m = _Measures(scope.space, [
      if (name)
        for (final view in all) view.name,
    ]);
    final shown = stage < 3 ? all : all.take(1).toList();
    return ModuleButton(
      scope: scope,
      item: id,
      label: [for (final view in all) view.label].join('\n'),
      group: !joined,
      popup: popup,
      onMiddle: () =>
          scheduleMicrotask(() => taskManager.open(scope.monitorId)),
      child: Flex(
        direction: scope.space.horizontal ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, view) in shown.indexed) ...[
            if (i > 0) SizedBox.square(dimension: m.between),
            _Meter(
              space: scope.space,
              measures: m,
              view: view,
              name: name,
              heat: stage < 2 && heatPart.of(entry),
              graph: stage < 1 && graphPart.of(entry),
            ),
          ],
        ],
      ),
    );
  }
}

/// The sizes of the parts of a meter. What an upright bar shows depends on
/// the widest text that can come, in the font in use, and never on the reading
/// of this moment, so that nothing moves.
class _Measures {
  _Measures(this.space, this.names);

  final BarSpace space;

  /// The names that show. None when they are off.
  final List<String> names;

  bool get _upright => !space.horizontal;

  late final TextStyle _number = _upright
      ? space.fit('00', space.text(12, weight: FontWeight.w700))
      : space.value;

  /// Only 100 is smaller when it has no room.
  late final TextStyle _hundred = space.fits('100', _number)
      ? _number
      : space.fit(
          '100',
          _number.copyWith(
            fontSize: min(_number.fontSize!, space.text(10).fontSize!),
          ),
        );
  TextStyle number(int? percent) => percent == 100 ? _hundred : _number;

  late final bool percentFits = space.fits('100%', _number);

  /// The room for the number, which has the sign of a percentage or of a high
  /// load, so that nothing moves when one takes the place of the other.
  late final Size value = () {
    final percent = space.measure('100%', _number);
    final alarm = space.measure('100', _number).width + sign;
    return Size(
      space.horizontal ? max(percent.width, alarm) : space.item,
      max(percent.height, signFits ? sign : 0),
    );
  }();

  /// The sign of a high load beside the number.
  late final double sign = space.horizontal
      ? (space.small ? 10 : 11)
      : space.snap(11 * space.unit);

  /// Whether that sign fits there. It takes the place of the name when not.
  late final bool signFits =
      space.horizontal ||
      sign + space.measure('100', _number).width <= space.item - 2;

  /// The names of an upright bar, or null when one of them has no room. Then
  /// each has an icon.
  late final TextStyle? _name = [11.0, 10.0]
      .map((size) => space.text(size, color: space.caption.color))
      .where((style) => names.every((name) => space.fits(name, style)))
      .firstOrNull;
  late final TextStyle? name = space.horizontal ? space.caption : _name;

  /// An icon in the line of the name.
  late final double icon = min(
    space.snap((name == null ? 14 : 12) * space.unit),
    space.item - 2,
  );

  /// The line above the number, for a name, an icon or the sign.
  late final double top = max(
    names.isEmpty || name == null ? 0 : space.widestHeight(names, name!),
    signFits && (names.isEmpty || name != null) ? 0 : icon,
  );

  late final bool heatFits = space.fits('100°', space.caption);
  late final Size heat = space.measure('100°', space.caption);

  late final double pad = space.itemEnd(
    space.horizontal ? (space.small ? 6 : 12) : 5,
    space.horizontal ? value.height : min(space.item, value.width),
  );
  double get between => space.horizontal ? (space.small ? 8 : 12) : 8;

  /// The history, or the level in the few pixels of an upright bar.
  late final Size graph = space.horizontal
      ? Size(34 * space.unit, space.snap(min(space.item - 8, 18)))
      : Size(min(space.item - 8, 28 * space.unit), 4);
  bool get graphFits => space.horizontal || !space.small;

  double length(String? name, {required bool heat, required bool graph}) {
    if (space.horizontal) {
      return (name == null ? 0 : space.measure(name, this.name!).width + 5) +
          value.width +
          (heat ? 5 + this.heat.width : 0) +
          (graph ? 7 + this.graph.width : 0);
    }
    return top +
        value.height +
        (heat && heatFits ? this.heat.height : 0) +
        (graph && graphFits ? 3 + this.graph.height : 0);
  }
}

class _Meter extends StatelessWidget {
  const _Meter({
    required this.space,
    required this.measures,
    required this.view,
    required this.name,
    required this.heat,
    required this.graph,
  });
  final BarSpace space;
  final _Measures measures;
  final MeterView view;
  final bool name, heat, graph;

  @override
  Widget build(BuildContext context) {
    final colors = space.colors, m = measures, horizontal = space.horizontal;
    final percent = view.percent;
    final ink = view.high ? colors.error : colors.ink;
    BarIcon sign(double size) => BarIcon(
      Icons.warning_amber_rounded,
      space,
      size: size,
      color: colors.error,
    );
    // The sign of a high load takes the place of the percent sign.
    final value = SizedBox.fromSize(
      size: m.value,
      child: Row(
        mainAxisAlignment: horizontal
            ? MainAxisAlignment.end
            : MainAxisAlignment.center,
        children: [
          if (view.high && m.signFits) sign(m.sign),
          BarText(
            percent == null
                ? noReading
                : m.percentFits && !view.high
                ? '$percent%'
                : '$percent',
            space,
            m.number(percent).copyWith(color: view.high ? colors.error : null),
          ),
        ],
      ),
    );
    final temperature = heat && m.heatFits ? view.temperature : null;
    if (horizontal) {
      final history = view.series.history;
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (name) ...[
            BarText(view.name, space, space.caption),
            const SizedBox(width: 5),
          ],
          value,
          if (temperature != null) ...[
            const SizedBox(width: 5),
            BarText(temperature, space, space.caption, width: m.heat.width),
          ],
          if (graph) ...[
            const SizedBox(width: 7),
            SizedBox.fromSize(
              size: m.graph,
              child: Graph.worthShowing(history)
                  ? Graph(
                      history: history,
                      capacity: LoadSeries.capacity,
                      color: ink,
                      fill: ink.withValues(alpha: 0.16),
                      edge: colors.edge,
                      size: m.graph,
                    )
                  : null,
            ),
          ],
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: space.item,
          height: m.top,
          child: Center(
            child: view.high && !m.signFits
                ? sign(m.icon)
                : !name
                ? null
                : switch (m.name) {
                    final style? => BarText(view.name, space, style),
                    null => BarIcon(
                      view.icon,
                      space,
                      size: m.icon,
                      color: colors.dim,
                    ),
                  },
          ),
        ),
        value,
        if (temperature != null)
          BarText(temperature, space, space.caption, width: space.item)
        // One that has no temperature now had room for it.
        else if (heat && m.heatFits && view.series.temperatureC != null)
          SizedBox(height: m.heat.height),
        if (graph && m.graphFits) ...[
          const SizedBox(height: 3),
          SizedBox.fromSize(
            size: m.graph,
            child: LevelLine(
              space: space,
              value: (percent ?? 0) / 100,
              color: ink,
              sideways: true,
            ),
          ),
        ],
      ],
    );
  }
}
