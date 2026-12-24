// SPDX-License-Identifier: GPL-3.0-only
/// How loud each band of what the computer plays is, for the ropes of the
/// Media panel. It hears the output of the speakers, never the microphone,
/// keeps nothing, and runs only while something moves with it.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:denial_flutter_sdk/environment.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'updates.dart' show findProgram;

const soundBands = 24;
const _rate = 24000, _window = 1024;

/// No more pictures than this in a second.
const _frame = Duration(milliseconds: 33);

/// Turns samples into [soundBands] numbers from 0 to 1, from 60 Hz to 12 kHz.
class BandAnalysis {
  BandAnalysis() {
    for (var i = 0; i < _window; i++) {
      _shape[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / (_window - 1));
    }
    for (var i = 0; i < _window ~/ 2; i++) {
      _cos[i] = math.cos(2 * math.pi * i / _window);
      _sin[i] = -math.sin(2 * math.pi * i / _window);
    }
    const hertz = _rate / _window;
    for (var band = 0; band <= soundBands; band++) {
      final edge = 60 * math.pow(12000 / 60, band / soundBands);
      _edges[band] = edge / hertz;
    }
  }

  final _samples = Float32List(_window), _shape = Float32List(_window);
  final _cos = Float32List(_window ~/ 2), _sin = Float32List(_window ~/ 2);
  final _re = Float32List(_window), _im = Float32List(_window);
  final _edges = Float32List(soundBands + 1);
  var _at = 0;

  /// The loudest band of the last seconds, so quiet music moves as well.
  var _peak = _floor;
  static const _floor = 0.004;

  final levels = Float32List(soundBands);

  /// Whether the last samples had any sound in them.
  bool heard = false;

  /// Takes 16 bit samples. The bytes of a sample may come apart.
  void add(Uint8List bytes) {
    for (final byte in bytes) {
      final low = _low;
      if (low == null) {
        _low = byte;
        continue;
      }
      _low = null;
      final value = (byte << 8) | low;
      _samples[_at] = (value >= 0x8000 ? value - 0x10000 : value) / 0x8000;
      _at = (_at + 1) % _window;
    }
  }

  int? _low;

  /// Works out [levels] from the last samples.
  void measure() {
    var loudest = 0.0;
    for (var i = 0; i < _window; i++) {
      final sample = _samples[(_at + i) % _window];
      if (sample.abs() > loudest) loudest = sample.abs();
      _re[i] = sample * _shape[i];
      _im[i] = 0;
    }
    heard = loudest > 0.0005;
    if (!heard) {
      for (var band = 0; band < soundBands; band++) {
        levels[band] *= 0.7;
        if (levels[band] < 0.01) levels[band] = 0;
      }
      return;
    }
    _transform();
    var top = 0.0;
    for (var band = 0; band < soundBands; band++) {
      final from = _edges[band], to = _edges[band + 1];
      final first = math.max(1, from.floor());
      final last = math.min(_window ~/ 2 - 1, math.max(first, to.ceil() - 1));
      var most = 0.0;
      for (var bin = first; bin <= last; bin++) {
        final power = _re[bin] * _re[bin] + _im[bin] * _im[bin];
        if (power > most) most = power;
      }
      // High notes carry less, so each octave counts a little more.
      final size =
          math.sqrt(most) /
          (_window / 4) *
          math.pow(from / _edges[0], 0.35).toDouble();
      if (size > top) top = size;
      _sizes[band] = size;
    }
    _peak = math.max(_floor, top > _peak ? top : _peak * 0.995 + top * 0.005);
    for (var band = 0; band < soundBands; band++) {
      final now = math.sqrt((_sizes[band] / _peak).clamp(0.0, 1.0));
      final before = levels[band];
      levels[band] = before + (now - before) * (now > before ? 0.65 : 0.22);
    }
  }

  final _sizes = Float32List(soundBands);

  void _transform() {
    for (var i = 1, j = 0; i < _window; i++) {
      var bit = _window >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final re = _re[i], im = _im[i];
        _re[i] = _re[j];
        _im[i] = _im[j];
        _re[j] = re;
        _im[j] = im;
      }
    }
    for (var length = 2; length <= _window; length <<= 1) {
      final half = length >> 1, step = _window ~/ length;
      for (var start = 0; start < _window; start += length) {
        for (var k = 0; k < half; k++) {
          final c = _cos[k * step], s = _sin[k * step];
          final a = start + k, b = a + half;
          final re = _re[b] * c - _im[b] * s, im = _re[b] * s + _im[b] * c;
          _re[b] = _re[a] - re;
          _im[b] = _im[a] - im;
          _re[a] += re;
          _im[a] += im;
        }
      }
    }
  }
}

/// What is drawn. It tells its listeners at most 30 times a second, and not at
/// all while nothing changes.
class SoundLevels extends ChangeNotifier {
  Float32List bands = Float32List(soundBands);

  /// Two seconds without a sound.
  bool quiet = true;

  /// Lets everybody know after something above changed.
  void changed() => notifyListeners();
}

/// Starts the program that hears the speakers. Null when there is none.
final soundSourceProvider = Provider<Future<Process> Function()?>((ref) {
  final parec = findProgram(
    'parec',
    ref.watch(startupEnvironmentProvider).values,
  );
  return parec == null
      ? null
      : () => Process.start(parec, const [
          '--raw',
          '--device=@DEFAULT_MONITOR@',
          '--format=s16le',
          '--rate=$_rate',
          '--channels=1',
          '--latency-msec=33',
          '--client-name=Flex Bar',
          '--stream-name=Moving ropes',
        ]);
});

/// One reading for everything that moves with the sound. It stops with the
/// last one that watches it.
final soundLevelsProvider = Provider.autoDispose<SoundLevels>((ref) {
  final levels = SoundLevels(), start = ref.watch(soundSourceProvider);
  final hearing = start == null ? null : _Hearing(levels, start);
  ref.onDispose(() {
    hearing?.stop();
    levels.dispose();
  });
  return levels;
});

class _Hearing {
  _Hearing(this.levels, this.start) {
    unawaited(_run());
  }
  final SoundLevels levels;
  final Future<Process> Function() start;
  final _analysis = BandAnalysis();
  final _clock = Stopwatch()..start();
  Process? _process;
  bool _stopped = false;
  Timer? _again;
  var _failures = 0;
  Duration _drawn = Duration.zero, _heard = -const Duration(seconds: 2);

  Future<void> _run() async {
    try {
      final process = await start();
      if (_stopped) {
        process.kill();
        return;
      }
      _process = process;
      unawaited(process.stdin.close().catchError((_) {}));
      unawaited(process.stderr.drain<void>().catchError((_) {}));
      await for (final bytes in process.stdout) {
        if (_stopped) break;
        _failures = 0;
        _take(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
      }
    } on Object {
      // There may be no sound server yet.
    }
    _process = null;
    if (_stopped) return;
    // The output changed or the sound server started again.
    if (++_failures <= 5) {
      _again = Timer(Duration(seconds: _failures), () => unawaited(_run()));
    }
  }

  void _take(Uint8List bytes) {
    _analysis.add(bytes);
    final now = _clock.elapsed;
    if (now - _drawn < _frame - const Duration(milliseconds: 4)) return;
    _drawn = now;
    _analysis.measure();
    if (_analysis.heard) _heard = now;
    final quiet = now - _heard >= const Duration(seconds: 2);
    if (quiet && levels.quiet) return;
    levels
      ..quiet = quiet
      ..bands = _analysis.levels
      ..changed();
  }

  void stop() {
    _stopped = true;
    _again?.cancel();
    _process?.kill();
  }
}

/// Whether the computer saves power now. Read when somebody looks, and then
/// twice a minute.
final savingPowerProvider = FutureProvider.autoDispose<bool>((ref) async {
  final again = Timer(const Duration(seconds: 30), ref.invalidateSelf);
  ref.onDispose(again.cancel);
  try {
    final profile = await ref.watch(powerProfileServiceProvider).read();
    return profile?.startsWith('power-save') ?? false;
  } on Object {
    return false;
  }
});
