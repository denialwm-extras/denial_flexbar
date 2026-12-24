// SPDX-License-Identifier: GPL-3.0-only
/// How many packages can be updated, on a system with pacman. It only asks
/// while something shows the answer and somebody turned the checks on.
///
/// Which programs are asked, and that each source can fail alone, follows
/// UpdateService of minflair (see PROVENANCE.md).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:denial_flutter_sdk/environment.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../panel_model.dart';
import 'terminal.dart';

/// The path of a program, or null when it is not installed.
String? findProgram(String name, Map<String, String> environment) {
  for (final folder in (environment['PATH'] ?? '/usr/bin').split(':')) {
    if (!folder.startsWith('/')) continue;
    final path = '$folder/$name';
    try {
      final stat = FileStat.statSync(path);
      if (stat.type == FileSystemEntityType.file && stat.mode & 0x49 != 0) {
        return path;
      }
    } on Object {
      // The next folder may have it.
    }
  }
  return null;
}

/// The terminals this plugin can start, with what comes before a command.
const terminals = <String, ({String name, List<String> run})>{
  'kitty': (name: 'kitty', run: []),
  'foot': (name: 'foot', run: []),
  'alacritty': (name: 'Alacritty', run: ['-e']),
  'ghostty': (name: 'Ghostty', run: ['--gtk-single-instance=false', '-e']),
  'wezterm': (name: 'WezTerm', run: ['start', '--always-new-process', '--']),
  'konsole': (name: 'Konsole', run: ['-e']),
  'gnome-terminal': (name: 'GNOME Terminal', run: ['--wait', '--']),
  'xfce4-terminal': (name: 'Xfce Terminal', run: ['--disable-server', '-x']),
  'xterm': (name: 'XTerm', run: ['-e']),
};

/// What the system has for this.
@immutable
class UpdateTools {
  const UpdateTools({
    this.pacman = false,
    this.checker = false,
    this.helper,
    this.terminals = const {},
    this.preferred,
  });

  factory UpdateTools.find(Map<String, String> environment) {
    bool has(String name) => findProgram(name, environment) != null;
    if (!has('pacman')) return const UpdateTools();
    final asked = environment['TERMINAL']?.split('/').last;
    return UpdateTools(
      pacman: true,
      checker: has('checkupdates'),
      helper: has('paru')
          ? 'paru'
          : has('yay')
          ? 'yay'
          : null,
      terminals: {
        for (final name in _known.keys)
          if (has(name)) name,
      },
      preferred: has('xdg-terminal-exec') ? 'xdg-terminal-exec' : asked,
    );
  }

  final bool pacman, checker;

  /// The program that knows the AUR.
  final String? helper;
  final Set<String> terminals;

  /// What the system says to use.
  final String? preferred;

  /// How to start [command] in the terminal that was [chosen], or null when
  /// there is none.
  List<String>? inTerminal(String chosen, List<String> command) {
    if (!terminals.contains(chosen) && preferred == 'xdg-terminal-exec') {
      return [preferred!, ...command];
    }
    final name = terminals.contains(chosen)
        ? chosen
        : terminals.contains(preferred)
        ? preferred
        : terminals.firstOrNull;
    return name == null ? null : [name, ..._known[name]!.run, ...command];
  }
}

/// [UpdateTools.terminals] has the same name.
const _known = terminals;

typedef ProgramResult = ({int code, String out, String error});

/// Runs the programs. Tests have their own.
class UpdateRunner {
  const UpdateRunner();

  /// A program that only reads, stopped when it takes too long.
  Future<ProgramResult> read(List<String> command) async {
    final process = await Process.start(
      command.first,
      command.sublist(1),
      environment: const {'LC_ALL': 'C'},
    );
    unawaited(process.stdin.close().catchError((_) {}));
    final out = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final error = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final late = Timer(const Duration(minutes: 2), process.kill);
    try {
      final code = await process.exitCode;
      return (code: code, out: await out, error: await error);
    } finally {
      late.cancel();
    }
  }

  /// Whether the servers of the packages can be found at all.
  Future<bool> online() async {
    try {
      final found = await InternetAddress.lookup('archlinux.org')
          .timeout(const Duration(seconds: 5));
      return found.isNotEmpty;
    } on Object {
      return false;
    }
  }

  /// Starts a terminal and ends when it closes.
  Future<void> terminal(List<String> command, {void Function()? onOpen}) =>
      runTerminal(command, onOpen: onOpen);
}

final updateRunnerProvider = Provider((ref) => const UpdateRunner());

final updateToolsProvider = Provider(
  (ref) => UpdateTools.find(ref.watch(startupEnvironmentProvider).values),
);

/// What a terminal runs: the command in sight, and the command itself only
/// after Enter.
List<String> visibleUpdate(List<String> command) => [
  '/bin/sh',
  '-c',
  r'''printf '$ %s\n\nPress Enter to start, or close this window. ' "$*"
read -r _ || exit 0
echo
"$@"
code=$?
if [ "$code" -eq 0 ]; then printf '\nDone.'; else printf '\nStopped with code %s.' "$code"; fi
printf ' Press Enter to close.'
read -r _''',
  'sh',
  ...command,
];

enum UpdatesPhase { idle, checking, terminal }

enum UpdatesProblem { offline, busy, server, tool, terminal }

/// The last answer of each source and what goes on now.
@immutable
class UpdatesState {
  const UpdatesState({
    this.phase = UpdatesPhase.idle,
    this.system,
    this.aur,
    this.aurAsked = false,
    this.problem,
    this.checkedAt,
  });
  final UpdatesPhase phase;

  /// The packages of each source. Null when it could not say.
  final int? system, aur;

  /// Whether the AUR was part of the last check.
  final bool aurAsked;

  /// Why there is no answer at all.
  final UpdatesProblem? problem;

  /// When at least one source last answered.
  final DateTime? checkedAt;

  bool get aurFailed => aurAsked && aur == null;

  /// Null when no source answered.
  int? get total =>
      system == null && aur == null ? null : (system ?? 0) + (aur ?? 0);

  /// Every source that was asked said that there is nothing.
  bool get upToDate => system == 0 && (!aurAsked || aur == 0);

  UpdatesState now(UpdatesPhase phase) => UpdatesState(
    phase: phase,
    system: system,
    aur: aur,
    aurAsked: aurAsked,
    problem: problem,
    checkedAt: checkedAt,
  );

  @override
  bool operator ==(Object other) =>
      other is UpdatesState &&
      phase == other.phase &&
      system == other.system &&
      aur == other.aur &&
      aurAsked == other.aurAsked &&
      problem == other.problem &&
      checkedAt == other.checkedAt;
  @override
  int get hashCode =>
      Object.hash(phase, system, aur, aurAsked, problem, checkedAt);
}

/// Null when [result] is a failure.
int? countUpdates(ProgramResult result, {required bool helper}) {
  final lines = const LineSplitter()
      .convert(result.out)
      .where((line) => line.contains(' -> ') && !line.endsWith('[ignored]'))
      .length;
  if (result.code == 0) return lines;
  // checkupdates ends with 2 when there is nothing. The helpers end with 1
  // then, the same as after an error, but they say nothing.
  if (!helper) return result.code == 2 ? 0 : null;
  final errors = const LineSplitter()
      .convert(result.error)
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty && !line.startsWith('warning'));
  return result.code == 1 && result.out.trim().isEmpty && errors.isEmpty
      ? 0
      : null;
}

final updatesProvider = NotifierProvider<Updates, UpdatesState>(Updates.new);

class Updates extends Notifier<UpdatesState> {
  Timer? _next;
  bool _seen = false;
  var _request = 0;

  @override
  UpdatesState build() {
    ref
      ..onCancel(() {
        _seen = false;
        _next?.cancel();
      })
      ..onResume(() {
        _seen = true;
        _plan();
      })
      ..onDispose(() => _next?.cancel())
      ..listen(
        shellSettingsProvider.select(
          (s) => (
            checkUpdatesOption.read(s),
            updatesEveryOption.read(s),
            updatesAurOption.read(s),
          ),
        ),
        (before, now) {
          if (!now.$1) {
            // Whatever is still on its way no longer counts.
            _request++;
            _next?.cancel();
            if (state.phase == UpdatesPhase.checking) {
              state = state.now(UpdatesPhase.idle);
            }
          } else if (before?.$1 != true || before?.$3 != now.$3) {
            if (state.phase == UpdatesPhase.checking) {
              _request++;
              state = state.now(UpdatesPhase.idle);
            }
            unawaited(check());
          } else {
            _plan();
          }
        },
      );
    _seen = true;
    scheduleMicrotask(_plan);
    return const UpdatesState();
  }

  ShellSettings get _settings => ref.read(shellSettingsProvider);

  Duration? get _every => switch (updatesEveryOption.read(_settings)) {
    '1h' => const Duration(hours: 1),
    '1d' => const Duration(days: 1),
    'never' => null,
    _ => const Duration(hours: 6),
  };

  DateTime? _asked;

  /// Waits until the last check is too old, or checks now when it is.
  void _plan() {
    _next?.cancel();
    if (!ref.mounted || !_seen || !checkUpdatesOption.read(_settings)) return;
    final every = _every;
    if (every == null || state.phase != UpdatesPhase.idle) return;
    final asked = _asked;
    if (asked == null) return unawaited(check());
    // After a failure it waits less, but it never hurries.
    final wait = state.problem == null ? every : const Duration(minutes: 30);
    final left = wait - DateTime.now().difference(asked);
    if (left <= Duration.zero) return unawaited(check());
    // A long timer does not count the time asleep. This one looks again.
    const step = Duration(minutes: 10);
    _next = Timer(left < step ? left : step, _plan);
  }

  /// Looks for the tools again, then checks.
  Future<void> checkAgain() {
    ref.invalidate(updateToolsProvider);
    return check();
  }

  Future<void> check() async {
    final tools = ref.read(updateToolsProvider);
    if (!tools.pacman ||
        !checkUpdatesOption.read(_settings) ||
        state.phase != UpdatesPhase.idle) {
      return;
    }
    _next?.cancel();
    if (!tools.checker) {
      state = UpdatesState(
        problem: UpdatesProblem.tool,
        checkedAt: state.checkedAt,
      );
      return;
    }
    final request = ++_request;
    final runner = ref.read(updateRunnerProvider), before = state.checkedAt;
    final helper = updatesAurOption.read(_settings) ? tools.helper : null;
    _asked = DateTime.now();
    state = state.now(UpdatesPhase.checking);

    Future<(int?, String)> ask(List<String> command, bool helper) async {
      try {
        final result = await runner.read(command);
        return (
          countUpdates(result, helper: helper),
          '${result.error}\n${result.out}',
        );
      } on Object {
        return (null, '');
      }
    }

    // One after the other: both can use a lot of the processor.
    final system = await ask(['checkupdates', '--nocolor'], false);
    final aur = helper == null
        ? null
        : await ask([helper, '-Qua', '--color', 'never'], true);
    UpdatesProblem? problem;
    if (system.$1 == null && aur?.$1 == null) {
      problem = !await runner.online()
          ? UpdatesProblem.offline
          : system.$2.contains(RegExp('lock', caseSensitive: false))
          ? UpdatesProblem.busy
          : UpdatesProblem.server;
    }
    if (!ref.mounted || request != _request) return;
    state = UpdatesState(
      system: system.$1,
      aur: aur?.$1,
      aurAsked: aur != null,
      problem: problem,
      checkedAt: problem == null ? DateTime.now() : before,
    );
    _plan();
  }

  /// The whole update, never a part of it.
  static List<String> command(UpdateTools tools, UpdatesState state) =>
      tools.helper != null && state.aurAsked && !state.aurFailed
      ? [tools.helper!, '-Syu']
      : const ['sudo', 'pacman', '-Syu'];

  bool get canUpdate =>
      ref.read(updateToolsProvider).inTerminal('', const []) != null;

  /// Opens the terminal with the command in it. [onOpen] is called when it is
  /// there.
  Future<void> update({void Function()? onOpen}) async {
    final tools = ref.read(updateToolsProvider);
    final start = tools.inTerminal(
      updatesTerminalOption.read(_settings),
      visibleUpdate(command(tools, state)),
    );
    if (start == null || state.phase != UpdatesPhase.idle) return;
    _next?.cancel();
    state = state.now(UpdatesPhase.terminal);
    var opened = true;
    try {
      await ref.read(updateRunnerProvider).terminal(start, onOpen: onOpen);
    } on Object {
      opened = false;
    }
    if (!ref.mounted) return;
    if (opened) {
      state = state.now(UpdatesPhase.idle);
      return check();
    }
    state = UpdatesState(
      problem: UpdatesProblem.terminal,
      checkedAt: state.checkedAt,
    );
    _plan();
  }
}

/// Whether anything about updates can be shown on this system.
bool canUpdateSystem(WidgetRef ref) =>
    ref.watch(updateToolsProvider.select((tools) => tools.pacman));
