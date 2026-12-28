// SPDX-License-Identifier: GPL-3.0-only
// A popup that sits on the screen edge keeps the same curves on its other end.
import 'dart:ui' as ui;

import 'package:licorice_flexbar/fused_shape.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<int>> draw(BarSide s, double px, bool a, bool b) async {
  final rec = ui.PictureRecorder(), c = Canvas(rec)..scale(1 / px);
  paintFused(
    c,
    const Rect.fromLTWH(40, 40, 160, 160),
    s,
    const Color(0xff22211f),
    px,
    flushStart: a,
    flushEnd: b,
  );
  final n = (240 / px).round(), i = await rec.endRecording().toImage(n, n);
  return (await i.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer
      .asUint8List();
}

void main() {
  for (final s in BarSide.values) {
    for (final px in [1.0, 1 / 1.25, 1 / 1.5, .5]) {
      testWidgets('$s $px', (t) async {
        await t.runAsync(() async {
          final n = (240 / px).round(), full = await draw(s, px, false, false);
          for (final flushEnd in [true, false]) {
            final one = await draw(s, px, !flushEnd, flushEnd);
            var worst = 0, ink = 0;
            for (var y = 0; y < n; y++) {
              for (var x = 0; x < n; x++) {
                final along = s.vertical ? y : x, first = along < n / 2;
                // The end that keeps its curves.
                if (first != flushEnd) continue;
                final i = (y * n + x) * 4 + 3;
                final d = (full[i] - one[i]).abs();
                if (d > worst) worst = d;
                ink += one[i];
              }
            }
            expect(ink, greaterThan(0));
            expect(worst, lessThanOrEqualTo(2), reason: 'curve changed');
            // and the flush end stays inside its own box
            for (var y = 0; y < n; y++) {
              for (var x = 0; x < n; x++) {
                final along = (s.vertical ? y : x) * px;
                if (flushEnd ? along < 201 : along > 38) continue;
                expect(one[(y * n + x) * 4 + 3], 0);
              }
            }
          }
        });
      });
    }
  }
}
