// SPDX-License-Identifier: GPL-3.0-only
/// The shapes of the bar, of its items and of the desktops, in Customize bar.
/// One of them is open at a time.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/panels.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../colors.dart';
import '../fused_shape.dart';
import '../layout_model.dart';
import '../look.dart';
import '../modules/button.dart' show motion;
import '../modules/workspaces.dart';
import '../options.dart';
import '../smooth.dart';
import '../space.dart';
import '../state/bars.dart';
import '../state/history.dart';
import 'options_card.dart';
import 'parts.dart';

enum _Part {
  bar('Bar shape'),
  items('Item shape'),
  desktops('Desktop shape');

  const _Part(this.label);
  final String label;
}

class ShapesSection extends ConsumerStatefulWidget {
  const ShapesSection({super.key});
  @override
  ConsumerState<ShapesSection> createState() => _ShapesSectionState();
}

class _ShapesSectionState extends ConsumerState<ShapesSection> {
  final _keys = {for (final part in _Part.values) part: GlobalKey()};
  _Part? _open;

  void _toggle(_Part part) {
    setState(() => _open = _open == part ? null : part);
    if (_open == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final shown = _keys[part]!.currentContext;
      if (!mounted || shown == null) return;
      // All of it, and its name when not all of it fits.
      for (final policy in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(shown, alignmentPolicy: policy);
      }
    });
  }

  void _save(VoidCallback apply, {Object? key}) =>
      barHistory.change(ref, apply, key: key);

  void _saveDesktops(String option, Object value, {Object? key}) =>
      changeLayout(
        ref,
        (layout) => layout.withOption('workspaces', option, value),
        key: key,
      );

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    final settings = ref.watch(barSettingsProvider);
    final entry = settings.layout.workspacesEnabled
        ? ref.watch(barLayoutProvider).entry('workspaces')
        : null;
    final background = readBackground(settings), style = readStyle(settings);
    final bare = background == BarBackground.none;
    final ink = readInk(settings);
    final colors = BarColors(
      look.theme,
      background: background,
      opacity: opacityOption.read(settings) / 100,
      groups: groupsOption.read(settings),
      bareInk: BareInk(light: ink != BarInk.dark, edge: false),
    );
    BarSpace space({Corners? items, Corners? bar, PanelEdge? side}) => BarSpace(
      side: side ?? settings.layout.systemBarSide ?? PanelEdge.top,
      thickness: settings.layout.systemBarThickness,
      theme: look.theme,
      style: bare ? BarStyle.attached : style,
      colors: colors,
      items: items ?? readItemCorners(settings),
      bar: bar ?? readBarCorners(settings),
      pixel: 1 / MediaQuery.devicePixelRatioOf(context),
      scale: contentSizeOption.read(settings) / 100,
    );
    final sizes = space();
    final sample = _Sample(space(side: PanelEdge.top), entry);

    Widget part(
      _Part part, {
      required Corners now,
      required List<CornerShape> shapes,
      required double most,
      required Widget Function(Corners corners, Color color) drawing,
      required ValueChanged<CornerShape> onShape,
      required ValueChanged<double> onRadius,
      String? note,
    }) => Column(
      key: _keys[part],
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(
          part.label,
          value: now.shape.label,
          open: _open == part,
          onTap: () => _toggle(part),
        ),
        if (_open == part) ...[
          sample,
          const SizedBox(height: 8),
          for (var i = 0; i < shapes.length; i += 3) ...[
            if (i > 0) const SizedBox(height: 4),
            PopupChoice(
              columns: 3,
              values: {
                for (final shape in shapes.skip(i).take(3)) shape: shape.label,
              },
              value: now.shape,
              onChanged: onShape,
              mark: (shape, _) => SizedBox(
                height: 20,
                child: Center(
                  child: drawing((
                    shape: shape,
                    radius: now.radius,
                  ), shape == now.shape ? look.colors.ink : look.colors.text),
                ),
              ),
            ),
          ],
          if (now.shape == CornerShape.rounded) ...[
            const SizedBox(height: 4),
            PopupLevel(
              label: 'Roundness',
              value: min(now.radius, most),
              min: 0,
              max: most,
              step: 1,
              text: (value) => '${value.round()} px',
              onChanged: onRadius,
              onDone: (_) => barHistory.endStep(),
            ),
            // The larger number stays saved.
            if (now.radius > most)
              Text(
                'This is the most for this bar size. A thicker bar uses your '
                '${now.radius.round()} px.',
                style: look.note,
              ),
          ],
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: look.colors.dim,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(note, style: look.note)),
                ],
              ),
            ),
          const SizedBox(height: 8),
        ],
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(header: true, child: Text('Shapes', style: look.title)),
        const SizedBox(height: 4),
        part(
          _Part.bar,
          now: sizes.bar,
          shapes: CornerShape.ofBar,
          most: style.straight
              ? min(BarSpace.mostHug, sizes.thickness).floorToDouble()
              : (space().body / 2).ceilToDouble(),
          drawing: (corners, color) => !bare && style.straight
              ? CustomPaint(
                  size: const Size(48, 20),
                  painter: _HugPainter(
                    14 *
                        BarSpace.hugOf(
                          BarStyle.attached,
                          corners,
                          look.theme,
                          sizes.thickness,
                        ) /
                        BarSpace.mostHug,
                    color,
                    sizes.pixel,
                  ),
                )
              : _Box(
                  48,
                  16,
                  space(bar: corners).bodyRadius / sizes.body,
                  color,
                ),
          onShape: (shape) => _save(() => barShapeOption.keepForBar(ref, shape.name)),
          onRadius: (value) => _save(
            () => barRadiusOption.keepForBar(ref, value),
            key: barRadiusOption.id,
          ),
          note: bare
              ? 'The bar has no background now. This shows when you turn one on.'
              : switch (style) {
                  BarStyle.attached =>
                    'The ends touch the screen, so this changes the curve '
                        'between the bar and your windows.'
                        '${colors.opaque ? '' : ' It shows when the bar is not see-through.'}',
                  BarStyle.taskbar =>
                    'A Taskbar is always straight. This shows with another '
                        'style.',
                  BarStyle.floating => 'Changes the four corners of the bar.',
                  BarStyle.islands => 'Changes the corners of each island.',
                },
        ),
        part(
          _Part.items,
          now: sizes.items,
          shapes: CornerShape.ofItems,
          most: max(1, (sizes.item / 2 / sizes.unit).ceilToDouble()),
          drawing: (corners, color) => _Box(
            26,
            16,
            space(items: corners).itemRadius / sizes.item,
            color,
          ),
          onShape: (shape) =>
              _save(() => itemShapeOption.keepForBar(ref, shape.name)),
          onRadius: (value) => _save(
            () => itemRadiusOption.keepForBar(ref, value),
            key: itemRadiusOption.id,
          ),
          note: colors.fill(null, group: true) == null
              ? 'Items have no background now. The shape shows when you point '
                    'at, select or open one.'
              : null,
        ),
        if (entry != null)
          part(
            _Part.desktops,
            now: desktopCorners(entry),
            shapes: CornerShape.ofDesktops,
            most: desktopRadius.max,
            drawing: (corners, color) {
              final circle = corners.shape == CornerShape.circle;
              final round =
                  cornerOf(DesktopLook.of(entry), corners, 24, look.theme) / 24;
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Box(circle ? 16 : 26, 16, round, color),
                  const SizedBox(width: 3),
                  _Box(
                    circle ? 12 : 16,
                    circle ? 12 : 16,
                    round,
                    color.withValues(alpha: 0.4),
                  ),
                ],
              );
            },
            onShape: (shape) => _saveDesktops(desktopShape.id, shape.name),
            onRadius: (value) => _saveDesktops(
              desktopRadius.id,
              value,
              key: 'workspaces.${desktopRadius.id}',
            ),
            note:
                bare &&
                    const [
                      DesktopLook.numbers,
                      DesktopLook.apps,
                    ].contains(DesktopLook.of(entry))
                ? 'Without a background, the shape shows when you point at or '
                      'select a desktop.'
                : null,
          ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// The name of a shape and its value. A press opens or closes it.
class _Head extends StatelessWidget {
  const _Head(
    this.label, {
    required this.value,
    required this.open,
    required this.onTap,
  });
  final String label, value;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return Press(
      onTap: onTap,
      label: '$label, $value',
      expanded: open,
      child: SizedBox(
        height: 40,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: open
                    ? look.body.copyWith(fontWeight: FontWeight.w600)
                    : look.body,
              ),
            ),
            Text(value, style: look.body),
            const SizedBox(width: 6),
            AnimatedRotation(
              turns: open ? 0.5 : 0,
              duration: motion(context, 150),
              child: Icon(
                Icons.expand_more_rounded,
                size: 18,
                color: look.colors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A box with corners that are [round] of its height.
class _Box extends StatelessWidget {
  const _Box(this.width, this.height, this.round, this.color);
  final double width, height, round;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: SmoothBox(
      borderRadius: BorderRadius.circular(height * round),
      color: color,
    ),
    child: SizedBox(width: width, height: height),
  );
}

/// The end of an attached bar over the desktop, with its curves.
class _HugPainter extends CustomPainter {
  const _HugPainter(this.radius, this.color, this.pixel, [this.depth = 6]);
  final double radius, pixel, depth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, depth),
      Paint()
        ..color = color
        ..isAntiAlias = false,
    );
    // One pixel over it, so that the desktop never shows between the two.
    for (final (x, toward) in [(0.0, 1.0), (size.width, -1.0)]) {
      paintHug(
        canvas,
        Offset(x, depth - pixel),
        Offset(toward, 1),
        radius,
        color,
        pixel,
      );
    }
  }

  @override
  bool shouldRepaint(_HugPainter old) =>
      old.radius != radius ||
      old.color != color ||
      old.pixel != pixel ||
      old.depth != depth;
}

/// A short bar with the measures and the colors of the real one, over a plain
/// desktop. It always lies on top, because the panel is not wide enough for a
/// bar at the side.
class _Sample extends StatelessWidget {
  const _Sample(this.space, this.desktops);
  final BarSpace space;
  final BarEntry? desktops;

  static const _room = 290.0, _most = 56.0;

  @override
  Widget build(BuildContext context) {
    final colors = space.colors, accent = PopupLook.of(context).theme.accent;
    final dark = colors.text.computeLuminance() > 0.4;
    final far = dark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    final attached = space.style.straight;
    // The same height for each shape, so that nothing moves under the mouse.
    final height =
        space.thickness +
        (attached && !colors.bare
            ? min(BarSpace.mostHug, space.thickness)
            : 24);
    // A very thick bar, or one with large content, is shown smaller.
    final scale = min(1.0, min(_most / space.thickness, 1 / space.scale));

    Widget block(Widget child) => SizedBox(
      height: space.item,
      child: switch (colors.fill(null, group: true)) {
        final color? => BarShape(
          space,
          radius: space.itemRadius,
          color: color,
          child: child,
        ),
        null => child,
      },
    );
    Widget icon(IconData icon) =>
        Icon(icon, size: space.icon, color: colors.text);
    final start = [
      if (desktops case final entry?) block(DesktopsSample(space, entry)),
    ];
    final end = [
      block(
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: space.itemEnd(10, space.icon),
          ),
          child: Center(
            child: Text(
              '10:30',
              style: space.value,
              textScaler: TextScaler.noScaling,
            ),
          ),
        ),
      ),
      for (final sign in [
        Icons.notifications_none_rounded,
        Icons.power_settings_new_rounded,
      ])
        block(
          SizedBox(
            width: space.item,
            child: Center(child: icon(sign)),
          ),
        ),
    ];
    Widget row(List<Widget> children) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: space.gap,
      children: children,
    );
    Widget body(Widget child) => Container(
      height: space.body,
      padding: EdgeInsets.symmetric(horizontal: space.end),
      alignment: Alignment.center,
      decoration: colors.bare
          ? null
          : SmoothBox(
              color: colors.bar,
              borderRadius: BorderRadius.circular(
                attached ? 0 : space.bodyRadius,
              ),
            ),
      child: child,
    );
    final bar = space.style == BarStyle.islands
        ? Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (start.isEmpty) const SizedBox() else body(row(start)),
              body(row(end)),
            ],
          )
        : body(
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [row(start), row(end)],
            ),
          );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SmoothClip(
          radius: BorderRadius.circular(min(10, PopupLook.of(context).row)),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(accent, far, 0.6)!,
                  Color.lerp(accent, far, 0.4)!,
                ],
              ),
            ),
            child: SizedBox(
              height: height * scale,
              child: FittedBox(
                child: SizedBox(
                  width: _room / scale,
                  height: height,
                  child: CustomPaint(
                    painter: attached && colors.opaque && !colors.bare
                        ? _HugPainter(
                            BarSpace.hugOf(
                              space.style,
                              space.bar,
                              space.theme,
                              space.thickness,
                            ),
                            colors.bar,
                            space.pixel,
                            space.thickness,
                          )
                        : null,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          space.margin,
                          space.margin,
                          space.margin,
                          0,
                        ),
                        child: bar,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
