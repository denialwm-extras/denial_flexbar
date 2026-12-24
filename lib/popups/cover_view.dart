// SPDX-License-Identifier: GPL-3.0-only
/// The round cover of the Media panel. It is only a picture: no color of the
/// panel comes from it.
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../cover_look.dart';
import '../media.dart';
import '../modules/button.dart' show motion;
import '../pictures.dart';
import '../smooth.dart';
import 'parts.dart';

/// Across the round cover: with the ropes around it, and without them.
const coverSize = 196.0, coverAlone = 252.0;

/// The cover at [url], or a note in its place, with [child] on it.
class RoundCover extends ConsumerStatefulWidget {
  const RoundCover({
    super.key,
    required this.url,
    required this.size,
    this.child,
  });
  final String url;

  /// It is read once for all sizes.
  final double size;
  final Widget? child;
  @override
  ConsumerState<RoundCover> createState() => _RoundCoverState();
}

class _RoundCoverState extends ConsumerState<RoundCover>
    with SingleTickerProviderStateMixin {
  /// The one on screen, and the one that goes. Null is the note.
  ui.Image? _face, _before;
  late final _change = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) setState(_forget);
    });
  Object? _wanted;
  int _turn = 0;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Timer? _late;

  /// How long the cover of the track before may stay while the next one loads.
  static const _patience = Duration(milliseconds: 800);

  void _forget() {
    _before?.dispose();
    _before = null;
  }

  void _show(ui.Image? face, int turn) {
    if (!mounted || turn != _turn) return face?.dispose();
    _late?.cancel();
    if (face == null && _face == null) return;
    setState(() {
      _forget();
      _before = _face;
      _face = face;
    });
    _change
      ..duration = motion(context, face == null ? 240 : 320)
      ..value = 0;
    unawaited(_change.forward());
  }

  void _stop() {
    if (_listener case final listener?) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  /// Reads [image] once for each track and scale of the monitor.
  void _load(ImageProvider? image, bool waiting, int size) {
    final wanted = (image, waiting, size);
    if (wanted == _wanted) return;
    _wanted = wanted;
    final turn = ++_turn;
    _stop();
    _late?.cancel();
    // Not while the widgets are built.
    if (image == null && !waiting) {
      return scheduleMicrotask(() => _show(null, turn));
    }
    if (_face != null) _late = Timer(_patience, () => _show(null, turn));
    if (image == null) return;
    final stream = SquareImage(
      image,
      2 * size,
    ).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, _) {
      if (turn != _turn) return info.dispose();
      unawaited(_read(info, size, turn));
      // A moving picture gives its first one only.
      scheduleMicrotask(() {
        if (turn == _turn) _stop();
      });
    }, onError: (_, _) => scheduleMicrotask(() => _show(null, turn)));
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  Future<void> _read(ImageInfo info, int size, int turn) async {
    ui.Image? face;
    try {
      face = await roundCover(info.image, size);
    } on Object {
      face = null;
    } finally {
      info.dispose();
    }
    _show(face, turn);
  }

  @override
  void dispose() {
    _turn++;
    _stop();
    _late?.cancel();
    _change.dispose();
    _before?.dispose();
    _face?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PopupLook.of(context).colors;
    final source = coverSource(context, ref, widget.url);
    final pixels = MediaQuery.devicePixelRatioOf(context);
    _load(source.image, source.waiting, 2 * (coverAlone * pixels / 2).round());
    final face = _face, before = _before;
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _change,
        child: widget.child,
        builder: (context, child) {
          final t = _change.value;
          // How much of the note is seen, in the place of a picture.
          final plain = face == null
              ? (before == null ? 1.0 : t)
              : (before == null ? 1 - t : 0.0);
          return CustomPaint(
            painter: FacePainter(
              now: face,
              before: before,
              t: t,
              none: colors.text.withValues(alpha: 0.10),
              pixel: 1 / pixels,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (plain > 0)
                  Icon(
                    Icons.music_note_rounded,
                    size: widget.size * .42,
                    color: colors.dim.withValues(alpha: plain),
                  ),
                if (child != null) Positioned.fill(child: child),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The round cover, or [none] behind the note when there is no picture.
class FacePainter extends CustomPainter {
  const FacePainter({
    required this.now,
    required this.before,
    required this.t,
    required this.none,
    required this.pixel,
  });
  final ui.Image? now, before;

  /// How far [now] has come in front of [before].
  final double t;
  final double pixel;
  final Color none;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = Offset.zero & size;
    void draw(ui.Image? image, double alpha) {
      if (alpha <= 0) return;
      if (image == null) {
        return paintSmooth(
          canvas,
          RRect.fromRectAndRadius(whole, Radius.circular(size.width / 2)),
          none.withValues(alpha: none.a * alpha),
          pixel,
        );
      }
      // The picture has a transparent edge around the cover.
      canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        whole.inflate(faceEdge * size.width / (image.width - 2 * faceEdge)),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(0, 0, 0, alpha),
      );
    }

    // One picture covers the other. The plain ground is see-through.
    if (t < 1) draw(before, now == null || before == null ? 1 - t : 1);
    draw(now, t);
  }

  @override
  bool shouldRepaint(FacePainter old) =>
      now != old.now ||
      before != old.before ||
      t != old.t ||
      none != old.none ||
      pixel != old.pixel;
}
