// SPDX-License-Identifier: GPL-3.0-only
/// The cover as a circle with a soft edge. It is worked out once for each
/// track, away from the thread that draws, so that a frame has no clip and no
/// extra layer.
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

/// The transparent pixels around the round cover.
const faceEdge = 1;

/// From a decoded [cover], which stays with the caller, to a circle of [size]
/// device pixels.
Future<ui.Image?> roundCover(ui.Image cover, int size) async {
  final width = cover.width, height = cover.height;
  final data = await cover.toByteData();
  if (data == null) return null;
  final pixels = data.buffer.asUint8List();
  final baked = await Isolate.run(() => bakeFace(pixels, width, height, size));
  final across = size + 2 * faceEdge, done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    baked,
    across,
    across,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}

/// All the work on the pixels of a cover, which are RGBA.
Uint8List bakeFace(Uint8List pixels, int width, int height, int size) =>
    _face(_square(pixels, width, height, size), size);

/// The middle square of a picture as [size] by [size] pixels, RGB from 0 to
/// 255. Every pixel is the mean of what it covers.
Float32List _square(Uint8List pixels, int width, int height, int size) {
  final side = min(width, height), out = Float32List(3 * size * size);
  final left = (width - side) / 2, top = (height - side) / 2;
  final step = side / size, parts = max(1, step.ceil());
  final share = 1 / (parts * parts);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final to = 3 * (y * size + x);
      for (var py = 0; py < parts; py++) {
        final sy = (top + (y + (py + 0.5) / parts) * step - 0.5).clamp(
          0.0,
          height - 1.0,
        );
        final y0 = sy.floor(), y1 = min(y0 + 1, height - 1), fy = sy - y0;
        for (var px = 0; px < parts; px++) {
          final sx = (left + (x + (px + 0.5) / parts) * step - 0.5).clamp(
            0.0,
            width - 1.0,
          );
          final x0 = sx.floor(), x1 = min(x0 + 1, width - 1), fx = sx - x0;
          final a = 4 * (y0 * width + x0), b = 4 * (y0 * width + x1);
          final c = 4 * (y1 * width + x0), d = 4 * (y1 * width + x1);
          for (var i = 0; i < 3; i++) {
            final upper = pixels[a + i] * (1 - fx) + pixels[b + i] * fx;
            final lower = pixels[c + i] * (1 - fx) + pixels[d + i] * fx;
            out[to + i] += (upper * (1 - fy) + lower * fy) * share;
          }
        }
      }
    }
  }
  return out;
}

/// The cover as a circle with a soft edge.
Uint8List _face(Float32List square, int size) {
  final across = size + 2 * faceEdge, out = Uint8List(4 * across * across);
  final radius = size / 2, middle = across / 2;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final dx = x + faceEdge + 0.5 - middle, dy = y + faceEdge + 0.5 - middle;
      final cover = (radius + 0.5 - sqrt(dx * dx + dy * dy)).clamp(0.0, 1.0);
      if (cover == 0) continue;
      final from = 3 * (y * size + x);
      final to = 4 * ((y + faceEdge) * across + x + faceEdge);
      for (var i = 0; i < 3; i++) {
        out[to + i] = (square[from + i] * cover).round();
      }
      out[to + 3] = (255 * cover).round();
    }
  }
  return out;
}
