// SPDX-License-Identifier: GPL-3.0-only
/// Which text color can be read on the part of the wallpaper behind the bar.
/// Only a bar without a background asks, and only when the wallpaper, the side
/// or the size of the bar changes.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/wallpaper.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../colors.dart';
import '../options.dart';

/// The bar on its monitor.
@immutable
class BarStrip {
  const BarStrip({
    required this.monitorId,
    required this.side,
    required this.thickness,
  });
  final int monitorId;
  final PanelEdge side;
  final double thickness;
}

/// The wallpaper of one monitor and the part of it behind the bar.
typedef WallpaperStrip = ({
  WallpaperResource resource,
  Alignment alignment,
  double zoom,
  double darkness,
  Size screen,
  Rect strip,
});

final wallpaperReaderProvider =
    Provider<Future<Uint8List> Function(WallpaperResource)>(
      (_) =>
          (resource) async => switch (resource.kind) {
            WallpaperResourceKind.asset => (await rootBundle.load(
              resource.path,
            )).buffer.asUint8List(),
            WallpaperResourceKind.file => await File(
              resource.path,
            ).readAsBytes(),
          },
    );

/// How light the wallpaper is behind the bar, or null when it is no picture.
final stripLightProvider = FutureProvider.autoDispose
    .family<StripLight?, WallpaperStrip>((ref, strip) async {
      try {
        return await _read(
          await ref.watch(wallpaperReaderProvider)(strip.resource),
          strip,
        );
      } on Object {
        return null;
      }
    }, retry: (_, _) => null);

BareInk watchBareInk(WidgetRef ref, BarStrip bar, BarInk ink) {
  final output = ref.watch(
    displayLayoutProvider.select(
      (layout) => layout?.outputs
          .where((output) => output.monitorId == bar.monitorId)
          .firstOrNull,
    ),
  );
  final assignment = ref.watch(
    wallpaperControllerProvider.select((state) => state.assignment),
  );
  final StripLight? light;
  if (output == null) {
    light = null;
  } else {
    final size = output.logicalRect.size;
    final alignment = assignment.alignmentForOutput(output.name);
    light = ref
        .watch(
          stripLightProvider((
            resource: assignment.forOutput(output.name),
            alignment: Alignment(alignment.x, alignment.y),
            zoom: assignment.zoomForOutput(output.name),
            darkness: assignment.darknessForOutput(output.name),
            screen: size,
            strip: switch (bar.side) {
              PanelEdge.bottom => Rect.fromLTRB(
                0,
                size.height - bar.thickness,
                size.width,
                size.height,
              ),
              PanelEdge.left => Rect.fromLTRB(0, 0, bar.thickness, size.height),
              PanelEdge.right => Rect.fromLTRB(
                size.width - bar.thickness,
                0,
                size.width,
                size.height,
              ),
              _ => Rect.fromLTRB(0, 0, size.width, bar.thickness),
            },
          )),
        )
        .value;
  }
  return chooseInk(light, ink);
}

/// The luminance of the darkest and of the lightest parts, without the few
/// points that are far from all others.
typedef StripLight = ({double dark, double light});

BareInk chooseInk(StripLight? strip, BarInk wish) {
  if (strip == null) {
    return BareInk(light: wish != BarInk.dark, edge: true);
  }
  final light = 1.05 / (strip.light + 0.05);
  final dark = (strip.dark + 0.05) / (darkInk.computeLuminance() + 0.05);
  final chosen = switch (wish) {
    BarInk.light => true,
    BarInk.dark => false,
    // When neither is enough the light one gets a line around it.
    BarInk.auto => light >= dark || max(light, dark) < 4.5,
  };
  return BareInk(light: chosen, edge: (chosen ? light : dark) < 4.5);
}

/// The picture is decoded by the engine beside the UI thread, at a size that
/// still has some rows behind a thin bar.
Future<StripLight?> _read(Uint8List encoded, WallpaperStrip strip) async {
  final codec = await ui.instantiateImageCodec(
    encoded,
    targetWidth: 960,
    allowUpscaling: false,
  );
  final ui.Image image;
  try {
    image = (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
  try {
    final rgba = await image.toByteData();
    if (rgba == null) return null;
    return stripLight(
      rgba,
      Size(image.width.toDouble(), image.height.toDouble()),
      strip,
    );
  } finally {
    image.dispose();
  }
}

final _linear = Float64List.fromList([
  for (var i = 0; i < 256; i++)
    switch (i / 255) {
      final v => v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) * 1.0,
    },
]);

/// Reads the pixels of [rgba] that Denial shows behind the bar.
StripLight? stripLight(ByteData rgba, Size image, WallpaperStrip strip) {
  // As Denial places a wallpaper: it covers the screen, and can be larger.
  final covered = applyBoxFit(BoxFit.cover, image, strip.screen).source;
  var shown = strip.alignment.inscribe(covered, Offset.zero & image);
  if (strip.zoom > 1) {
    shown = strip.alignment.inscribe(shown.size / strip.zoom, shown);
  }
  final x = shown.width / strip.screen.width,
      y = shown.height / strip.screen.height;
  final width = image.width.toInt(), height = image.height.toInt();
  final left = (shown.left + strip.strip.left * x).floor().clamp(0, width - 1);
  final top = (shown.top + strip.strip.top * y).floor().clamp(0, height - 1);
  final right = (shown.left + strip.strip.right * x).ceil().clamp(
    left + 1,
    width,
  );
  final bottom = (shown.top + strip.strip.bottom * y).ceil().clamp(
    top + 1,
    height,
  );
  final bright = 1 - strip.darkness;
  int channel(int at) => (rgba.getUint8(at) * bright).round();
  final all = Float64List((right - left) * (bottom - top));
  var n = 0;
  for (var row = top; row < bottom; row++) {
    for (var column = left; column < right; column++) {
      final at = (row * width + column) * 4;
      all[n++] =
          0.2126 * _linear[channel(at)] +
          0.7152 * _linear[channel(at + 1)] +
          0.0722 * _linear[channel(at + 2)];
    }
  }
  if (all.isEmpty) return null;
  all.sort();
  return (
    dark: all[(all.length * 0.05).floor()],
    light: all[((all.length - 1) * 0.95).ceil()],
  );
}
