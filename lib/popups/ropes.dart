// SPDX-License-Identifier: GPL-3.0-only
/// Three ropes around the cover that swing with the music: bass, middle and
/// high notes. All of them are one mesh with soft edges.
library;

import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../smooth.dart';
import '../state/sound_levels.dart';

/// Pictures of the ropes for each second of music. Every one of them is a new
/// picture of the screen, and that is what costs.
const ropePictures = 30;

/// Triangles with a color for each point, in one draw call.
class ColorMesh {
  ColorMesh(int points, int triangles)
    : _points = Float32List(2 * points),
      _colors = Int32List(points),
      _corners = Uint16List(3 * triangles);
  final Float32List _points;
  final Int32List _colors;
  final Uint16List _corners;
  int _point = 0, _corner = 0;

  int add(double x, double y, int color) {
    _points[2 * _point] = x;
    _points[2 * _point + 1] = y;
    _colors[_point] = color;
    return _point++;
  }

  void triangle(int a, int b, int c) {
    _corners[_corner++] = a;
    _corners[_corner++] = b;
    _corners[_corner++] = c;
  }

  void draw(Canvas canvas) {
    if (_corner == 0) return;
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      Float32List.sublistView(_points, 0, 2 * _point),
      colors: Int32List.sublistView(_colors, 0, _point),
      indices: Uint16List.sublistView(_corners, 0, _corner),
    );
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }
}

/// One rope. [waves] and [knots] are whole numbers, so the line always closes.
class Rope {
  const Rope(
    this.waves,
    this.knots,
    this.turn,
    this.width,
    this.reach,
    this.from,
    this.to,
  );
  final int waves, knots;

  /// Turns of the wave for each second of music, its width, and how far it
  /// swings at most, as a share of the room around the cover.
  final double turn, width, reach;

  /// The bands of the sound that pull it, without the last.
  final int from, to;
}

/// Slow and thick, to quick and thin.
const ropes = [
  Rope(4, 1, .30, 3.4, .43, 0, 4),
  Rope(6, 2, -.38, 2.4, .36, 4, 14),
  Rope(9, 3, .50, 1.6, .27, 14, soundBands),
];

/// What the ropes do.
enum RopeMode {
  /// Nobody sees them.
  hidden,

  /// They swing slowly, without any sound.
  sway,

  /// They follow the music.
  music,
}

/// What moves in the player: the ropes, and the time once a second. There is
/// one timer for both, and none when nothing moves. A [Ticker] would ask for
/// every frame of the monitor.
class RopeMotion extends ChangeNotifier {
  RopeMotion({this.perSecond = ropePictures});
  final int perSecond;

  /// How hard the ropes are pulled when they sway, and how much of their speed
  /// is left then.
  static const _sway = .20, _slow = .25;

  /// How hard each rope is pulled now, from 0 to 1.
  final pull = Float64List(ropes.length)..fillRange(0, ropes.length, _sway);

  /// How far they have run, in seconds at full speed.
  double seconds = 0;

  /// For the line and the time.
  final clock = ValueNotifier(0);

  final _sound = Float64List(ropes.length), _next = Float64List(ropes.length);
  bool _fresh = false, _ticks = false;
  RopeMode _mode = RopeMode.hidden;
  double _speed = 0, _since = 0;

  /// The rest of the change from one mode to the other, in seconds.
  double _change = 0;
  Timer? _timer;
  Duration _pace = Duration.zero;
  int _seen = 0;

  bool get running => _timer != null;

  /// Takes one window of sound, and draws nothing.
  void hear(List<double> bands) {
    for (final (i, rope) in ropes.indexed) {
      var sum = 0.0;
      for (var band = rope.from; band < rope.to; band++) {
        sum += bands[band];
      }
      final loud = (sum / (rope.to - rope.from)).clamp(0.0, 1.0);
      // The loudest since the last picture, so that no beat is lost.
      _next[i] = _fresh ? max(_next[i], loud) : loud;
    }
    _fresh = true;
  }

  /// Sets what moves. [ticks]: the time goes on.
  void set(RopeMode mode, {required bool ticks}) {
    if (mode != _mode) {
      _mode = mode;
      _fresh = false;
      _sound.fillRange(0, _sound.length, _sway);
      _change = mode == RopeMode.hidden ? 0 : .4;
    }
    _ticks = ticks;
    _run();
  }

  void _run() {
    final pace = switch (_mode) {
      RopeMode.music => perSecond,
      RopeMode.sway => _change > 0 ? perSecond : 15,
      RopeMode.hidden => _ticks ? 1 : 0,
    };
    final each = pace == 0
        ? Duration.zero
        : Duration(milliseconds: 1000 ~/ pace);
    if (each == _pace) return;
    _pace = each;
    _timer?.cancel();
    _seen = 0;
    _timer = pace == 0 ? null : Timer.periodic(each, _step);
  }

  void _step(Timer timer) {
    // The timer counts the turns that it missed.
    final passed = (timer.tick - _seen) * _pace.inMilliseconds / 1000;
    _seen = timer.tick;
    _since += passed;
    if (_ticks && _since > .97) {
      _since = 0;
      clock.value++;
    }
    if (_mode == RopeMode.hidden) return;
    if (_fresh) _sound.setAll(0, _next);
    _fresh = false;
    final music = _mode == RopeMode.music;
    final easy = 1 - exp(-passed / .13);
    _speed += ((music ? 1 : _slow) - _speed) * easy;
    for (var i = 0; i < pull.length; i++) {
      final to = music ? _sound[i] : _sway;
      // A string is pulled at once and swings out slowly.
      pull[i] +=
          (to - pull[i]) *
          (music ? 1 - exp(-passed / (to > pull[i] ? .04 : .26)) : easy);
    }
    seconds += passed * _speed;
    if (_change > 0) {
      _change = max(0, _change - passed);
      if (_change < .001) {
        _change = 0;
        _run();
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    clock.dispose();
    super.dispose();
  }
}

class RopesPainter extends CustomPainter {
  RopesPainter({
    required this.moving,
    required this.cover,
    required this.colors,
    required this.pixel,
  }) : super(repaint: moving);
  final RopeMotion moving;
  final double cover, pixel;

  /// One for each rope.
  final List<Color> colors;

  static const steps = 144;

  @override
  void paint(Canvas canvas, Size size) {
    final mesh = ColorMesh(3 * steps * 4, 3 * steps * 6);
    final center = size.center(Offset.zero);
    final room = size.shortestSide / 2 - cover / 2;
    for (var i = 2; i >= 0; i--) {
      final rope = ropes[i], color = colors[i].toARGB32();
      final middle = cover / 2 + room * .52;
      final long = room * rope.reach * (.10 + .90 * moving.pull[i]);
      final phase = 2 * pi * rope.turn * moving.seconds;
      final first = (2 - i) * 4 * steps;
      for (var s = 0; s < steps; s++) {
        final a = 2 * pi * s / steps;
        final w = rope.waves * a + phase, k = rope.knots * a - phase * .4 + i;
        // The swing is not equal all around: that makes it a string.
        final swell = .64 + .36 * sin(k), sw = sin(w);
        final r = middle + long * swell * sw;
        final slope =
            long *
            (swell * rope.waves * cos(w) + .36 * rope.knots * cos(k) * sw);
        final ca = cos(a), sa = sin(a), far = sqrt(r * r + slope * slope);
        final nx = (r * ca + slope * sa) / far;
        final ny = (r * sa - slope * ca) / far;
        final x = center.dx + r * ca, y = center.dy + r * sa;
        final half = rope.width / 2, soft = pixel / 2;
        void side(double by, int color) =>
            mesh.add(x + nx * by, y + ny * by, color);
        side(-half - soft, color & 0xffffff);
        side(-half + soft, color);
        side(half - soft, color);
        side(half + soft, color & 0xffffff);
        final b0 = first + s * 4, b1 = first + (s + 1) % steps * 4;
        for (var j = 0; j < 3; j++) {
          mesh
            ..triangle(b0 + j, b1 + j, b1 + j + 1)
            ..triangle(b0 + j, b1 + j + 1, b0 + j + 1);
        }
      }
    }
    mesh.draw(canvas);
  }

  @override
  bool shouldRepaint(RopesPainter old) =>
      moving != old.moving ||
      cover != old.cover ||
      pixel != old.pixel ||
      !listEquals(colors, old.colors);
}

/// The time line: what was heard, a mark, and what is to come.
class TrackPainter extends CustomPainter {
  TrackPainter({
    required this.clock,
    required this.share,
    required this.at,
    required this.on,
    required this.off,
    required this.pixel,
  }) : super(repaint: clock);
  final Listenable clock;

  /// The place in the track now, from 0 to 1, or null when it is not known.
  final double? Function() share;

  /// Where somebody drags it.
  final double? at;
  final Color on, off;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final share = this.share(), y = size.height / 2;
    void line(double from, double to, Color color, [double high = 4]) {
      if (to - from < pixel) return;
      paintSmooth(
        canvas,
        RRect.fromLTRBR(
          from,
          y - high / 2,
          to,
          y + high / 2,
          const Radius.circular(2),
        ),
        color,
        pixel,
      );
    }

    if (share == null) return line(0, size.width, off);
    final x = 2 + (size.width - 4) * share.clamp(0.0, 1.0);
    line(0, x, on);
    line(x + 10, size.width, off);
    line(x - 2, x + 2, on, 18);
  }

  @override
  bool shouldRepaint(TrackPainter old) =>
      clock != old.clock ||
      at != old.at ||
      on != old.on ||
      off != old.off ||
      pixel != old.pixel;
}
