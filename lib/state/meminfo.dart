// SPDX-License-Identifier: GPL-3.0-only
/// The memory in use. Denial has no such meter, so this reads `/proc/meminfo`,
/// and only while something that shows it can be seen.
library;

import 'dart:async';
import 'dart:io';

import 'package:denial_sdk/system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The share of the memory in use, or null without a reading.
double? memoryUsed(String meminfo) {
  int? field(String name) => switch (RegExp(
    '^$name:\\s*(\\d+) kB\$',
    multiLine: true,
  ).firstMatch(meminfo)) {
    final match? => int.tryParse(match[1]!),
    null => null,
  };
  final total = field('MemTotal'), free = field('MemAvailable');
  if (total == null || free == null || total <= 0) return null;
  return ((total - free) / total).clamp(0.0, 1.0);
}

final meminfoReaderProvider = Provider<Future<String> Function()>(
  (_) =>
      () => File('/proc/meminfo').readAsString(),
);

const memoryInterval = Duration(seconds: 2);

final memoryProvider = NotifierProvider.autoDispose<MemoryMeter, LoadSeries>(
  MemoryMeter.new,
);

class MemoryMeter extends Notifier<LoadSeries> {
  Timer? _timer;
  bool _reading = false;

  @override
  LoadSeries build() {
    _start();
    // Nobody looks: every view is hidden or gone.
    ref
      ..onCancel(_stop)
      ..onResume(_start)
      ..onDispose(_stop);
    return LoadSeries.empty;
  }

  void _start() {
    _timer ??= Timer.periodic(memoryInterval, (_) => _read());
    unawaited(Future.microtask(_read));
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _read() async {
    if (_reading || _timer == null || !ref.mounted) return;
    _reading = true;
    double? used;
    try {
      used = memoryUsed(await ref.read(meminfoReaderProvider)());
    } on Object {
      used = null;
    } finally {
      _reading = false;
    }
    if (!ref.mounted) return;
    // Without a reading there is no number, not the last one.
    state = used == null ? LoadSeries.empty : state.append(used);
  }
}
