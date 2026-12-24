// SPDX-License-Identifier: GPL-3.0-only
/// The rows of the two tables: apps with all their processes, or processes in
/// a list or in a tree.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/services.dart';

import '../state/open_apps.dart' show appNameOf, sameApp;
import 'columns.dart';
import 'model.dart';

/// The key of the row for what belongs to no app.
const background = '';

class TaskRow {
  const TaskRow({
    required this.key,
    required this.name,
    required this.processes,
    required this.memory,
    this.icon,
    this.cpu,
    this.read,
    this.write,
    this.gpu,
    this.care = Care.none,
    this.depth = 0,
    this.open,
  });

  factory TaskRow.of(Proc proc, {int depth = 0, bool? open}) => TaskRow(
    key: proc.key,
    name: proc.name,
    processes: [proc],
    cpu: proc.cpu,
    memory: proc.memory,
    read: proc.read,
    write: proc.write,
    gpu: proc.gpu,
    care: proc.care,
    depth: depth,
    open: open,
  );

  factory TaskRow.app(
    String key,
    String name,
    String? icon,
    List<Proc> processes,
  ) {
    double? sum(double? Function(Proc) of) {
      double? total;
      for (final proc in processes) {
        if (of(proc) case final value?) total = (total ?? 0) + value;
      }
      return total;
    }

    // The one that started first.
    processes.sort((a, b) => a.start.compareTo(b.start));
    return TaskRow(
      key: key,
      name: name,
      icon: icon,
      processes: processes,
      cpu: sum((p) => p.cpu),
      memory: processes.fold(0, (total, p) => total + p.memory),
      read: sum((p) => p.read),
      write: sum((p) => p.write),
      gpu: sum((p) => p.gpu),
      care: Care.values[processes.fold(0, (c, p) => max(c, _rank(p.care)))],
    );
  }

  static int _rank(Care care) => care.index;

  /// A [ProcessKey], or the id of the app.
  final Object key;
  final String name;
  final String? icon;
  final List<Proc> processes;
  final double? cpu, read, write, gpu;
  final int memory;
  final Care care;
  final int depth;

  /// Whether its children show, or null when it has none.
  final bool? open;

  Proc get proc => processes.first;
  bool get isApp => key is String;
  bool get isBackground => key == background;
  bool get canEnd => !isBackground && processes.any((p) => p.canEnd);

  double? number(TaskColumn column) => switch (column) {
    TaskColumn.cpu => cpu,
    TaskColumn.memory => memory.toDouble(),
    TaskColumn.read => read,
    TaskColumn.write => write,
    TaskColumn.gpu => gpu,
    TaskColumn.pid => proc.pid.toDouble(),
    TaskColumn.user => null,
  };
}

/// Finds the app that an id from a control group is of.
class AppIndex {
  AppIndex(this.installed) {
    for (final app in installed) {
      for (final id in [app.id, app.appId, ...app.windowAppIds]) {
        if (id.isNotEmpty) _known.putIfAbsent(sameApp(id), () => app);
      }
    }
  }
  final List<LaunchableApplication> installed;
  final _known = <String, LaunchableApplication>{};
  final _found = <String, LaunchableApplication?>{};

  /// Some launchers put their name in front: `gnome-org.example.App`.
  LaunchableApplication? find(String id) => _found.putIfAbsent(id, () {
    var rest = sameApp(id);
    while (true) {
      if (_known[rest] case final app?) return app;
      final dash = rest.indexOf('-');
      if (dash < 0) return null;
      rest = rest.substring(dash + 1);
    }
  });
}

List<TaskRow> appRows(List<Proc> processes, AppIndex apps) {
  final names = <String, (String, String)>{};
  final groups = <String, List<Proc>>{};
  for (final proc in processes) {
    if (proc.owner != Owner.own) continue;
    var key = background;
    if (proc.app.isNotEmpty) {
      final app = apps.find(proc.app);
      if (app != null || !proc.service) {
        key = sameApp(app?.id ?? proc.app);
        names[key] = (app?.name ?? appNameOf(proc.app), app?.appId ?? proc.app);
      }
    }
    groups.putIfAbsent(key, () => []).add(proc);
  }
  return [
    for (final MapEntry(:key, value: group) in groups.entries)
      key == background
          ? TaskRow.app(key, 'Background Services', null, group)
          : TaskRow.app(key, names[key]!.$1, names[key]!.$2, group),
  ];
}

/// Which processes the page shows.
enum Whose {
  own('Own', 'Own processes'),
  user('User', 'User processes'),
  system('System', 'System processes'),
  all('All', 'All processes');

  const Whose(this.label, this.long);
  final String label, long;
  bool has(Proc proc) => switch (this) {
    own => proc.owner == Owner.own,
    user => proc.owner != Owner.system,
    system => proc.owner == Owner.system,
    all => true,
  };
}

/// Compares rows by the chosen column. While [held] has the rows that were
/// there, they stay in their places and the new ones come after them.
int Function(TaskRow, TaskRow) rowOrder(
  TaskColumns columns, [
  Map<Object, int>? held,
]) {
  int names(TaskRow a, TaskRow b) {
    final by = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    return by != 0 ? by : a.proc.pid.compareTo(b.proc.pid);
  }

  return (a, b) {
    if (held != null) {
      final x = held[a.key], y = held[b.key];
      if (x != null && y != null) return x.compareTo(y);
      if (x != null || y != null) return x != null ? -1 : 1;
    }
    final column = columns.sort;
    final by = switch (column) {
      null => 0,
      TaskColumn.user => a.proc.user.compareTo(b.proc.user),
      // What is not known counts as the least.
      _ => (a.number(column) ?? -1).compareTo(b.number(column) ?? -1),
    };
    if (by != 0) return columns.down ? -by : by;
    final name = names(a, b);
    return column == null && columns.down ? -name : name;
  };
}

bool _matches(String search, TaskRow row, {bool command = false}) =>
    search.isEmpty ||
    row.name.toLowerCase().contains(search) ||
    command &&
        ('${row.proc.pid}' == search ||
            row.proc.command.toLowerCase().contains(search));

List<TaskRow> findRows(
  List<TaskRow> rows,
  String search,
  int Function(TaskRow, TaskRow) order,
) {
  final small = search.trim().toLowerCase();
  return [
    for (final row in rows)
      if (_matches(small, row, command: !row.isApp)) row,
  ]..sort(order);
}

/// A tree. The parents of what was found stay, so one sees where it is.
/// [closed] has the ones whose children do not show.
List<TaskRow> treeRows(
  List<Proc> processes,
  String search,
  Set<Object> closed,
  int Function(TaskRow, TaskRow) order,
) {
  final small = search.trim().toLowerCase();
  final byPid = {for (final proc in processes) proc.pid: proc};
  final children = <int, List<Proc>>{};
  final roots = <Proc>[];
  for (final proc in processes) {
    // A parent is never younger. This also keeps out a circle.
    final parent = byPid[proc.parent];
    if (parent == null ||
        parent.start > proc.start ||
        parent.start == proc.start && parent.pid >= proc.pid) {
      roots.add(proc);
    } else {
      children.putIfAbsent(parent.pid, () => []).add(proc);
    }
  }
  Set<int>? kept;
  if (small.isNotEmpty) {
    kept = {};
    for (final proc in processes) {
      if (!_matches(small, TaskRow.of(proc), command: true)) continue;
      for (Proc? at = proc; at != null && kept.add(at.pid);) {
        final parent = byPid[at.parent];
        at = parent != null && parent.start <= at.start ? parent : null;
      }
    }
  }
  final found = <TaskRow>[];
  void add(List<Proc> list, int depth) {
    final rows = [
      for (final proc in list)
        if (kept?.contains(proc.pid) ?? true)
          TaskRow.of(
            proc,
            depth: depth,
            open:
                children[proc.pid]?.any((p) => kept?.contains(p.pid) ?? true) ??
                    false
                // Nothing that was found may be hidden.
                ? kept != null || !closed.contains(proc.key)
                : null,
          ),
    ]..sort(order);
    for (final row in rows) {
      found.add(row);
      if (row.open ?? false) add(children[row.proc.pid]!, depth + 1);
    }
  }

  add(roots, 0);
  return found;
}
