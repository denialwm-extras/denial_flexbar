// SPDX-License-Identifier: GPL-3.0-only
/// The titles of a table and its rows. SPEC 23.4, 23.5 and 23.7.
library;

import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/parts.dart';
import '../smooth.dart';
import 'columns.dart';
import 'graphs.dart';
import 'model.dart';
import 'numbers.dart';
import 'parts.dart';
import 'rings.dart';
import 'rows.dart';
import 'window.dart';

/// The columns that show, with the width each one has now.
typedef Fitted = List<({TaskColumn column, double width})>;

/// The name keeps at least this.
const _nameLeast = 120.0, _side = 10.0;

Fitted fitColumns(
  TaskColumns columns,
  double width, {
  required bool hideDisk,
  required bool gpu,
  double letters = 1,
}) {
  // A width that somebody chose already fits the letters.
  double wants(TaskColumn column) =>
      columns.widths[column] ?? column.width * max(1, letters);
  final shown = [
    for (final column in columns.order)
      if (columns.shown.contains(column) &&
          (gpu || column != TaskColumn.gpu) &&
          !(hideDisk &&
              (column == TaskColumn.read || column == TaskColumn.write)))
        column,
  ];
  final all = shown.fold(0.0, (sum, column) => sum + wants(column));
  final share = all == 0
      ? 1.0
      : min(1, max(0, width - 2 * _side - _nameLeast) / all);
  return [
    for (final column in shown) (column: column, width: wants(column) * share),
  ];
}

/// What a cell says. Null stands for "Linux does not let us read it".
String? cellText(TaskColumn column, TaskRow row, {required bool waits}) {
  final value = row.number(column);
  return switch (column) {
    TaskColumn.cpu => percent(value, places: 1),
    TaskColumn.memory => memorySize(row.memory),
    TaskColumn.read || TaskColumn.write =>
      value == null
          ? waits || row.isApp || row.proc.owner == Owner.own
                ? '–'
                : null
          : value < 1
          ? '0'
          : speed(value),
    TaskColumn.gpu => percent(value),
    TaskColumn.user => row.proc.user,
    TaskColumn.pid => '${row.proc.pid}',
  };
}

/// The titles. A click sorts, a drag moves the column, and the line in front
/// of it changes its width.
class TableHead extends StatefulWidget {
  const TableHead({
    super.key,
    required this.columns,
    required this.fitted,
    required this.onChange,
    required this.onSize,
    required this.onSized,
    required this.onFit,
    required this.onMenu,
  });
  final TaskColumns columns;
  final Fitted fitted;

  /// Something to save.
  final ValueChanged<TaskColumns> onChange;

  /// While the mouse pulls, and when it lets go.
  final ValueChanged<TaskColumns> onSize;
  final VoidCallback onSized;

  /// As wide as its longest text.
  final ValueChanged<TaskColumn> onFit;
  final void Function(BuildContext, TaskColumn?, Offset?) onMenu;

  @override
  State<TableHead> createState() => _TableHeadState();
}

class _TableHeadState extends State<TableHead> {
  TaskColumn? _dragged;

  /// The place it would go to, counted in columns.
  int _to = 0;
  double _from = 0, _pulled = 0;

  /// The left side of the first column.
  double _start(double width) =>
      width - widget.fitted.fold(0.0, (sum, it) => sum + it.width);

  void _drag(double x, double width) {
    var left = _start(width), to = 0;
    for (final it in widget.fitted) {
      if (x > left + it.width / 2) to++;
      left += it.width;
    }
    setState(() => _to = to);
  }

  void _drop() {
    final dragged = _dragged;
    if (dragged == null) return;
    setState(() => _dragged = null);
    final before = widget.fitted.elementAtOrNull(_to)?.column;
    _put(dragged, before);
  }

  /// Puts it in front of another one, or behind the last one that shows.
  void _put(TaskColumn column, TaskColumn? before) {
    final order = [
      for (final it in widget.fitted)
        if (it.column != column) it.column,
    ];
    var next = before;
    if (before == null) {
      final all = widget.columns.order;
      next = order.isEmpty
          ? null
          : all.skip(all.indexOf(order.last) + 1).firstOrNull;
    }
    final moved = widget.columns.move(column, next);
    if (moved.saved != widget.columns.saved) widget.onChange(moved);
  }

  void _step(int at, int by) {
    final to = at + by;
    if (to < 0 || to >= widget.fitted.length) return;
    _put(
      widget.fitted[at].column,
      by < 0
          ? widget.fitted[to].column
          : widget.fitted.elementAtOrNull(to + 1)?.column,
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 32,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 2 * _side;
        final colors = PopupLook.of(context).colors;
        final start = _start(width) + _side;
        final lefts = <double>[start];
        for (final it in widget.fitted) {
          lefts.add(lefts.last + it.width);
        }
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: _side - 6,
              width: max(0, start - _side - 6),
              top: 0,
              bottom: 0,
              child: _title(null, -1, width),
            ),
            for (final (i, it) in widget.fitted.indexed)
              Positioned(
                key: ValueKey(it.column),
                left: lefts[i] + 6,
                width: max(0, it.width),
                top: 0,
                bottom: 0,
                child: _title(it.column, i, width),
              ),
            for (final (i, it) in widget.fitted.indexed)
              Positioned(
                left: lefts[i] - 4,
                width: 8,
                top: 0,
                bottom: 0,
                child: _divider(it.column, it.width),
              ),
            if (_dragged != null)
              Positioned(
                left: lefts[_to] - 1,
                width: 2,
                top: 4,
                bottom: 4,
                child: ColoredBox(color: colors.ink),
              ),
          ],
        );
      },
    ),
  );

  Widget _divider(TaskColumn column, double now) => MouseRegion(
    cursor: SystemMouseCursors.resizeColumn,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: () => widget.onFit(column),
      onHorizontalDragStart: (_) {
        _from = now;
        _pulled = 0;
      },
      onHorizontalDragUpdate: (drag) {
        _pulled -= drag.delta.dx;
        widget.onSize(widget.columns.resize(column, _from + _pulled));
      },
      onHorizontalDragEnd: (_) => widget.onSized(),
      child: Center(
        child: SizedBox(
          width: 1,
          height: 14,
          child: ColoredBox(color: PopupLook.of(context).colors.line),
        ),
      ),
    ),
  );

  Widget _title(TaskColumn? column, int at, double width) {
    final look = PopupLook.of(context), colors = look.colors;
    final sorts = widget.columns.sort == column, down = widget.columns.down;
    final style = look.note.copyWith(
      fontWeight: FontWeight.w600,
      color: sorts ? colors.ink : colors.dim,
    );
    final name = column?.label ?? 'Name';
    void sort() => widget.onChange(widget.columns.sortBy(column));
    final mark = sorts
        ? Icon(
            down ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
            size: 14,
            color: colors.ink,
          )
        : null;
    final toLeft = column == null || !column.number;
    return Builder(
      builder: (context) => CallbackShortcuts(
        bindings: {
          for (final key in const [
            SingleActivator(LogicalKeyboardKey.contextMenu),
            SingleActivator(LogicalKeyboardKey.f10, shift: true),
          ])
            key: () => widget.onMenu(context, column, null),
          if (column != null) ...{
            const SingleActivator(
              LogicalKeyboardKey.arrowLeft,
              alt: true,
            ): () =>
                _step(at, -1),
            const SingleActivator(
              LogicalKeyboardKey.arrowRight,
              alt: true,
            ): () =>
                _step(at, 1),
          },
        },
        child: GestureDetector(
          onSecondaryTapUp: (tap) =>
              widget.onMenu(context, column, tap.globalPosition),
          onHorizontalDragStart: column == null
              ? null
              : (_) => setState(() {
                  _dragged = column;
                  _to = at;
                }),
          onHorizontalDragUpdate: column == null
              ? null
              : (drag) {
                  final box = this.context.findRenderObject()! as RenderBox;
                  _drag(
                    box.globalToLocal(drag.globalPosition).dx - _side,
                    width,
                  );
                },
          onHorizontalDragEnd: column == null ? null : (_) => _drop(),
          onHorizontalDragCancel: () => setState(() => _dragged = null),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Press(
              onTap: sort,
              radius: 8,
              outlined: _dragged != null && _dragged == column,
              color: _dragged != null && _dragged == column
                  ? colors.tint
                  : null,
              label: sorts
                  ? '$name, sorted ${down ? 'down' : 'up'}'
                  : '$name, sort',
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: toLeft
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.end,
                  children: [
                    if (!toLeft && mark != null) ...[
                      mark,
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                    if (toLeft && mark != null) ...[
                      const SizedBox(width: 4),
                      mark,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The width that the texts of a column need.
double neededWidth(
  BuildContext context,
  TaskColumn column,
  Iterable<TaskRow> rows, {
  required bool line,
}) {
  final look = PopupLook.of(context);
  final texts = {
    for (final row in rows) cellText(column, row, waits: true) ?? 'No access',
  };
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
  );
  double measure(String text, TextStyle style) {
    painter
      ..text = TextSpan(text: text, style: style)
      ..layout();
    return painter.width;
  }

  // The title also has the arrow.
  var widest =
      measure(column.label, look.note.copyWith(fontWeight: FontWeight.w600)) +
      26;
  // Digits are all as wide, so the longest texts are enough.
  final long = texts.toList()..sort((a, b) => b.length.compareTo(a.length));
  for (final text in long.take(12)) {
    widest = max(widest, measure(text, _number(look)) + (line ? 46 : 0));
  }
  painter.dispose();
  return (widest + 12).ceilToDouble();
}

TextStyle _number(PopupLook look) => look.body.copyWith(fontSize: 12.5);

class TableRowOf extends StatefulWidget {
  const TableRowOf({
    super.key,
    required this.window,
    required this.row,
    required this.columns,
    required this.fitted,
    required this.height,
    required this.countIt,
    required this.onTap,
    required this.onMenu,
    required this.onFold,
  });
  final TaskWindowState window;
  final TaskRow row;
  final TaskColumns columns;
  final Fitted fitted;
  final double height;

  /// Whether there is room for the number of processes.
  final bool countIt;
  final VoidCallback onTap;
  final ValueChanged<Offset> onMenu;
  final VoidCallback onFold;

  @override
  State<TableRowOf> createState() => _TableRowOfState();
}

class _TableRowOfState extends State<TableRowOf> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final window = widget.window, row = widget.row;
    final look = PopupLook.of(context), colors = look.colors;
    final picks = window.picks, on = picks.has(row.key);
    final waits = window.feed.readings < 2;
    final going = window.ending.isGoing(row);
    final stuck = window.ending.answer?.request != null;
    final many = row.processes.length;
    final processes = row.isApp && many > 1
        ? count(many, 'process', 'processes')
        : null;
    final beside = going
        ? (stuck ? 'Still open' : 'Closing…')
        : widget.countIt
        ? processes
        : null;
    final locked = !row.isApp && !row.proc.canEnd;
    final careful = !locked && row.care != Care.none;
    final said = [
      row.name,
      ?processes,
      if (going) stuck ? 'still open' : 'closing',
      if (locked) 'belongs to the system',
      if (careful) 'used by your desktop',
      for (final it in widget.fitted)
        '${it.column.label} '
            '${spoken(cellText(it.column, row, waits: waits) ?? 'no access')}',
    ].join(', ');
    final cursor = picks.cursor == row.key && window.listFocus.hasPrimaryFocus;
    return Semantics(
      container: true,
      label: said,
      selected: on,
      expanded: row.open,
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onSecondaryTapUp: (tap) => widget.onMenu(tap.globalPosition),
            child: Chosen(
              on: on,
              child: DecoratedBox(
                decoration: SmoothBox(
                  borderRadius: BorderRadius.circular(
                    look.theme.scaledRadius(12),
                  ),
                  color: on
                      ? colors.tint
                      : _hovered
                      ? colors.card
                      : null,
                  border: cursor
                      ? Border.all(color: colors.ink, width: 2)
                      : null,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _side),
                  child: SizedBox(
                    height: widget.height,
                    child: Row(
                      children: [
                        if (row.isApp) ...[
                          AppPicture(row.icon),
                          const SizedBox(width: 12),
                        ] else if (row.depth > 0 || row.open != null) ...[
                          // Deep ones stop moving, so the name still shows.
                          SizedBox(width: min(row.depth, 8) * 18),
                          SizedBox(
                            width: 20,
                            child: row.open == null
                                ? null
                                : GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: widget.onFold,
                                    child: Icon(
                                      row.open!
                                          ? Icons.expand_more_rounded
                                          : Icons.chevron_right_rounded,
                                      size: 18,
                                      color: colors.dim,
                                    ),
                                  ),
                          ),
                        ],
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: _NameOf(
                                  row.name,
                                  style: look.body.copyWith(
                                    fontWeight: on ? FontWeight.w600 : null,
                                  ),
                                ),
                              ),
                              if (beside != null) ...[
                                const SizedBox(width: 8),
                                Text(
                                  beside,
                                  maxLines: 1,
                                  style: going
                                      ? look.note.copyWith(color: colors.ink)
                                      : look.note,
                                ),
                              ],
                              if (locked || careful) ...[
                                const SizedBox(width: 8),
                                Icon(
                                  locked
                                      ? Icons.lock_outline_rounded
                                      : Icons.warning_amber_rounded,
                                  size: 14,
                                  color: colors.dim,
                                ),
                              ],
                            ],
                          ),
                        ),
                        for (final (:column, :width) in widget.fitted)
                          SizedBox(
                            width: width,
                            child: _cell(look, column, row, waits: waits),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cell(
    PopupLook look,
    TaskColumn column,
    TaskRow row, {
    required bool waits,
  }) {
    final colors = look.colors;
    final value = cellText(column, row, waits: waits);
    final text = Text(
      value ?? 'No access',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: column.number ? TextAlign.right : TextAlign.left,
      style: _number(look).copyWith(
        color: value == null || value == '–' || value == '0'
            ? colors.dim
            : colors.text,
      ),
    );
    final rings = widget.window.feed.rows[row.key];
    final ring = !widget.columns.lines.contains(column) || waits
        ? null
        : switch (column) {
            TaskColumn.cpu => rings?.cpu,
            TaskColumn.memory => rings?.memory,
            TaskColumn.read => rings?.read,
            TaskColumn.write => rings?.write,
            TaskColumn.gpu => rings?.gpu,
            _ => null,
          };
    final inside = ring == null
        ? text
        : Row(
            children: [
              const SizedBox(width: 6),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: SizedBox.expand(
                    child: Lines(
                      [(ring: ring, color: colors.ink, width: 1.5)],
                      tick: widget.window.feed.readings,
                      top: _top(column, ring),
                      points: 26,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: column == TaskColumn.cpu ? 40 : 0,
                ),
                child: text,
              ),
            ],
          );
    return Padding(
      padding: EdgeInsets.only(left: column.number ? 4 : 10),
      child: inside,
    );
  }

  /// A small change must not look like a mountain.
  double _top(TaskColumn column, Ring ring) =>
      max(ring.top * 1.25, switch (column) {
        TaskColumn.cpu || TaskColumn.gpu => 0.05,
        TaskColumn.memory => 1,
        _ => 10000,
      });
}

/// A name, with all of it in a tooltip when it is cut.
class _NameOf extends StatelessWidget {
  const _NameOf(this.name, {required this.style});
  final String name;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    // Only long names can be cut.
    return name.length < 14
        ? text
        : Tooltip(
            message: name,
            waitDuration: const Duration(milliseconds: 700),
            child: text,
          );
  }
}

/// The bar beside a long list.
class ListBar extends StatelessWidget {
  const ListBar({super.key, required this.controller, required this.child});
  final ScrollController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawScrollbar(
    controller: controller,
    thickness: 6,
    radius: const Radius.circular(3),
    crossAxisMargin: 0,
    thumbVisibility: true,
    minThumbLength: 40,
    thumbColor: PopupLook.of(context).colors.text.withValues(alpha: 0.4),
    child: child,
  );
}

bool get shiftIsDown => HardwareKeyboard.instance.isShiftPressed;
bool get controlIsDown => HardwareKeyboard.instance.isControlPressed;
