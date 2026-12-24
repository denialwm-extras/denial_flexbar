// SPDX-License-Identifier: GPL-3.0-only
/// The reading of processes in an isolate of its own, that lives only while
/// the Task Manager is open.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:denial_flutter_sdk/workers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'model.dart';
import 'reading.dart';

/// What can be sent to a process.
enum Signal {
  pause('Pause', ProcessSignal.sigstop),
  resume('Continue', ProcessSignal.sigcont),
  hangUp('Hang up', ProcessSignal.sighup),
  interrupt('Interrupt', ProcessSignal.sigint),
  end('End', ProcessSignal.sigterm),
  force('Force quit', ProcessSignal.sigkill),
  user1('User signal 1', ProcessSignal.sigusr1),
  user2('User signal 2', ProcessSignal.sigusr2);

  const Signal(this.label, this.signal);
  final String label;
  final ProcessSignal signal;
}

/// Where the Task Manager gets its readings from.
abstract class ProcessSource {
  Future<Reading> read(Wanted wanted, {bool overview, bool gpu});

  /// One result for each process, in the same order.
  Future<List<SignalResult>> send(List<ProcessKey> to, Signal signal);

  /// The ones of [those] that did not end yet.
  Future<List<ProcessKey>> alive(List<ProcessKey> those);
  Future<void> close();
}

final processSourceProvider = Provider<ProcessSource Function()>(
  (ref) => WorkerSource.new,
);

class WorkerSource implements ProcessSource {
  final _worker = BackgroundWorker(
    entrypoint: _main,
    debugName: 'flexbar-tasks',
  );

  @override
  Future<Reading> read(
    Wanted wanted, {
    bool overview = true,
    bool gpu = false,
  }) => _worker.invoke(
    operation: 0,
    payload: (wanted, overview, gpu),
    decode: (it) => it! as Reading,
  );

  @override
  Future<List<SignalResult>> send(List<ProcessKey> to, Signal signal) =>
      _worker.invoke(
        operation: 1,
        payload: (to, signal),
        decode: (it) => it! as List<SignalResult>,
      );

  @override
  Future<List<ProcessKey>> alive(List<ProcessKey> those) => _worker.invoke(
    operation: 2,
    payload: those,
    decode: (it) => it! as List<ProcessKey>,
  );

  @override
  Future<void> close() => _worker.close();
}

@pragma('vm:entry-point')
void _main(List<SendPort> bootstrap) {
  final reader = SystemReader();
  serveBackgroundWorker(
    bootstrap,
    (operation, payload) => switch ((operation, payload)) {
      (0, (final Wanted wanted, final bool overview, final bool gpu)) =>
        reader.read(wanted: wanted, overview: overview, gpu: gpu),
      (1, (final List<ProcessKey> to, final Signal signal)) => [
        for (final key in to) reader.signal(key, signal.signal),
      ],
      (2, final List<ProcessKey> those) => [
        for (final key in those)
          if (reader.isAlive(key)) key,
      ],
      _ => throw UnsupportedError('Unknown operation $operation'),
    },
  );
}
