// SPDX-License-Identifier: GPL-3.0-only
// The wait before the player leaves follows minflair's MediaButton.qml,
// Copyright (C) Omar Obregon (t4lentles5), GPL-3.0. See PROVENANCE.md.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'views.dart';

/// Keeps the last track for a moment. Between two tracks many players say
/// that they have none, and the bar would jump twice.
class PlayerHold extends ChangeNotifier {
  static const wait = Duration(milliseconds: 350);

  PlayerView? get view => _view;
  PlayerView? _view;
  Timer? _leaving;

  void update(PlayerView? next) {
    if (next == null) {
      if (_view != null) _leaving ??= Timer(wait, () => _set(null));
      return;
    }
    _set(next);
  }

  void _set(PlayerView? next) {
    _leaving?.cancel();
    _leaving = null;
    if (next == _view) return;
    _view = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _leaving?.cancel();
    super.dispose();
  }
}
