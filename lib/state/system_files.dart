// SPDX-License-Identifier: GPL-3.0-only
/// Two readings that Denial does not have, from the files of the kernel, and
/// only while something that shows them can be seen.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads again and again while somebody looks.
abstract class PolledReading<T> extends Notifier<T?> {
  Duration get interval;
  Future<T?> read();

  Timer? _timer;
  bool _reading = false;

  @override
  T? build() {
    _start();
    ref
      ..onCancel(stop)
      ..onResume(_start)
      ..onDispose(stop);
    return null;
  }

  void _start() {
    _timer ??= Timer.periodic(interval, (_) => _read());
    unawaited(Future.microtask(_read));
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _read() async {
    if (_reading || _timer == null || !ref.mounted) return;
    _reading = true;
    T? value;
    try {
      value = await read();
    } on Object {
      value = null;
    } finally {
      _reading = false;
    }
    if (ref.mounted) state = value;
  }
}

/// The bytes that all network cards received and sent since the start.
typedef NetBytes = ({int down, int up});

NetBytes netBytes(String netDev, bool Function(String name) counts) {
  var down = 0, up = 0;
  for (final line in netDev.split('\n')) {
    final colon = line.indexOf(':');
    if (colon < 0 || !counts(line.substring(0, colon).trim())) continue;
    final fields = line.substring(colon + 1).trim().split(RegExp(r'\s+'));
    if (fields.length < 9) continue;
    down += int.tryParse(fields[0]) ?? 0;
    up += int.tryParse(fields[8]) ?? 0;
  }
  return (down: down, up: up);
}

final netBytesReaderProvider = Provider<Future<NetBytes> Function()>(
  (_) =>
      () async => netBytes(
        await File('/proc/net/dev').readAsString(),
        // Only real cards: what goes through a tunnel or a bridge goes through
        // one of them too.
        (name) =>
            FileSystemEntity.typeSync('/sys/class/net/$name/device') !=
            FileSystemEntityType.notFound,
      ),
);

/// Bytes per second.
typedef NetSpeed = ({double down, double up});

final netSpeedProvider =
    NotifierProvider.autoDispose<NetSpeedReading, NetSpeed?>(
      NetSpeedReading.new,
    );

class NetSpeedReading extends PolledReading<NetSpeed> {
  @override
  Duration get interval => const Duration(seconds: 2);

  NetBytes? _last;
  final _watch = Stopwatch();

  @override
  void stop() {
    super.stop();
    _last = null;
  }

  @override
  Future<NetSpeed?> read() async {
    final now = await ref.read(netBytesReaderProvider)();
    final last = _last, seconds = _watch.elapsedMicroseconds / 1e6;
    _last = now;
    _watch
      ..reset()
      ..start();
    // A card that went away takes its numbers with it.
    if (last == null || now.down < last.down || now.up < last.up) return null;
    if (seconds <= 0) return null;
    return (
      down: (now.down - last.down) / seconds,
      up: (now.up - last.up) / seconds,
    );
  }
}

/// How long a battery lasts, or takes until it is full, from the text of its
/// `uevent` file. Null when it does not say.
Duration? batteryTime(String uevent) {
  final fields = {
    for (final line in uevent.split('\n'))
      if (line.split('=') case [final key, final value])
        key.replaceFirst('POWER_SUPPLY_', ''): value,
  };
  double? number(String name) => double.tryParse(fields[name] ?? '')?.abs();
  final energy = number('ENERGY_NOW') != null;
  final now = number(energy ? 'ENERGY_NOW' : 'CHARGE_NOW');
  final full = number(energy ? 'ENERGY_FULL' : 'CHARGE_FULL');
  final rate = number(energy ? 'POWER_NOW' : 'CURRENT_NOW');
  if (now == null || rate == null || rate <= 0) return null;
  final amount = switch (fields['STATUS']) {
    'Discharging' => now,
    'Charging' when full != null => full - now,
    _ => null,
  };
  if (amount == null || amount <= 0) return null;
  final minutes = (amount / rate * 60).round();
  return minutes > 99 * 60 ? null : Duration(minutes: minutes);
}

final batteryReaderProvider = Provider<Future<String?> Function()>(
  (_) => () async {
    final all = Directory('/sys/class/power_supply').list();
    await for (final supply in all) {
      final text = await File('${supply.path}/uevent').readAsString();
      // Not the battery of a mouse.
      if (text.contains('POWER_SUPPLY_TYPE=Battery') &&
          !text.contains('POWER_SUPPLY_SCOPE=Device')) {
        return text;
      }
    }
    return null;
  },
);

final batteryTimeProvider =
    NotifierProvider.autoDispose<BatteryTimeReading, Duration?>(
      BatteryTimeReading.new,
    );

class BatteryTimeReading extends PolledReading<Duration> {
  @override
  Duration get interval => const Duration(seconds: 30);

  @override
  Future<Duration?> read() async =>
      switch (await ref.read(batteryReaderProvider)()) {
        final text? => batteryTime(text),
        null => null,
      };
}
