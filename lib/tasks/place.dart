// SPDX-License-Identifier: GPL-3.0-only
/// Where the window is. SPEC 23.1.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:ui';

import 'package:denial_flutter_sdk/plugin_settings.dart';

const windowSize = Size(1000, 704), windowLeast = Size(620, 488);

/// The room between a window and the bars, both sides together.
const windowGap = 21.2;

/// Where the window can be when [free] is what the bars leave.
Rect roomFor(Rect free) => Rect.fromCenter(
  center: free.center,
  width: max(0, free.width - windowGap),
  height: max(0, free.height - windowGap),
);

double _fit(double value, double least, double most) =>
    value.clamp(min(least, most), most);

/// The saved place, whole in [room], or the middle of it.
Rect placeWindow(Rect? saved, Rect room) {
  final size = saved?.size ?? windowSize;
  final width = _fit(size.width, windowLeast.width, room.width);
  final height = _fit(size.height, windowLeast.height, room.height);
  if (saved == null) {
    return Rect.fromCenter(center: room.center, width: width, height: height);
  }
  return Rect.fromLTWH(
    saved.left.clamp(room.left, max(room.left, room.right - width)),
    saved.top.clamp(room.top, max(room.top, room.bottom - height)),
    width,
    height,
  );
}

/// The sides that are pulled: -1 is left or top, 1 is right or bottom.
typedef Pull = ({int x, int y});

Rect resizeWindow(Rect from, Pull pull, Offset by, Rect room) {
  var Rect(:left, :top, :right, :bottom) = from;
  final width = min(windowLeast.width, room.width);
  final height = min(windowLeast.height, room.height);
  if (pull.x < 0) {
    left = (left + by.dx).clamp(room.left, max(room.left, right - width));
  }
  if (pull.x > 0) {
    right = (right + by.dx).clamp(min(room.right, left + width), room.right);
  }
  if (pull.y < 0) {
    top = (top + by.dy).clamp(room.top, max(room.top, bottom - height));
  }
  if (pull.y > 0) {
    bottom = (bottom + by.dy).clamp(
      min(room.bottom, top + height),
      room.bottom,
    );
  }
  return Rect.fromLTRB(left, top, right, bottom);
}

/// The place on each monitor, by the name of the monitor.
const placeOption = TextOption('licorice_flexbar.tasks_place');

Map<String, Rect> readPlaces(String saved) {
  if (saved.isEmpty) return const {};
  try {
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(saved) as Map<String, Object?>).entries)
        if (value case [
          final num x,
          final num y,
          final num width,
          final num height,
        ])
          key: Rect.fromLTWH(
            x.toDouble(),
            y.toDouble(),
            width.toDouble(),
            height.toDouble(),
          ),
    };
  } on Object {
    return const {};
  }
}

String writePlaces(Map<String, Rect> places) => jsonEncode({
  for (final MapEntry(key: name, value: place) in places.entries)
    name: [
      for (final side in [place.left, place.top, place.width, place.height])
        side.round(),
    ],
});
