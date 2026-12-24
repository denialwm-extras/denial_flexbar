// SPDX-License-Identifier: GPL-3.0-only
/// The last hundred seconds. SPEC 23.3.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/parts.dart';
import '../smooth.dart';
import 'graphs.dart';
import 'manager.dart';
import 'numbers.dart';
import 'parts.dart';
import 'rings.dart';
import 'window.dart';

class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key, required this.window});
  final TaskWindowState window;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final each = ref.watch(shellSettingsProvider.select(eachCoreOption.read));
    return ListenableBuilder(
      listenable: window.feed,
      builder: (context, _) {
        final look = PopupLook.of(context), feed = window.feed;
        final note = feed.readings < 3
            ? 'Readings start when the manager opens'
            : 'Last 100 seconds, one reading every 2 seconds';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...each ? [Expanded(child: _Cores(window))] : _graphs(context),
            const SizedBox(height: 8),
            Text(note, style: look.note),
          ],
        );
      },
    );
  }

  List<Widget> _graphs(BuildContext context) {
    final colors = PopupLook.of(context).colors;
    final feed = window.feed, use = feed.system;
    final first = colors.ink, second = colors.dim;
    // Two cards have two lines, and more go on with weaker ones.
    final shades = [
      first,
      second,
      colors.text.withValues(alpha: 0.5),
      colors.text.withValues(alpha: 0.3),
    ];
    Line line(Ring ring, Color color) => (ring: ring, color: color, width: 1.5);
    final cards = [for (final card in window.cards) ?feed.cardRings[card.id]];
    return [
      Expanded(
        flex: 5,
        child: _Graph(
          'CPU',
          tick: feed.readings,
          top: 1,
          most: '100%',
          tools: const _Tabs(each: false),
          legend: [
            ('Total ${percent(feed.cpu.last)}', first),
            if (feed.cores.isNotEmpty)
              (
                count(feed.cores.length, 'core'),
                colors.text.withValues(alpha: 0.5),
              ),
          ],
          lines: [
            for (final core in feed.cores)
              (
                ring: core,
                color: colors.text.withValues(alpha: 0.22),
                width: 1,
              ),
            (ring: feed.cpu, color: first, width: 2),
          ],
        ),
      ),
      if (cards.isNotEmpty) ...[
        const SizedBox(height: 8),
        Expanded(
          flex: 3,
          child: _Graph(
            'GPU',
            tick: feed.readings,
            top: 1,
            most: '100%',
            legend: [
              for (final (i, ring) in cards.indexed)
                (
                  '${cards.length > 1 ? 'GPU ${i + 1}  ' : ''}'
                      '${percent(ring.last)}',
                  shades[min(i, 3)],
                ),
            ],
            lines: [
              for (final (i, ring) in cards.indexed)
                line(ring, shades[min(i, 3)]),
            ],
          ),
        ),
      ],
      const SizedBox(height: 8),
      Expanded(
        flex: 3,
        child: _Graph(
          'Memory',
          tick: feed.readings,
          top: 1,
          most: use == null || use.swapTotal > 0
              ? '100%'
              : memorySize(use.memoryTotal),
          legend: [
            if (use != null) ...[
              ('Memory ${memorySize(use.memoryUsed)}', first),
              if (use.swapTotal > 0)
                ('Swap ${memorySize(use.swapUsed)}', second),
            ],
          ],
          lines: [
            line(feed.memory, first),
            if ((use?.swapTotal ?? 0) > 0) line(feed.swap, second),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Expanded(
        flex: 3,
        child: _Graph(
          'Network',
          tick: feed.readings,
          top: feed.netTop.value,
          most: speed(feed.netTop.value),
          legend: [
            ('Download ${speed(feed.down.last)}', first),
            ('Upload ${speed(feed.up.last)}', second),
          ],
          lines: [line(feed.down, first), line(feed.up, second)],
        ),
      ),
    ];
  }
}

class _Tabs extends ConsumerWidget {
  const _Tabs({required this.each});
  final bool each;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (name, value) in const [
          ('Together', false),
          ('Each core', true),
        ])
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Press(
              onTap: () => eachCoreOption.save(ref, value),
              label: name,
              selected: value == each,
              outlined: value == each,
              color: value == each ? colors.tint : null,
              radius: 14,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                child: Text(
                  name,
                  style: look.note.copyWith(
                    color: value == each ? colors.ink : colors.text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Graph extends StatelessWidget {
  const _Graph(
    this.name, {
    required this.lines,
    required this.legend,
    required this.tick,
    required this.top,
    required this.most,
    this.tools,
  });
  final String name, most;
  final List<Line> lines;
  final List<(String, Color)> legend;
  final int tick;
  final double top;
  final Widget? tools;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final axis = look.note.copyWith(fontSize: 11, height: 1);
    return TaskCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // What does not fit beside the name goes below it.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    style: look.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 12),
                  ?tools,
                ],
              ),
              Wrap(
                spacing: 14,
                children: [
                  for (final (text, color) in legend)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 10,
                          height: 3,
                          child: DecoratedBox(
                            decoration: SmoothBox(
                              color: color,
                              borderRadius: BorderRadius.circular(1.5),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(text, style: look.note),
                      ],
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ExcludeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 58,
                    child: Stack(
                      children: [
                        Align(
                          alignment: Alignment.topLeft,
                          child: Text(most, maxLines: 1, style: axis),
                        ),
                        Align(
                          alignment: Alignment.bottomLeft,
                          child: Text('0', style: axis),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Lines(
                      lines,
                      tick: tick,
                      top: top,
                      grid: colors.line,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One graph for each core.
class _Cores extends StatelessWidget {
  const _Cores(this.window);
  final TaskWindowState window;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final feed = window.feed, cores = feed.cores;
    return TaskCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'CPU',
                    style: look.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 12),
                  const _Tabs(each: true),
                ],
              ),
              Text('Total ${percent(feed.cpu.last)}', style: look.note),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final rows = max(1, (cores.length / 4).ceil());
                // The words above a graph, and the graph, at least 48 high.
                final words = MediaQuery.textScalerOf(context).scale(15) + 3;
                final height = max(
                  48 + words,
                  (constraints.maxHeight - 8 * (rows - 1)) / rows,
                );
                return GridView.builder(
                  padding: EdgeInsets.zero,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    mainAxisExtent: height,
                  ),
                  itemCount: cores.length,
                  itemBuilder: (context, i) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: words - 3,
                        child: Row(
                          children: [
                            Expanded(child: Text('${i + 1}', style: look.note)),
                            Text(
                              percent(cores[i].last),
                              style: look.note.copyWith(
                                color: colors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Expanded(
                        child: Lines(
                          [(ring: cores[i], color: colors.ink, width: 1.5)],
                          tick: feed.readings,
                          top: 1,
                          grid: colors.line,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
