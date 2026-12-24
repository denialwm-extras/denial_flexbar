// SPDX-License-Identifier: GPL-3.0-only
/// Ends processes: what is asked first, what is sent, and what is said after.
/// SPEC 23.6.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import 'model.dart';
import 'numbers.dart';
import 'rows.dart';
import 'worker.dart';

class EndTarget {
  const EndTarget(this.name, this.processes, {this.icon, this.app = false});
  final String name;
  final String? icon;
  final bool app;
  final List<Proc> processes;
  String get note => app
      ? count(processes.length, 'process', 'processes')
      : 'PID ${processes.first.pid}';
}

/// What somebody wants to end, before it is confirmed.
class EndRequest {
  EndRequest(this.targets, this.signal, {this.leftOut = const []});

  /// Leaves out what cannot be ended here. Null when nothing is left.
  static EndRequest? of(Iterable<TaskRow> rows, Signal signal) {
    final targets = <EndTarget>[], leftOut = <String>[];
    for (final row in rows) {
      final mine = [
        for (final proc in row.processes)
          if (proc.canEnd) proc,
      ];
      if (row.isBackground || mine.isEmpty) {
        leftOut.add(row.name);
      } else {
        targets.add(EndTarget(row.name, mine, icon: row.icon, app: row.isApp));
      }
    }
    return targets.isEmpty
        ? null
        : EndRequest(targets, signal, leftOut: leftOut);
  }

  final List<EndTarget> targets;
  final Signal signal;
  final List<String> leftOut;

  List<Proc> get processes => [
    for (final target in targets) ...target.processes,
  ];
  bool get _apps => targets.first.app;

  /// The most careful one of all of them.
  Care get care {
    final all = {for (final proc in processes) proc.care};
    return all.contains(Care.session)
        ? Care.session
        : all.contains(Care.service)
        ? Care.service
        : Care.none;
  }

  bool get ends => signal == Signal.end || signal == Signal.force;

  /// Whether to ask. For the desktop, always.
  bool asks({required bool wanted}) => care != Care.none || ends && wanted;

  /// It stops the desktop, which then cannot answer.
  bool get forbidden => signal == Signal.pause && care != Care.none;

  String get what => targets.length == 1
      ? targets.first.name
      : _apps
      ? '${targets.length} applications'
      : '${targets.length} processes';

  String get title => switch ((care, signal)) {
    (Care.session, _) when ends => 'End your session?',
    (Care.service, _) when ends => 'End $what?',
    (_, Signal.end) => _apps ? 'Quit $what?' : 'End $what?',
    (_, Signal.force) => 'Force $what to quit?',
    _ => 'Send ${signal.label} to $what?',
  };

  String get text => switch ((care, signal)) {
    (Care.session, _) =>
      'This process runs your desktop. '
          '${ends ? 'Ending it' : 'This signal can end it, which'} '
          'closes every app and signs you out.',
    (Care.service, _) =>
      'Your desktop uses this process. Sound or other features may stop until '
          'you sign in again.',
    (_, Signal.force) => 'It closes at once. Unsaved work is lost.',
    _ =>
      _apps
          ? 'The apps are asked to close. Unsaved work may be lost.'
          : 'Unsaved work may be lost.',
  };

  String get button => switch ((care, signal)) {
    (Care.session, _) when ends => 'End session',
    (Care.service, _) when ends => 'End process',
    (_, Signal.force) => 'Force quit',
    (_, Signal.end) =>
      _apps
          ? 'Quit'
          : targets.length == 1
          ? 'End process'
          : 'End ${targets.length} processes',
    _ => 'Send',
  };

  String? get left => leftOut.isEmpty
      ? null
      : 'Left out: ${leftOut.take(3).join(', ')}'
            '${leftOut.length > 3 ? ' and ${leftOut.length - 3} more' : ''}. '
            '${leftOut.contains('Background Services')
                ? 'It cannot be ended here.'
                : leftOut.length == 1
                ? 'It belongs to the system.'
                : 'They belong to the system.'}';
}

enum Said { closing, stuck, closed, denied, gone }

/// What is said over the end of the list.
@immutable
class Answer {
  const Answer(this.said, this.title, [this.note = '', this.request]);
  final Said said;
  final String title, note;

  /// What Force quit would end.
  final EndRequest? request;
}

/// Sends a request, watches what it was sent to and says how it goes.
class Ending extends ChangeNotifier {
  Ending(this.source, {required this.onDone});
  final ProcessSource Function() source;

  /// Something has closed, so the list is old.
  final VoidCallback onDone;

  static const _look = Duration(milliseconds: 500);
  static const patience = Duration(seconds: 5), thanks = Duration(seconds: 4);

  Answer? _answer;
  Answer? get answer => _answer;
  Timer? _timer;
  var _turn = 0;
  var _gone = false;

  /// The rows that are closing now.
  Set<ProcessKey> _going = const {};
  bool isGoing(TaskRow row) =>
      _going.isNotEmpty && row.processes.any((p) => _going.contains(p.key));

  void _say(Answer? answer) {
    if (_gone) return;
    _answer = answer;
    notifyListeners();
  }

  void close() {
    _turn++;
    _timer?.cancel();
    _going = const {};
    _say(null);
  }

  Future<void> send(EndRequest request) async {
    if (request.forbidden) return;
    _timer?.cancel();
    final turn = ++_turn, processes = request.processes;
    bool old() => _gone || turn != _turn;
    if (request.ends) {
      _going = {for (final proc in processes) proc.key};
      _say(Answer(Said.closing, 'Closing ${request.what}…'));
    }
    final List<SignalResult> results;
    try {
      results = await source().send([
        for (final proc in processes) proc.key,
      ], request.signal);
    } on Object {
      if (old()) return;
      _going = const {};
      _say(
        Answer(
          Said.denied,
          '${request.what} could not be ended',
          'The request was not sent.',
        ),
      );
      return;
    }
    if (old()) return;
    final denied = [
      for (final (i, result) in results.indexed)
        if (result == SignalResult.denied) processes[i],
    ];
    if (denied.isNotEmpty) {
      _going = const {};
      final all = processes.length, done = request.ends ? 'ended' : 'reached';
      _say(
        Answer(
          Said.denied,
          all == 1
              ? '${denied.first.name} could not be $done'
              : '${denied.length} of $all processes could not be $done',
          '${{for (final proc in denied) proc.name}.take(3).join(', ')}: '
          'Linux did not allow it.',
        ),
      );
      onDone();
      return;
    }
    if (results.every((result) => result == SignalResult.gone)) {
      _going = const {};
      _say(
        Answer(
          Said.gone,
          processes.length == 1
              ? 'That process had already ended'
              : 'Those processes had already ended',
        ),
      );
      _timer = Timer(thanks, close);
      onDone();
      return;
    }
    if (!request.ends) {
      onDone();
      return;
    }
    _watch(request, turn, Duration.zero);
  }

  void _watch(EndRequest request, int turn, Duration waited) {
    _timer = Timer(_look, () async {
      List<ProcessKey> left;
      try {
        left = await source().alive(_going.toList());
      } on Object {
        // Asked again below.
        left = _going.toList();
      }
      if (_gone || turn != _turn) return;
      if (left.isEmpty) {
        _going = const {};
        _say(Answer(Said.closed, '${request.what} closed'));
        _timer = Timer(thanks, close);
        onDone();
        return;
      }
      final now = waited + _look;
      if (now >= patience && _answer?.said != Said.stuck) {
        final keys = left.toSet();
        final many = request.targets.length > 1;
        _say(
          Answer(
            Said.stuck,
            '${request.what} ${many ? 'are' : 'is'} still open',
            many
                ? 'They may be busy or waiting for you.'
                : 'It may be busy or waiting for you.',
            EndRequest([
              for (final target in request.targets)
                if ([
                      for (final proc in target.processes)
                        if (keys.contains(proc.key)) proc,
                    ]
                    case final rest when rest.isNotEmpty)
                  EndTarget(
                    target.name,
                    rest,
                    icon: target.icon,
                    app: target.app,
                  ),
            ], Signal.force),
          ),
        );
      }
      _watch(request, turn, now);
    });
  }

  @override
  void dispose() {
    _gone = true;
    _timer?.cancel();
    super.dispose();
  }
}
