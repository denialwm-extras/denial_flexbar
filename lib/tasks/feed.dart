// SPDX-License-Identifier: GPL-3.0-only
/// Reads the computer every two seconds while the window is open, and keeps
/// the last hundred seconds.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'model.dart';
import 'rings.dart';
import 'rows.dart';
import 'worker.dart';

/// The load of a graphics card, as Denial reads it.
typedef CardLoad = ({
  String id,
  String label,
  double? load,
  double? temperature,
});

class TaskFeed extends ChangeNotifier {
  TaskFeed({required this.start, required this.apps, required this.cards});

  /// Starts the program that reads.
  final ProcessSource Function() start;
  final AppIndex Function() apps;
  final List<CardLoad> Function() cards;

  static const every = Duration(seconds: 2);

  /// The use of a processor needs two readings, so the second comes soon.
  static const _soon = Duration(milliseconds: 600);

  /// How long a reading may take, and how many may hang one after the other.
  /// An isolate that hangs in the kernel or in a driver may never go away, so
  /// after that only the person starts another one.
  static const limit = Duration(seconds: 10), tries = 3;
  int _hung = 0;

  ProcessSource? _source;
  ProcessSource get source => _source ??= start();
  Timer? _timer;
  bool _reading = false, _gone = false, _paused = false, _again = false;
  Wanted _wanted = Wanted.own;
  bool _overview = true, _gpu = false, _started = false;

  Reading? _last;
  SystemUse? get system => _last?.system;
  bool get tellsGpu => _last?.tellsGpu ?? false;

  /// Null until they were read.
  List<Proc>? processes;
  List<TaskRow> appList = const [];

  /// Whether the last try to read the processes failed.
  bool broken = false;

  /// How many readings there were.
  int readings = 0;

  final cpu = Ring(), memory = Ring(), swap = Ring();
  final down = Ring(), up = Ring();
  List<Ring> cores = const [];
  final cardRings = <String, Ring>{};
  final rows = <Object, RowRings>{};
  final netTop = GraphTop();

  /// What the page needs. Something new is read at once.
  void want(Wanted wanted, {required bool overview, required bool gpu}) {
    if (!_started) {
      _started = true;
      _wanted = wanted;
      _overview = overview;
      _gpu = gpu;
      again();
      return;
    }
    if (wanted == _wanted && overview == _overview && gpu == _gpu) return;
    final more = wanted.index > _wanted.index || overview && !_overview || gpu;
    _wanted = wanted;
    _overview = overview;
    _gpu = gpu;
    if (more && _last != null) again();
  }

  /// Reads now.
  void again() {
    if (_reading) {
      _again = true;
    } else {
      _timer?.cancel();
      unawaited(_read());
    }
  }

  /// Nobody can see it.
  void pause({required bool paused}) {
    if (paused == _paused) return;
    _paused = paused;
    _timer?.cancel();
    if (!paused && _started) again();
  }

  Future<void> _read() async {
    if (_gone || _paused || _reading) return;
    _reading = true;
    _again = false;
    final wanted = _wanted;
    try {
      final reading = await source
          .read(wanted, overview: _overview, gpu: _gpu)
          .timeout(limit);
      if (_gone) return;
      _hung = 0;
      _take(reading, wanted);
    } on Object catch (error) {
      if (_gone) return;
      broken = true;
      _hung = error is TimeoutException ? _hung + 1 : 0;
      // The next try starts from the beginning.
      final old = _source;
      _source = null;
      unawaited(old?.close());
    } finally {
      _reading = false;
    }
    notifyListeners();
    if (_paused || _hung >= tries) return;
    _timer = Timer(
      _again
          ? Duration.zero
          : readings < 2 && !broken
          ? _soon
          : every,
      _read,
    );
  }

  void _take(Reading reading, Wanted wanted) {
    final use = reading.system, first = readings++ == 0;
    _last = reading;
    // The first one has nothing to compare with, so the lines start after it.
    if (!first) {
      cpu.add(use.cpu);
      final now = use.cores;
      if (now != null) {
        if (cores.length != now.length) {
          cores = [for (final _ in now) Ring()];
        }
        for (final (i, value) in now.indexed) {
          cores[i].add(value);
        }
      }
      memory.add(
        use.memoryTotal == 0 ? null : use.memoryUsed / use.memoryTotal,
      );
      swap.add(use.swapTotal == 0 ? null : use.swapUsed / use.swapTotal);
      double? sum(double? Function(NetUse) of) =>
          use.nets.any((net) => of(net) != null)
          ? use.nets.fold(0, (total, net) => total! + (of(net) ?? 0))
          : null;
      down.add(sum((net) => net.down));
      up.add(sum((net) => net.up));
      netTop.fit([down, up]);
      final seen = cards();
      cardRings.removeWhere((id, _) => !seen.any((card) => card.id == id));
      for (final card in seen) {
        cardRings.putIfAbsent(card.id, Ring.new).add(card.load);
      }
    }
    if (wanted == Wanted.none) return;
    final found = processes = reading.processes ?? processes;
    broken = reading.processes == null;
    if (broken || found == null) return;
    appList = appRows(found, apps());
    final seen = <Object>{};
    void keep(TaskRow row) {
      seen.add(row.key);
      rows
          .putIfAbsent(row.key, RowRings.new)
          .add(row.cpu, row.memory, row.read, row.write, row.gpu);
    }

    appList.forEach(keep);
    for (final proc in found) {
      seen.add(proc.key);
      rows
          .putIfAbsent(proc.key, RowRings.new)
          .add(proc.cpu, proc.memory, proc.read, proc.write, proc.gpu);
    }
    // Other people's processes are only read for one page. Their lines start
    // again when somebody comes back.
    rows.removeWhere((key, _) => !seen.contains(key));
  }

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    unawaited(_source?.close());
    super.dispose();
  }
}
