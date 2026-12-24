// SPDX-License-Identifier: GPL-3.0-only
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

typedef Space = ({int used, int free, int total});

/// How full the disk at a path is.
class DiskSpace {
  const DiskSpace(this.of);

  /// `statvfs` of the C library. All its first numbers are 64 bits long on the
  /// computers that Denial runs on.
  factory DiskSpace.linux() {
    final int Function(Pointer<Utf8>, Pointer<Uint64>) ask;
    try {
      ask = DynamicLibrary.process()
          .lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Uint64>),
            int Function(Pointer<Utf8>, Pointer<Uint64>)
          >('statvfs');
    } on ArgumentError {
      return DiskSpace((_) => null);
    }
    return DiskSpace(
      (path) => using((arena) {
        final out = arena<Uint64>(32);
        if (ask(path.toNativeUtf8(allocator: arena), out) != 0) return null;
        final size = out[1], all = out[2], free = out[3], mine = out[4];
        return (
          used: (all - free) * size,
          free: mine * size,
          total: all * size,
        );
      }),
    );
  }
  final Space? Function(String path) of;
}
