// SPDX-License-Identifier: GPL-3.0-only
/// The pieces of the player that the bar and the popups share.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'pictures.dart';
import 'smooth.dart';

/// Builds again each second while [active] and in view.
class EverySecond extends StatefulWidget {
  const EverySecond({super.key, required this.active, required this.builder});
  final bool active;
  final WidgetBuilder builder;
  @override
  State<EverySecond> createState() => _EverySecondState();
}

class _EverySecondState extends State<EverySecond> {
  Timer? _tick;

  void _follow() {
    if (widget.active && TickerMode.valuesOf(context).enabled) {
      _tick ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(EverySecond old) {
    super.didUpdateWidget(old);
    _follow();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}

/// How much of the track has played, or null when the player does not say.
double? trackShare(MprisPlaybackState? media) {
  if (media == null || !media.available || media.length <= Duration.zero) {
    return null;
  }
  final at = media.positionAt(DateTime.now());
  return (at.inMilliseconds / media.length.inMilliseconds).clamp(0.0, 1.0);
}

/// The picture behind the address that a player gives. It is [waiting] while a
/// file is read, and without a picture when there is none.
({ImageProvider? image, bool waiting}) coverSource(
  BuildContext context,
  WidgetRef ref,
  String url,
) {
  final uri = Uri.tryParse(url);
  if (uri != null && uri.scheme == 'file') {
    try {
      final read = ref.watch(
        ShellServicesScope.of(context).imageBytes(uri.toFilePath()),
      );
      final bytes = read.value;
      return (
        image: bytes == null ? null : MemoryImage(bytes),
        waiting: read.isLoading && bytes == null,
      );
    } on UnsupportedError {
      // A file on another computer.
    }
  } else if (uri != null && (uri.isScheme('https') || uri.isScheme('http'))) {
    return (image: NetworkImage(url), waiting: false);
  }
  return (image: null, waiting: false);
}

/// The cover of a track, or an icon in its place.
class Cover extends ConsumerWidget {
  const Cover({
    super.key,
    required this.url,
    required this.size,
    required this.radius,
  });
  final String url;
  final double size, radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.shellColors;
    final none = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Icon(
        Icons.music_note_rounded,
        size: (size * 0.5).roundToDouble(),
        color: colors.textSecondary,
      ),
    );
    final image = coverSource(context, ref, url).image;
    // Twice what is drawn, made smaller only once. One size for the bar and one
    // for the popup, so a picture is decoded no more often than that.
    final pixels =
        (2 * (size > 64 ? size : 64) * MediaQuery.devicePixelRatioOf(context))
            .ceil();
    return SmoothClip(
      radius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: image == null
            ? none
            : PastEdge(
                size: size,
                child: Image(
                  image: SquareImage(image, pixels),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => none,
                ),
              ),
      ),
    );
  }
}
