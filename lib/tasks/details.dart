// SPDX-License-Identifier: GPL-3.0-only
/// What one app does, beside the table. SPEC 23.4.
library;

import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../popups/parts.dart';
import 'graphs.dart';
import 'model.dart';
import 'numbers.dart';
import 'parts.dart';
import 'rows.dart';
import 'window.dart';

class AppDetails extends StatelessWidget {
  const AppDetails({super.key, required this.window, required this.row});
  final TaskWindowState window;

  /// Null when nothing is chosen.
  final TaskRow? row;

  /// So many processes are listed. The rest is in Processes.
  static const _most = 8;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    final cover = window.cover, row = this.row;
    void close() => window.change(() => window.details = false);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Details',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 36,
            child: Row(
              children: [
                if (cover) ...[
                  PopupIconButton(
                    Icons.arrow_back_rounded,
                    'Back to the list',
                    size: 36,
                    onTap: close,
                  ),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    row?.name ?? 'Details',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: look.title,
                  ),
                ),
                if (!cover)
                  PopupIconButton(
                    Icons.close_rounded,
                    'Close the details',
                    size: 36,
                    onTap: close,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: row == null
                ? Center(
                    child: Text(
                      'Choose an application to see its details',
                      textAlign: TextAlign.center,
                      style: look.body.copyWith(color: look.colors.dim),
                    ),
                  )
                : LayoutBuilder(
                    builder: (context, constraints) =>
                        _content(look, row, constraints.maxHeight),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _content(PopupLook look, TaskRow row, double room) {
    final colors = look.colors, feed = window.feed;
    final rings = feed.rows[row.key];
    final value = look.note.copyWith(
      color: colors.text,
      fontWeight: FontWeight.w600,
    );
    final some = [...row.processes]
      ..sort((a, b) => b.memory.compareTo(a.memory));
    final more = some.length - _most;
    // The graphs share what the texts leave.
    final list = 26.0 * (1 + min(some.length, _most) + (more > 0 ? 1 : 0)) + 12;
    final height = max(74.0, (room - list - 52 - 6 * 4) / 3);
    Widget graph(String name, String now, List<Line> lines, {double? top}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: SizedBox(
            height: height,
            child: TaskCard(
              radius: look.row,
              padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(name, style: look.note)),
                      Text(now, style: value),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Expanded(
                    child: Lines(
                      lines,
                      tick: feed.readings,
                      top: top,
                      grid: colors.line,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    Widget line(String name, String cpu, String memory, {bool head = false}) {
      final style = look.note.copyWith(color: head ? null : colors.text);
      return SizedBox(
        height: 26,
        child: Row(
          children: [
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
            SizedBox(
              width: 50,
              child: Text(cpu, textAlign: TextAlign.right, style: style),
            ),
            SizedBox(
              width: 70,
              child: Text(memory, textAlign: TextAlign.right, style: style),
            ),
          ],
        ),
      );
    }

    final disk = row.read == null && row.write == null
        ? null
        : (row.read ?? 0) + (row.write ?? 0);
    final ink = colors.ink;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        if (rings != null) ...[
          graph('CPU', percent(row.cpu, places: 1), [
            (ring: rings.cpu, color: ink, width: 1.5),
          ], top: max(0.05, rings.cpu.top * 1.25)),
          graph('Memory', memorySize(row.memory), [
            (ring: rings.memory, color: ink, width: 1.5),
          ]),
          graph(
            'Disk',
            speed(disk),
            [
              (ring: rings.read, color: ink, width: 1.5),
              (ring: rings.write, color: colors.dim, width: 1.5),
            ],
            // Both lines have the same top.
            top: max(10000, max(rings.read.top, rings.write.top) * 1.25),
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: TaskCard(
            radius: look.row,
            padding: const EdgeInsets.fromLTRB(12, 7, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Network', style: look.note),
                const SizedBox(height: 2),
                Text(
                  'Linux does not show it per app.',
                  style: look.note.copyWith(color: colors.text),
                ),
              ],
            ),
          ),
        ),
        TaskCard(
          radius: look.row,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              line('Processes', 'CPU', 'Memory', head: true),
              for (final Proc proc in some.take(_most))
                line(
                  proc.name,
                  percent(proc.cpu, places: 1),
                  memorySize(proc.memory),
                ),
              if (more > 0) line('and $more more', '', '', head: true),
            ],
          ),
        ),
      ],
    );
  }
}
