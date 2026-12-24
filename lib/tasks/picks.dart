// SPDX-License-Identifier: GPL-3.0-only
library;

import 'dart:math';

import 'package:flutter/foundation.dart';

/// Which rows are chosen. They are known by their process, never by their
/// place, so nothing else is chosen when the list moves.
class Picks extends ChangeNotifier {
  Set<Object> keys = const {};

  /// Where the keyboard is, and where a range began.
  Object? cursor, _anchor;

  bool has(Object key) => keys.contains(key);

  void _set(Set<Object> next, Object? at, {bool anchor = true}) {
    keys = next;
    cursor = at;
    if (anchor) _anchor = at;
    notifyListeners();
  }

  void clear() {
    if (keys.isNotEmpty || cursor != null) _set(const {}, null);
  }

  void only(Object key) => _set({key}, key);

  void toggle(Object key) =>
      _set(has(key) ? ({...keys}..remove(key)) : {...keys, key}, key);

  /// Everything between the start of the range and [key].
  void reach(Object key, List<Object> all) {
    final from = all.indexOf(_anchor ?? key), to = all.indexOf(key);
    if (from < 0 || to < 0) return only(key);
    _set(
      all.sublist(min(from, to), max(from, to) + 1).toSet(),
      key,
      anchor: false,
    );
  }

  void everything(List<Object> all) =>
      _set(all.toSet(), cursor ?? all.firstOrNull);

  /// Moves the keyboard by [step] rows.
  void move(int step, List<Object> all, {bool reach = false}) {
    if (all.isEmpty) return;
    final at = cursor == null ? -1 : all.indexOf(cursor!);
    final to = at < 0
        ? (step > 0 ? 0 : all.length - 1)
        : (at + step).clamp(0, all.length - 1);
    if (reach) {
      this.reach(all[to], all);
    } else {
      only(all[to]);
    }
  }

  /// Drops what has ended.
  void keep(bool Function(Object) alive) {
    final cursorGone = cursor != null && !alive(cursor!);
    if (!cursorGone && keys.every(alive)) return;
    if (_anchor != null && !alive(_anchor!)) _anchor = null;
    _set(keys.where(alive).toSet(), cursorGone ? null : cursor, anchor: false);
  }
}
