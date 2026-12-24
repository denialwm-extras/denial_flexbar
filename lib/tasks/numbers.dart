// SPDX-License-Identifier: GPL-3.0-only
/// How the Task Manager writes its numbers.
library;

String percent(double? share, {int places = 0}) =>
    share == null ? '–' : '${(share * 100).toStringAsFixed(places)}%';

String _short(double value) => value >= 100 || value == value.roundToDouble()
    ? value.round().toString()
    : value.toStringAsFixed(1);

(String, String) _unit(double bytes, int step, int from) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
  var value = bytes, i = 0;
  while (i < units.length - 1 && (value.round() >= 1000 || i < from)) {
    value /= step;
    i++;
  }
  return (i < 3 && value >= 10 ? '${value.round()}' : _short(value), units[i]);
}

/// Memory is counted in steps of 1024, as the chips are.
String memorySize(num bytes) {
  final (value, unit) = _unit(bytes.toDouble(), 1024, 2);
  return '$value $unit';
}

/// "2.1 / 16 GB", with the unit once when it is the same.
(String, String) memoryPair(int used, int total) {
  final (a, unitA) = _unit(used.toDouble(), 1024, 3);
  final (b, unitB) = _unit(total.toDouble(), 1024, 3);
  return (unitA == unitB ? a : '$a $unitA', '$b $unitB');
}

/// Disks and speeds are sold in steps of 1000.
String speed(double? bytes) {
  if (bytes == null) return '–';
  final (value, unit) = _unit(bytes, 1000, 0);
  return '$value $unit/s';
}

String diskPair(int used, int total) {
  final (a, unitA) = _unit(used.toDouble(), 1000, 0);
  final (b, unitB) = _unit(total.toDouble(), 1000, 0);
  return '${unitA == unitB ? a : '$a $unitA'} of $b $unitB';
}

String clockTime(DateTime at) =>
    '${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}';

String count(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : many ?? '${one}s'}';

/// For a screen reader, which says a unit letter by letter.
String spoken(String value) => value
    .replaceAll('%', ' percent')
    .replaceAll('/s', ' per second')
    .replaceAllMapped(
      RegExp(r' ([KMGTP]?B)\b'),
      (m) => switch (m[1]) {
        'KB' => ' kilobytes',
        'MB' => ' megabytes',
        'GB' => ' gigabytes',
        'TB' => ' terabytes',
        'PB' => ' petabytes',
        _ => ' bytes',
      },
    );
