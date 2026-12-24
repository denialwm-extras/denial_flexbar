// SPDX-License-Identifier: GPL-3.0-only
/// Starts a program in a window of its own.
///
/// The bar runs inside of the compositor, which has no address of its own
/// screen in its environment: a terminal started with that environment ends at
/// once. Denial gives the address to the programs it starts itself. Here it is
/// found again from the sockets this process listens on.
library;

import 'dart:async';
import 'dart:io';

/// What only the compositor, or the system service around it, may read. It
/// follows the list of Denial for the programs it starts.
const _ours = {
  'AQ_DRM_DEVICES', 'DENIAL_BIG_CPUS', 'DENIAL_CPU_PLACEMENT', //
  'DENIAL_LAUNCH_REQUEST_ID', 'DENIAL_LITTLE_CPUS', 'DENIAL_NO_RT',
  'DENIAL_NO_VULKAN', 'DESKTOP_STARTUP_ID', 'DISPLAY', 'GBM_BACKEND',
  'HYPRLAND_INSTANCE_SIGNATURE', 'I3SOCK', 'LIBSEAT_BACKEND', 'LISTEN_FDNAMES',
  'LISTEN_FDS', 'LISTEN_PID', 'NIRI_SOCKET', 'NOTIFY_SOCKET', 'NO_COLOR',
  'RIVER_SOCKET', 'SWAYSOCK', 'SYSTEMD_EXEC_PID', 'WATCHDOG_PID',
  'WATCHDOG_USEC', 'WAYFIRE_SOCKET', 'WAYLAND_DISPLAY', 'WAYLAND_SOCKET',
  'WLR_DRM_DEVICES', 'WLR_RENDERER', 'XDG_ACTIVATION_TOKEN',
  '__EGL_VENDOR_LIBRARY_FILENAMES',
};

/// The number and the path of each socket in the text of /proc/net/unix.
Iterable<(String, String)> _sockets(String table) sync* {
  for (final line in table.split('\n').skip(1)) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length > 7) yield (parts[6], parts.sublist(7).join(' '));
  }
}

/// The names of the screens that this process serves, or null for one that is
/// not there. [table] is the text of /proc/net/unix and [held] has the numbers
/// of the sockets this process has.
({String? wayland, String? x11}) servedScreens(
  String table,
  Set<String> held,
  String? runtimeFolder,
) {
  String? wayland, x11;
  for (final (number, path) in _sockets(table)) {
    if (!held.contains(number)) continue;
    final cut = path.lastIndexOf('/');
    if (cut < 0) continue;
    final folder = path.substring(0, cut), name = path.substring(cut + 1);
    if (folder == runtimeFolder && RegExp(r'^wayland-\d+$').hasMatch(name)) {
      wayland ??= name;
    } else if (folder.endsWith('/tmp/.X11-unix') &&
        RegExp(r'^X\d+$').hasMatch(name)) {
      x11 ??= ':${name.substring(1)}';
    }
  }
  return (wayland: wayland, x11: x11);
}

/// The [environment] of this process, made right for a program with a window.
Map<String, String> windowEnvironment(
  Map<String, String> environment,
  ({String? wayland, String? x11}) served,
) {
  // Without sockets of its own the bar is a guest, and the values are right.
  final wayland = served.wayland ?? environment['WAYLAND_DISPLAY'];
  final x11 =
      served.x11 ?? (served.wayland == null ? environment['DISPLAY'] : null);
  return {
    for (final MapEntry(:key, :value) in environment.entries)
      if (!_ours.contains(key)) key: value,
    'WAYLAND_DISPLAY': ?wayland,
    'DISPLAY': ?x11,
  };
}

Future<({String? wayland, String? x11})> _served() async {
  try {
    final held = <String>{};
    await for (final file in Directory('/proc/self/fd').list()) {
      try {
        final target = await Link(file.path).target();
        if (target.startsWith('socket:[')) {
          held.add(target.substring(8, target.length - 1));
        }
      } on FileSystemException {
        // It was closed in the meantime.
      }
    }
    return servedScreens(
      await File('/proc/net/unix').readAsString(),
      held,
      Platform.environment['XDG_RUNTIME_DIR'],
    );
  } on Object {
    return (wayland: null, x11: null);
  }
}

/// Starts a terminal and ends when it closes. It writes to nothing of ours and
/// has a session of its own, so a restart of the shell cannot stop what runs
/// in it half way. [onOpen] says that it stays open. One that fails at once
/// never opened, and throws.
Future<void> runTerminal(
  List<String> command, {
  void Function()? onOpen,
}) async {
  final watch = Stopwatch()..start();
  final process = await Process.start(
    '/bin/sh',
    [
      '-c',
      r'''exec </dev/null >/dev/null 2>&1
command -v setsid && exec setsid -w "$@"
exec "$@"''',
      'sh',
      ...command,
    ],
    environment: windowEnvironment(Platform.environment, await _served()),
    includeParentEnvironment: false,
    workingDirectory: Platform.environment['HOME'],
  );
  unawaited(process.stdin.close().catchError((_) {}));
  unawaited(process.stdout.drain<void>());
  unawaited(process.stderr.drain<void>());
  final opened = Timer(const Duration(milliseconds: 900), () => onOpen?.call());
  final code = await process.exitCode;
  opened.cancel();
  if (code == 126 || code == 127 || code != 0 && watch.elapsed.inSeconds < 3) {
    throw ProcessException(command.first, command.sublist(1), '', code);
  }
}
