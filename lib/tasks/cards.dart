// SPDX-License-Identifier: GPL-3.0-only
/// The memory and the model of the graphics cards, and what each process uses
/// of them. Denial gives their load and their temperature.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'model.dart';

typedef _Device = Pointer<Void>;

class CardReader {
  CardReader({this.root = '', this.library = 'libnvidia-ml.so.1'});
  final String root, library;
  List<(String, String)>? _found;
  _Nvidia? _nvidia;
  var _noNvidia = false;

  /// Cards with their folder. The one of NVIDIA is asked in another way.
  List<(String, String)> get _paths => _found ??= () {
    final found = <(String, String)>[];
    try {
      for (final entry in Directory('$root/sys/class/drm').listSync()) {
        final name = entry.path.substring(entry.path.lastIndexOf('/') + 1);
        if (RegExp(r'^card\d+$').hasMatch(name)) {
          found.add((name, '${entry.path}/device'));
        }
      }
    } on FileSystemException {
      // No card.
    }
    return found..sort((a, b) => a.$1.compareTo(b.$1));
  }();

  static String? _line(String path) {
    try {
      final text = File(path).readAsStringSync().trim();
      return text.isEmpty ? null : text;
    } on FileSystemException {
      return null;
    }
  }

  bool _asleep(String path) =>
      _line('$path/power/runtime_status') == 'suspended';

  /// The driver, unless a card of it sleeps: to ask would wake it.
  _Nvidia? _awake() {
    if (_noNvidia) return null;
    final cards = [
      for (final (_, path) in _paths)
        if (_line('$path/vendor') == '0x10de') path,
    ];
    if (cards.isEmpty) {
      _noNvidia = true;
      return null;
    }
    if (cards.any(_asleep)) return null;
    final driver = _nvidia ??= _Nvidia.open(library);
    if (driver == null) _noNvidia = true;
    return driver;
  }

  List<CardUse> read() => [
    for (final (name, path) in _paths)
      if (_line('$path/mem_info_vram_total') case final total?)
        if (!_asleep(path))
          CardUse(
            name,
            model: _line('$path/product_name'),
            total: int.tryParse(total),
            used: int.tryParse(_line('$path/mem_info_vram_used') ?? ''),
          ),
    ...?_awake()?.cards(),
  ];

  /// Whether the driver says what each process uses.
  bool get tellsProcesses => _awake()?.processes() != null;

  /// From 0 to 1 by process id.
  Map<int, double> processes() => _awake()?.processes() ?? const {};
}

/// The library that comes with the driver of NVIDIA.
class _Nvidia {
  _Nvidia._(this._devices, this._memory, this._name, this._processes);
  final List<_Device> _devices;
  final int Function(_Device, Pointer<Uint64>) _memory;
  final int Function(_Device, Pointer<Utf8>, int) _name;
  final int Function(_Device, Pointer<_Sample>, Pointer<Uint32>, int)?
  _processes;
  final _names = <int, String?>{};

  static _Nvidia? open(String library) {
    try {
      final nvml = DynamicLibrary.open(library);
      final start = nvml.lookupFunction<Int32 Function(), int Function()>(
        'nvmlInit_v2',
      );
      if (start() != 0) return null;
      final count = nvml
          .lookupFunction<
            Int32 Function(Pointer<Uint32>),
            int Function(Pointer<Uint32>)
          >('nvmlDeviceGetCount_v2');
      final device = nvml
          .lookupFunction<
            Int32 Function(Uint32, Pointer<_Device>),
            int Function(int, Pointer<_Device>)
          >('nvmlDeviceGetHandleByIndex_v2');
      final devices = using((arena) {
        final number = arena<Uint32>(), out = arena<_Device>();
        if (count(number) != 0) return <_Device>[];
        return [
          for (var i = 0; i < number.value; i++)
            if (device(i, out) == 0) out.value,
        ];
      });
      if (devices.isEmpty) return null;
      return _Nvidia._(
        devices,
        nvml.lookupFunction<
          Int32 Function(_Device, Pointer<Uint64>),
          int Function(_Device, Pointer<Uint64>)
        >('nvmlDeviceGetMemoryInfo'),
        nvml.lookupFunction<
          Int32 Function(_Device, Pointer<Utf8>, Uint32),
          int Function(_Device, Pointer<Utf8>, int)
        >('nvmlDeviceGetName'),
        nvml.providesSymbol('nvmlDeviceGetProcessUtilization')
            ? nvml.lookupFunction<
                Int32 Function(
                  _Device,
                  Pointer<_Sample>,
                  Pointer<Uint32>,
                  Uint64,
                ),
                int Function(_Device, Pointer<_Sample>, Pointer<Uint32>, int)
              >('nvmlDeviceGetProcessUtilization')
            : null,
      );
    } on ArgumentError {
      return null;
    }
  }

  List<CardUse> cards() => using((arena) {
    // Total, free and used.
    final memory = arena<Uint64>(3);
    return [
      for (final (i, device) in _devices.indexed)
        () {
          final model = _names.putIfAbsent(i, () {
            final text = arena<Uint8>(96).cast<Utf8>();
            return _name(device, text, 96) == 0 ? text.toDartString() : null;
          });
          final known = _memory(device, memory) == 0;
          return CardUse(
            'nvml$i',
            model: model,
            total: known ? memory[0] : null,
            used: known ? memory[2] : null,
          );
        }(),
    ];
  });

  static const _notFound = 6, _tooSmall = 7;

  /// Null when no card can tell.
  Map<int, double>? processes() {
    final ask = _processes;
    if (ask == null) return null;
    Map<int, double>? found;
    // The driver keeps some seconds. Only the last two count, as for the rest.
    final since = DateTime.now().microsecondsSinceEpoch - 2000000;
    using((arena) {
      final count = arena<Uint32>();
      for (final device in _devices) {
        count.value = 0;
        final size = ask(device, nullptr, count, since);
        if (size == 0 || size == _notFound) found ??= {};
        if (size != _tooSmall || count.value == 0) continue;
        final samples = arena<_Sample>(count.value);
        if (ask(device, samples, count, since) != 0) continue;
        final sums = <int, (int, int)>{};
        for (var i = 0; i < count.value; i++) {
          final sample = samples[i];
          if (sample.pid == 0 || sample.load > 100) continue;
          final (sum, times) = sums[sample.pid] ?? (0, 0);
          sums[sample.pid] = (sum + sample.load, times + 1);
        }
        final all = found ??= {};
        for (final MapEntry(key: pid, value: (sum, times)) in sums.entries) {
          all[pid] = ((all[pid] ?? 0) + sum / times / 100).clamp(0.0, 1.0);
        }
      }
    });
    return found;
  }
}

final class _Sample extends Struct {
  @Uint32()
  external int pid;
  @Uint64()
  external int time;
  @Uint32()
  external int load;
  @Uint32()
  external int memory;
  @Uint32()
  external int encoder;
  @Uint32()
  external int decoder;
}
