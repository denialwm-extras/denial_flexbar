// SPDX-License-Identifier: GPL-3.0-only
/// The colors of the bar, all from Denial's theme.
library;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:material_ui/material_ui.dart';

import 'options.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05, y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

/// The two colors of text without anything behind it.
const lightInk = Color(0xFFFFFFFF), darkInk = Color(0xFF101114);

/// The text color of a bar without a background. With an [edge], every glyph
/// and shape has a thin line of the opposite color around it.
@immutable
class BareInk {
  const BareInk({required this.light, required this.edge});

  /// For a wallpaper that cannot be read, or not yet.
  static const unknown = BareInk(light: true, edge: true);

  final bool light, edge;

  Color get text => light ? lightInk : darkInk;
  Color? get line =>
      edge ? (light ? darkInk : lightInk).withValues(alpha: 0.8) : null;

  @override
  bool operator ==(Object other) =>
      other is BareInk && other.light == light && other.edge == edge;
  @override
  int get hashCode => Object.hash(light, edge);
}

@immutable
class BarColors {
  /// With [over], the text stands on these colors, and on a [block] on them,
  /// and not on the color of a panel.
  factory BarColors(
    ShellThemeData theme, {
    BarBackground background = BarBackground.system,
    double opacity = 1,
    bool groups = true,
    BareInk bareInk = BareInk.unknown,
    List<Color>? over,
  }) {
    final colors = theme.colors;
    final bare = background == BarBackground.none;
    // The color that Denial gives its own panels, without see-through.
    final panel = theme.panelColor(colors.panelBackground).withValues(alpha: 1);
    // What the text has around it, as far as anybody knows.
    final surface = bare ? (bareInk.light ? darkInk : lightInk) : panel;
    final text = bare ? bareInk.text : colors.textPrimary;
    final accent = theme.accent;
    final block = text.withValues(
      alpha: over != null && theme.brightness == Brightness.light ? 0.07 : 0.08,
    );
    final card = text.withValues(alpha: 0.06);
    final tint = accent.withValues(alpha: 0.16);
    final grouped = Color.alphaBlend(block, surface);
    // The busiest fill that colored text can be on. The target is a bit more
    // than 4.5, for a menu row under the pointer.
    final under = over == null
        ? [Color.alphaBlend(tint, Color.alphaBlend(card, grouped))]
        : [
            for (final color in over) ...[
              color,
              Color.alphaBlend(block, color),
            ],
          ];
    Color readable(Color color, {Color? on, double? least}) {
      least ??= over == null ? 4.75 : 4.5;
      for (var i = 0; i < 20; i++) {
        final mixed = Color.lerp(color.withValues(alpha: 1), text, i / 20)!;
        if ((on == null ? under : [on]).every(
          (ground) => contrast(mixed, ground) >= least!,
        )) {
          return mixed;
        }
      }
      return text;
    }

    // On the accent as a shape stands the color of the panel. A bar without
    // a background has no panel, so there the text on it is what fits best.
    final ink = readable(accent);
    final mark = bare
        ? readable(accent, on: surface, least: 3)
        : over == null
        ? ink
        : readable(accent, least: 3);
    final onMark = [panel, lightInk, const Color(0xFF000000)].reduce(
      (a, b) =>
          contrast(a, mark) >= 4.5 || contrast(a, mark) >= contrast(b, mark)
          ? a
          : b,
    );
    return BarColors._(
      surface: panel,
      bar: panel.withValues(
        alpha: switch (background) {
          BarBackground.system => theme.effectivePanelOpacity,
          BarBackground.own => opacity.clamp(0.0, 1.0),
          BarBackground.none => 0,
        },
      ),
      bare: bare,
      edge: bare ? bareInk.line : null,
      groups: groups,
      text: text,
      // Weight and size say what comes first when nothing is behind the text.
      dim: bare ? text : readable(colors.textSecondary),
      block: block,
      hover: text.withValues(alpha: 0.14),
      open: accent.withValues(alpha: 0.22),
      card: card,
      tint: tint,
      line: text.withValues(alpha: 0.12),
      track: text.withValues(alpha: 0.24),
      accent: accent,
      mark: mark,
      onMark: onMark,
      ink: bare ? text : ink,
      error: bare ? text : readable(colors.performanceBad),
    );
  }

  const BarColors._({
    required this.surface,
    required this.bar,
    required this.bare,
    required this.edge,
    required this.groups,
    required this.text,
    required this.dim,
    required this.block,
    required this.hover,
    required this.open,
    required this.card,
    required this.tint,
    required this.line,
    required this.track,
    required this.accent,
    required this.mark,
    required this.onMark,
    required this.ink,
    required this.error,
  });

  /// Below this, text straight on the bar can be hard to read.
  static const safeOpacity = 0.85;

  /// Behind the popups, and behind the bar without its see-through part.
  final Color surface;
  final Color bar;

  /// Only the content shows: no background for the bar or for a group.
  final bool bare;

  /// The line around bare text on a wallpaper of many colors.
  final Color? edge;
  final bool groups;

  final Color text, dim;

  /// Behind a group, under the pointer, and while a popup is open.
  final Color block, hover, open;

  /// Behind a card in a popup, and behind a chosen row in it.
  final Color card, tint;
  final Color line;

  /// The part of a level that is not reached.
  final Color track;
  final Color accent;

  /// A shape in the accent that stands out from a group, and text on it.
  final Color mark, onMark;

  /// The accent and the error color as text, icon or line. Without a
  /// background they are the text color, which is the only one that is known
  /// to be readable there.
  final Color ink, error;

  bool get opaque => bar.a > 0.995;

  /// Whether every item needs a background of its own to be read.
  bool get backed => !bare && bar.a < safeOpacity;

  /// What is behind an item with this [over] color, or nothing.
  Color? fill(Color? over, {bool group = false}) {
    if (bare) return null;
    final base = over ?? (group && groups ? block : null);
    // On its own over the desktop, a light tint alone would not be enough.
    return backed
        ? Color.alphaBlend(base ?? block, surface.withValues(alpha: 0.92))
        : base;
  }
}

/// The colors of the Media panel. All of them come from the theme, and no song
/// changes them.
@immutable
class PanelColors {
  const PanelColors._(this.from, this.to, this.ink, this.artist, this.ropes);

  factory PanelColors(ShellThemeData theme) {
    final colors = theme.colors, accent = theme.accent.withValues(alpha: 1);
    final text = colors.textPrimary;
    final dark = theme.brightness == Brightness.dark;
    final ground = colors.surfaceContainerHigh.withValues(alpha: 1);
    final piece = text.withValues(alpha: dark ? 0.08 : 0.07);
    Color mix(double share) => Color.lerp(ground, accent, share)!;
    // As much of the accent as the text can still be read on.
    var share = dark ? 0.34 : 0.40;
    while (share > 0.12 &&
        contrast(Color.alphaBlend(piece, mix(share)), text) < 4.5) {
      share -= 0.02;
    }
    final from = mix(share), to = mix(0.12);
    final ink = BarColors(theme, over: [from, to]);
    return PanelColors._(from, to, ink, _artist(accent, text, from, to), [
      for (final share in const [0.0, 0.28, 0.55])
        Color.lerp(ink.mark, ink.text, share)!,
    ]);
  }

  /// The accent as text where the artist stands. That is never the strongest
  /// corner of the background, where it would be as white as the title.
  static Color _artist(Color accent, Color text, Color from, Color to) {
    final ground = Color.lerp(from, to, 0.30)!;
    for (var i = 0; i < 20; i++) {
      final mixed = Color.lerp(accent, text, i / 20)!;
      if (contrast(mixed, ground) >= 4.5) return mixed;
    }
    return text;
  }

  /// The background, from the top left to the bottom right.
  final Color from, to;

  /// What stands on it.
  final BarColors ink;

  /// The name of the artist, straight on the background.
  final Color artist;

  /// Bass, middle and high.
  final List<Color> ropes;
}
