// SPDX-License-Identifier: GPL-3.0-only
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../look.dart';
import '../modules/usage.dart';
import '../options.dart';
import '../state/views.dart';
import 'parts.dart';

/// Every meter that is on, with its number, temperature and last readings.
class UsageCard extends ConsumerWidget {
  const UsageCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final entry =
        ref.watch(barLayoutProvider.select((l) => l.entry('usage'))) ??
        const BarEntry('usage');
    final meters = watchMeters(ref, services, services.strings(context), entry);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PopupHead('Usage'),
        for (final meter in meters)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _Meter(meter, heat: heatPart.of(entry)),
          ),
      ],
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter(this.view, {required this.heat});
  final MeterView view;
  final bool heat;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final ink = view.high ? colors.error : colors.ink;
    final temperature = heat ? view.temperature : null;
    return MergeSemantics(
      child: PopupPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(view.name, style: look.body)),
                if (temperature != null) ...[
                  Text('${temperature}C', style: look.note),
                  const SizedBox(width: 12),
                ],
                if (view.high) ...[
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: colors.error,
                    semanticLabel: 'High',
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  view.percent == null ? noReading : '${view.percent}%',
                  style: look.title.copyWith(
                    color: view.high ? colors.error : null,
                  ),
                ),
              ],
            ),
            if (Graph.worthShowing(view.series.history))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: LayoutBuilder(
                  builder: (context, constraints) => Graph(
                    history: view.series.history,
                    capacity: LoadSeries.capacity,
                    color: ink,
                    fill: ink.withValues(alpha: 0.16),
                    size: Size(constraints.maxWidth, 40),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
