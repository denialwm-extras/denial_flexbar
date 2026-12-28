// SPDX-License-Identifier: GPL-3.0-only
/// The columns of a table: which ones, in what order, how wide, and which one
/// sorts. The name is always the first and always there.
library;

import 'dart:convert';

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:flutter/foundation.dart';

enum TaskColumn {
  cpu('CPU', width: 104, line: true),
  memory('Memory', line: true),
  read('Read', line: true),
  write('Write', line: true),
  gpu('GPU', line: true),
  user('User', number: false),
  pid('PID');

  const TaskColumn(
    this.label, {
    this.width = 92,
    this.line = false,
    this.number = true,
  });
  final String label;
  final double width;

  /// Whether it can be drawn as a line.
  final bool line;
  final bool number;
  static const least = 64.0, most = 400.0;
}

@immutable
class TaskColumns {
  const TaskColumns({
    this.order = TaskColumn.values,
    this.shown = const {
      TaskColumn.cpu,
      TaskColumn.memory,
      TaskColumn.read,
      TaskColumn.write,
    },
    this.lines = const {TaskColumn.cpu},
    this.widths = const {},
    this.sort = TaskColumn.memory,
    this.down = true,
  });

  /// Anything unexpected in what was saved falls back to the start.
  factory TaskColumns.of(String saved) {
    if (saved.isEmpty) return const TaskColumns();
    try {
      final map = jsonDecode(saved) as Map<String, Object?>;
      final names = TaskColumn.values.asNameMap();
      List<TaskColumn> list(String key) => [
        for (final name in map[key]! as List<Object?>) ?names[name],
      ];
      final order = {...list('order'), ...TaskColumn.values}.toList();
      return TaskColumns(
        order: order,
        shown: list('shown').toSet(),
        lines: {
          for (final column in list('lines'))
            if (column.line) column,
        },
        widths: {
          for (final MapEntry(:key, :value)
              in (map['widths']! as Map<String, Object?>).entries)
            if (names[key] case final column? when value is num)
              column: value.toDouble().clamp(TaskColumn.least, TaskColumn.most),
        },
        sort: names[map['sort']],
        down: map['down'] == true,
      );
    } on Object {
      return const TaskColumns();
    }
  }

  final List<TaskColumn> order;
  final Set<TaskColumn> shown, lines;
  final Map<TaskColumn, double> widths;

  /// Null is the name.
  final TaskColumn? sort;
  final bool down;

  String get saved => jsonEncode({
    'order': [for (final column in order) column.name],
    'shown': [for (final column in shown) column.name],
    'lines': [for (final column in lines) column.name],
    'widths': {
      for (final MapEntry(:key, :value) in widths.entries) key.name: value,
    },
    'sort': sort?.name,
    'down': down,
  });

  double width(TaskColumn column) => widths[column] ?? column.width;

  TaskColumns _with({
    List<TaskColumn>? order,
    Set<TaskColumn>? shown,
    Set<TaskColumn>? lines,
    Map<TaskColumn, double>? widths,
  }) => TaskColumns(
    order: order ?? this.order,
    shown: shown ?? this.shown,
    lines: lines ?? this.lines,
    widths: widths ?? this.widths,
    sort: sort,
    down: down,
  );

  /// The same column again turns it around. Numbers start with the largest.
  TaskColumns sortBy(TaskColumn? column) => TaskColumns(
    order: order,
    shown: shown,
    lines: lines,
    widths: widths,
    sort: column,
    down: column == sort ? !down : column?.number ?? false,
  );

  TaskColumns show(TaskColumn column, {required bool on}) {
    final next = _with(
      shown: on ? {...shown, column} : ({...shown}..remove(column)),
    );
    // Nobody sees what a hidden column sorts by.
    return on || sort != column ? next : next.sortBy(null);
  }

  TaskColumns asLine(TaskColumn column, {required bool on}) =>
      _with(lines: on ? {...lines, column} : ({...lines}..remove(column)));

  TaskColumns resize(TaskColumn column, double width) => _with(
    widths: {...widths, column: width.clamp(TaskColumn.least, TaskColumn.most)},
  );

  /// Puts [column] in front of [before], or at the end.
  TaskColumns move(TaskColumn column, TaskColumn? before) {
    if (column == before) return this;
    final next = [...order]..remove(column);
    next.insert(before == null ? next.length : next.indexOf(before), column);
    return _with(order: next);
  }
}

const appColumnsOption = TextOption('licorice_flexbar.tasks_app_columns');
const processColumnsOption = TextOption(
  'licorice_flexbar.tasks_process_columns',
);
