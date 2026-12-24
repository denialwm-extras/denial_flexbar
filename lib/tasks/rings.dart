// SPDX-License-Identifier: GPL-3.0-only
library;

import 'dart:math';
import 'dart:typed_data';

/// The last readings of one number, the oldest first. What is not known is
/// "not a number".
class Ring {
  static const size = 50;
  final _values = Float32List(size);
  int _next = 0, length = 0;

  void add(double? value) {
    _values[_next] = value ?? double.nan;
    _next = (_next + 1) % size;
    if (length < size) length++;
  }

  double operator [](int i) => _values[(_next - length + i) % size];
  double? get last =>
      length == 0 || this[length - 1].isNaN ? null : this[length - 1];
  double get top {
    var top = 0.0;
    for (var i = 0; i < length; i++) {
      if (this[i] > top) top = this[i];
    }
    return top;
  }
}

/// What a row of the table keeps for its lines.
class RowRings {
  final cpu = Ring(), memory = Ring(), read = Ring(), write = Ring();
  final gpu = Ring();
  void add(double? c, int m, double? r, double? w, double? g) {
    cpu.add(c);
    memory.add(m.toDouble());
    read.add(r);
    write.add(w);
    gpu.add(g);
  }
}

/// The next of 1, 2, 5, 10, 20… that [value] fits below.
double roundUp(double value, {double least = 1}) {
  if (value <= least) return least;
  final ten = pow(10, (log(value) / ln10).floor()).toDouble();
  for (final step in const [1, 2, 5, 10]) {
    if (value <= step * ten) return step * ten;
  }
  return 20 * ten;
}

/// The top of a graph. It grows at once, and only shrinks when nothing in the
/// whole graph needed it, so it does not jump up and down.
class GraphTop {
  double value = 1000;
  void fit(Iterable<Ring> rings) {
    value = roundUp(rings.fold(0.0, (top, r) => max(top, r.top)), least: 1000);
  }
}
