// SPDX-License-Identifier: GPL-3.0-only
/// The menus of the tables. SPEC 23.5 and 23.6.
library;

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/parts.dart';
import '../smooth.dart';
import 'columns.dart';
import 'confirm.dart';
import 'ending.dart';
import 'manager.dart';
import 'model.dart';
import 'rows.dart';
import 'window.dart';
import 'worker.dart';

const _names = {
  Signal.pause: 'STOP',
  Signal.resume: 'CONT',
  Signal.hangUp: 'HUP',
  Signal.interrupt: 'INT',
  Signal.end: 'TERM',
  Signal.force: 'KILL',
  Signal.user1: 'USR1',
  Signal.user2: 'USR2',
};

/// The menu of the rows that are chosen. The signals open in its place.
class RowMenu extends StatefulWidget {
  const RowMenu({super.key, required this.window, required this.rows});
  final TaskWindowState window;
  final List<TaskRow> rows;

  @override
  State<RowMenu> createState() => _RowMenuState();
}

class _RowMenuState extends State<RowMenu> {
  bool _signals = false;

  void _send(Signal signal) {
    final window = widget.window;
    window.closeMenu();
    window.end(widget.rows, signal);
  }

  @override
  Widget build(BuildContext context) {
    final can = widget.rows.any((row) => row.canEnd);
    if (_signals) {
      final care = EndRequest.of(widget.rows, Signal.pause)?.care;
      return Column(
        key: const ValueKey('signals'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MenuItem(
            'Send signal',
            icon: Icons.arrow_back_rounded,
            onTap: () => setState(() => _signals = false),
          ),
          const MenuLine(),
          for (final signal in Signal.values)
            MenuItem(
              signal.label,
              hint: _names[signal],
              autofocus: signal == Signal.resume,
              // Without the desktop nobody could continue it.
              onTap: signal == Signal.pause && care != Care.none
                  ? null
                  : () => _send(signal),
            ),
        ],
      );
    }
    final apps = widget.rows.first.isApp;
    return Column(
      key: const ValueKey('row'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MenuItem(
          apps ? 'Quit app' : 'End process',
          hint: 'Delete',
          autofocus: true,
          onTap: can ? () => _send(Signal.end) : null,
        ),
        MenuItem(
          'Force quit',
          hint: 'Shift+Delete',
          onTap: can ? () => _send(Signal.force) : null,
        ),
        const MenuLine(),
        MenuItem(
          'Send signal',
          end: Icons.chevron_right_rounded,
          onTap: can ? () => setState(() => _signals = true) : null,
        ),
        const MenuLine(),
        MenuItem(
          widget.rows.length == 1 ? 'Copy name' : 'Copy names',
          onTap: () {
            Clipboard.setData(
              ClipboardData(
                text: [for (final row in widget.rows) row.name].join('\n'),
              ),
            );
            widget.window.closeMenu();
          },
        ),
      ],
    );
  }
}

/// Which processes the page shows.
class WhoseMenu extends StatelessWidget {
  const WhoseMenu(this.window, {super.key});
  final TaskWindowState window;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final it in Whose.values)
        MenuItem(
          it.long,
          on: it == window.whose,
          autofocus: it == window.whose,
          onTap: () {
            window.closeMenu();
            window.show(it);
          },
        ),
    ],
  );
}

/// The menu of a title. Null is the name, which never goes.
class HeadMenu extends ConsumerWidget {
  const HeadMenu({
    super.key,
    required this.option,
    required this.column,
    required this.onConfigure,
    required this.window,
  });
  final TextOption option;
  final TaskColumn? column;
  final VoidCallback onConfigure;
  final TaskWindowState window;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (column case final column?)
        MenuItem(
          'Hide this column',
          icon: Icons.visibility_off_outlined,
          autofocus: true,
          onTap: () {
            final now = TaskColumns.of(
              option.read(ref.read(shellSettingsProvider)),
            );
            option.save(ref, now.show(column, on: false).saved);
            window.closeMenu();
          },
        ),
      MenuItem(
        'Configure columns…',
        icon: Icons.view_column_outlined,
        autofocus: column == null,
        onTap: onConfigure,
      ),
    ],
  );
}

class MoreMenu extends ConsumerWidget {
  const MoreMenu({
    super.key,
    required this.option,
    required this.onConfigure,
    required this.window,
  });
  final TextOption option;
  final VoidCallback onConfigure;
  final TaskWindowState window;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ask = ref.watch(shellSettingsProvider.select(askOption.read));
    final saved = ref.watch(shellSettingsProvider.select(option.read));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MenuItem(
          'Configure columns…',
          icon: Icons.view_column_outlined,
          autofocus: true,
          onTap: onConfigure,
        ),
        MenuItem(
          'Reset columns',
          icon: Icons.restart_alt_rounded,
          onTap: saved.isEmpty
              ? null
              : () {
                  option.save(ref, '');
                  window.closeMenu();
                },
        ),
        const MenuLine(),
        Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            children: [
              Icon(
                Icons.help_outline_rounded,
                size: 18,
                color: PopupLook.of(context).colors.text,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Ask before ending',
                  style: PopupLook.of(context).body,
                ),
              ),
              PopupSwitch(
                value: ask,
                label: 'Ask before ending',
                onChanged: (on) => askOption.save(ref, on),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Which columns show, in what order, and which ones are drawn as a line.
class ColumnsMenu extends ConsumerStatefulWidget {
  const ColumnsMenu({super.key, required this.option, required this.window});
  final TextOption option;
  final TaskWindowState window;

  @override
  ConsumerState<ColumnsMenu> createState() => _ColumnsMenuState();
}

class _ColumnsMenuState extends ConsumerState<ColumnsMenu> {
  static const _height = 40.0;
  TaskColumn? _dragged;
  double _y = 0;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final saved = ref.watch(shellSettingsProvider.select(widget.option.read));
    final columns = TaskColumns.of(saved);
    void keep(TaskColumns next) => widget.option.save(ref, next.saved);
    final gpu = widget.window.feed.tellsGpu;
    final all = [
      for (final column in columns.order)
        if (gpu || column != TaskColumn.gpu) column,
    ];
    final from = _dragged == null ? 0 : all.indexOf(_dragged!);
    // The gap between two rows that is nearest to the middle of this one.
    final to = ((from * _height + _y + _height / 2) / _height).round().clamp(
      0,
      all.length,
    );
    void drop() {
      final column = _dragged;
      if (column == null) return;
      setState(() => _dragged = null);
      if (to != from && to != from + 1) {
        keep(columns.move(column, all.elementAtOrNull(to)));
      }
    }

    void step(TaskColumn column, int by) {
      final at = all.indexOf(column), next = at + by;
      if (next < 0 || next >= all.length) return;
      keep(columns.move(column, all.elementAtOrNull(by < 0 ? next : next + 1)));
    }

    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Configure columns', style: look.title.copyWith(fontSize: 15)),
          Text('Drag to change the order.', style: look.note),
          const SizedBox(height: 6),
          SizedBox(
            height: _height * all.length,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (i, column) in all.indexed)
                  Positioned(
                    key: ValueKey(column),
                    left: 0,
                    right: 0,
                    top: i * _height + (column == _dragged ? _y : 0),
                    height: _height,
                    child: _line(
                      look,
                      column,
                      columns,
                      keep,
                      drop,
                      (by) => step(column, by),
                    ),
                  ),
                if (_dragged != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: to * _height - 1,
                    height: 2,
                    child: ColoredBox(color: colors.ink),
                  ),
              ],
            ),
          ),
          const MenuLine(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Download and Upload',
                        style: look.body.copyWith(color: colors.dim),
                      ),
                      Text(
                        'Linux does not show this per app without '
                        'administrator rights.',
                        style: look.note,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Icon(Icons.lock_outline_rounded, size: 18, color: colors.dim),
              ],
            ),
          ),
          Row(
            children: [
              PopupLink(
                'Reset',
                onTap: saved.isEmpty ? null : () => widget.option.save(ref, ''),
              ),
              const Spacer(),
              PopupButton('Done', main: true, onTap: widget.window.closeMenu),
            ],
          ),
        ],
      ),
    );
  }

  Widget _line(
    PopupLook look,
    TaskColumn column,
    TaskColumns columns,
    ValueChanged<TaskColumns> keep,
    VoidCallback drop,
    ValueChanged<int> step,
  ) {
    final colors = look.colors;
    final on = columns.shown.contains(column);
    final line = columns.lines.contains(column);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () =>
            step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () =>
            step(1),
      },
      child: DecoratedBox(
        decoration: SmoothBox(
          borderRadius: BorderRadius.circular(look.row),
          color: column == _dragged ? colors.tint : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: MouseRegion(
                cursor: SystemMouseCursors.grab,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (_) => setState(() {
                    _dragged = column;
                    _y = 0;
                  }),
                  onVerticalDragUpdate: (drag) =>
                      setState(() => _y += drag.delta.dy),
                  onVerticalDragEnd: (_) => drop(),
                  onVerticalDragCancel: () => setState(() => _dragged = null),
                  child: SizedBox(
                    height: _height,
                    child: Row(
                      children: [
                        Icon(
                          Icons.drag_indicator_rounded,
                          size: 18,
                          color: colors.dim,
                        ),
                        const SizedBox(width: 8),
                        Text(column.label, style: look.body),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (column.line && on)
              Press(
                onTap: () => keep(columns.asLine(column, on: !line)),
                label: '${column.label} as ${line ? 'a line' : 'text'}, change',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 4, 7),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        line ? 'Line' : 'Text',
                        style: look.body.copyWith(color: colors.dim),
                      ),
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 18,
                        color: colors.dim,
                      ),
                    ],
                  ),
                ),
              ),
            PopupSwitch(
              value: on,
              label: 'Show ${column.label}',
              onChanged: (value) => keep(columns.show(column, on: value)),
            ),
          ],
        ),
      ),
    );
  }
}
