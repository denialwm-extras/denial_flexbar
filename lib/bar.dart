// SPDX-License-Identifier: GPL-3.0-only
/// The bar of one monitor.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/localization.dart';
import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'colors.dart';
import 'fit.dart';
import 'fused_shape.dart';
import 'layout_model.dart';
import 'look.dart';
import 'modules/button.dart';
import 'modules/items.dart';
import 'modules/module.dart';
import 'modules/status.dart';
import 'neighbors.dart';
import 'options.dart';
import 'smooth.dart';
import 'space.dart';
import 'state/bars.dart';
import 'state/player_hold.dart';
import 'state/popup.dart';
import 'state/views.dart';
import 'state/wallpaper_ink.dart';
import 'state/window_gap.dart';

/// The colors of the bar with the choices of the user. The wallpaper is read
/// only for a bar without a background.
BarColors watchBarColors(
  BuildContext context,
  WidgetRef ref, {
  required BarStrip strip,
}) {
  final (background, opacity, groups, ink) = ref.watch(
    barSettingsProvider.select(
      (s) => (
        readBackground(s),
        opacityOption.read(s),
        groupsOption.read(s),
        readInk(s),
      ),
    ),
  );
  return BarColors(
    ShellTheme.of(context),
    background: background,
    opacity: opacity / 100,
    groups: groups,
    bareInk: background != BarBackground.none
        ? BareInk.unknown
        : watchBareInk(ref, strip, ink),
  );
}

class FlexBar extends ConsumerStatefulWidget {
  const FlexBar({
    super.key,
    required this.services,
    required this.monitorId,
    required this.side,
    required this.thickness,
    required this.origin,
    this.bars = const {},
    this.visible = true,
  });

  final ShellServices services;
  final int monitorId;
  final PanelEdge side;
  final double thickness;

  /// The corner of the bar on its monitor.
  final Offset origin;

  /// Every bar on the monitor, this one too.
  final Map<PanelEdge, BarPlace> bars;

  /// A bar that nobody can see reads nothing and moves nothing.
  final bool visible;

  @override
  ConsumerState<FlexBar> createState() => _FlexBarState();
}

class _FlexBarState extends ConsumerState<FlexBar> {
  final _player = PlayerHold();

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      widget.services.media.select((media) => PlayerView.of(media.value)),
      (_, view) => _player.update(view),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  BarPopup _popup(
    BuildContext box,
    BarPopupKind kind,
    BarSpace space,
    BarEnds ends, {
    String? item,
    Offset? at,
  }) {
    final item_ = box.findRenderObject()! as RenderBox;
    final bar = context.findRenderObject()! as RenderBox;
    final corner =
        item_.localToGlobal(at ?? Offset.zero, ancestor: bar) + widget.origin;
    final anchor = corner & (at == null ? item_.size : Size.zero);
    final edge = switch (widget.side) {
      PanelEdge.top || PanelEdge.hidden => widget.origin.dy + widget.thickness,
      PanelEdge.left => widget.origin.dx + widget.thickness,
      PanelEdge.bottom => widget.origin.dy,
      PanelEdge.right => widget.origin.dx,
    };
    final popup = BarPopup(
      kind: kind,
      monitorId: widget.monitorId,
      bar: ref.read(barNumberProvider),
      side: widget.side,
      anchor: anchor,
      barEdge: edge,
      fused: joinsBar(ref.read(barSettingsProvider), space.theme),
      corner: ends.start.hug,
      cornerEnd: ends.end.hug,
      solidStart: ends.start.solid,
      solidEnd: ends.end.solid,
      round: space.theme.outerRadius(popupNeck),
      item: item,
    );
    return kind == BarPopupKind.customize ? popup.customize() : popup;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.visible) ref.watch(windowGapProvider);
    final (style, separators, size, items, bar) = ref.watch(
      barSettingsProvider.select(
        (s) => (
          readStyle(s),
          separatorsOption.read(s),
          contentSizeOption.read(s),
          readItemCorners(s),
          readBarCorners(s),
        ),
      ),
    );
    final colors = watchBarColors(
      context,
      ref,
      strip: BarStrip(
        monitorId: widget.monitorId,
        side: widget.side,
        thickness: widget.thickness,
      ),
    );
    // Without a background there is no body, and so no style.
    final bare = colors.bare;
    final space = BarSpace(
      side: widget.side,
      thickness: widget.thickness,
      theme: ShellTheme.of(context),
      style: bare ? BarStyle.attached : style,
      colors: colors,
      separators: separators,
      items: items,
      bar: bar,
      pixel: 1 / MediaQuery.devicePixelRatioOf(context),
      scale: size / 100,
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
    );
    final ends = watchBarEnds(
      context,
      ref,
      side: widget.side,
      bars: widget.bars,
    );
    // Between two bars, away from one that has the desktop around it.
    final inset = space.horizontal
        ? EdgeInsets.zero
        : EdgeInsets.only(
            top: space.snap(ends.start.inset(space.margin)),
            bottom: space.snap(ends.end.inset(space.margin)),
          );
    final number = ref.watch(barNumberProvider);
    final scope = BarScope(
      services: widget.services,
      strings: widget.services.strings(context),
      monitorId: widget.monitorId,
      bar: number,
      space: space,
      player: _player,
      clock: (
        hours24: isTwentyFourHourClock(context),
        weekday: (day) => localizedShortWeekday(context.l10n, day.weekday),
      ),
      popupAt: (box, kind, {item, at}) =>
          _popup(box, kind, space, ends, item: item, at: at),
    );
    return TickerMode(
      enabled: widget.visible,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: inset,
          child: ShellServicesScope(
            services: widget.services,
            // The whole bar takes the right button, also where nothing is
            // drawn: this is the way back to the settings.
            child: ShellInputRegion(
              debugLabel: 'Flex bar',
              child: _ArrowKeys(
                horizontal: space.horizontal,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ItemMenu(
                      key: const ValueKey('Flex bar menu'),
                      scope: scope,
                      item: null,
                      child: const SizedBox.expand(),
                    ),
                    LayoutBuilder(
                      builder: (context, constraints) => ListenableBuilder(
                        listenable: _player,
                        builder: (context, _) => _BarItems(
                          length: space.horizontal
                              ? constraints.maxWidth
                              : constraints.maxHeight,
                          scope: scope,
                          ends: ends,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The arrow keys go from one item to the next, along the bar.
class _ArrowKeys extends StatelessWidget {
  const _ArrowKeys({required this.horizontal, required this.child});
  final bool horizontal;
  final Widget child;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    policy: ReadingOrderTraversalPolicy(),
    child: Shortcuts(
      shortcuts: {
        SingleActivator(
          horizontal
              ? LogicalKeyboardKey.arrowRight
              : LogicalKeyboardKey.arrowDown,
        ): const NextFocusIntent(),
        SingleActivator(
          horizontal
              ? LogicalKeyboardKey.arrowLeft
              : LogicalKeyboardKey.arrowUp,
        ): const PreviousFocusIntent(),
        const SingleActivator(LogicalKeyboardKey.enter): const ActivateIntent(),
        const SingleActivator(LogicalKeyboardKey.space): const ActivateIntent(),
      },
      child: Actions(
        actions: {
          NextFocusIntent: NextFocusAction(),
          PreviousFocusIntent: PreviousFocusAction(),
        },
        child: child,
      ),
    ),
  );
}

class _BarItems extends ConsumerStatefulWidget {
  const _BarItems({
    required this.scope,
    required this.length,
    required this.ends,
  });
  final BarScope scope;
  final BarEnds ends;
  final double length;
  @override
  ConsumerState<_BarItems> createState() => _BarItemsState();
}

class _BarItemsState extends ConsumerState<_BarItems> {
  int _level = 0;
  BarLayout? _layout;

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, space = scope.space, colors = space.colors;
    final layout = ref.watch(barLayoutProvider);
    // The items slide after a change that somebody made, and only then: a bar
    // that finds less room is right at once.
    final slide = _layout != null && _layout != layout
        ? motion(context, 150)
        : Duration.zero;
    _layout = layout;
    final items = <FitItem>[];
    final entries = <String, BarEntry>{'more': const BarEntry('more')};
    for (final zone in BarZone.values) {
      for (final entry in layout[zone]) {
        final module = barModule(entry.id);
        if (module == null || !entry.enabled || entry.id == 'more') continue;
        entries[entry.id] = entry;
        final own = scope.of(entry), pieces = module.pieces(ref, own, entry);
        items.add(
          FitItem(
            id: entry.id,
            zone: zone,
            sizes: module.sizes(ref, own, entry),
            leave: module.leave,
            joins: module.joins,
            first: pieces.first,
            last: pieces.last,
          ),
        );
      }
    }
    final islands = space.style == BarStyle.islands;
    final start = space.margin + (islands ? 0 : space.end);
    final plan = fit(
      items,
      FitSpace(
        length: widget.length - 2 * start,
        gap: space.gap,
        groupPad: space.groupPad,
        zonePad: islands ? space.end : 0,
        zoneGap: islands ? 8 : null,
        pixel: space.pixel,
        moreSize: iconLength(space),
      ),
      previous: _level,
    );
    _level = plan.level;
    barHidden.update(scope.monitorId, plan.hidden, scope.bar);

    Widget box(Rect rect, Widget child, {Key? key}) =>
        Positioned.fromRect(key: key, rect: rect, child: child);
    final joined = {
      for (final group in plan.groups)
        for (final MapEntry(:key, :value) in plan.places.entries)
          if (value.offset >= group.offset &&
              value.offset + value.size <= group.offset + group.size + 1e-6)
            key,
    };
    final fill = colors.fill(null, group: true);
    // The parts of the bar that have a background.
    final bodies = [
      if (islands)
        for (final zone in plan.zones.values)
          space.rect(start + zone.offset, zone.size, ofItem: false)
      else
        space.rect(
          space.margin,
          widget.length - 2 * space.margin,
          ofItem: false,
        ),
    ];
    return Stack(
      children: [
        // What is only drawn leaves the pointer to the menu of the bar.
        IgnorePointer(
          child: Stack(
            children: [
              if (colors.bar.a > 0)
                for (final (i, body) in bodies.indexed)
                  box(
                    body,
                    _Body(space: space, ends: widget.ends),
                    key: ValueKey('body $i'),
                  ),
              if (fill != null)
                for (final group in plan.groups)
                  box(
                    space.rect(start + group.offset, group.size, ofItem: true),
                    DecoratedBox(
                      decoration: SmoothBox(
                        borderRadius: BorderRadius.circular(space.itemRadius),
                        color: fill,
                      ),
                    ),
                  ),
              if (space.separators)
                for (final at in plan.separators)
                  box(
                    _separator(space, start + at),
                    BarShape(
                      space,
                      radius: 0,
                      color: colors.bare ? colors.text : colors.track,
                    ),
                  ),
            ],
          ),
        ),
        for (final MapEntry(key: id, value: place) in plan.places.entries)
          if (place.size > 0)
            AnimatedPositioned.fromRect(
              key: ValueKey(id),
              duration: slide,
              curve: Motion.standard,
              rect: space.horizontal
                  ? Rect.fromLTWH(
                      start + place.offset,
                      0,
                      place.size,
                      space.thickness,
                    )
                  : Rect.fromLTWH(
                      0,
                      start + place.offset,
                      space.thickness,
                      place.size,
                    ),
              // The place slides. What is in it has its new size at once,
              // because the parts of an item do not fit in a size between.
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: space.horizontal ? place.size : null,
                maxWidth: space.horizontal ? place.size : null,
                minHeight: space.horizontal ? null : place.size,
                maxHeight: space.horizontal ? null : place.size,
                child: _Item(
                  entry: entries[id]!,
                  scope: scope.of(entries[id]!),
                  stage: plan.stage,
                  joined: joined.contains(id),
                ),
              ),
            ),
      ],
    );
  }

  static Rect _separator(BarSpace space, double at) {
    final box = space.rect(
      space.snap(at - space.pixel / 2),
      space.snap(1) == 0 ? space.pixel : space.snap(1),
      ofItem: true,
    );
    final cut = space.snap(space.item * 0.25);
    return space.horizontal
        ? Rect.fromLTRB(box.left, box.top + cut, box.right, box.bottom - cut)
        : Rect.fromLTRB(box.left + cut, box.top, box.right - cut, box.bottom);
  }
}

/// The background of the bar, or of one island.
class _Body extends StatelessWidget {
  const _Body({required this.space, required this.ends});
  final BarSpace space;
  final BarEnds ends;

  /// A straight bar that ends before another one has a round corner there, on
  /// the side of the desktop.
  BorderRadius get _corners {
    double at(BarEnd end) => end.inset(space.margin) > 0
        ? BarSpace.hugOf(space.style, space.bar, space.theme, space.thickness)
        : 0;
    final start = Radius.circular(at(ends.start));
    final end = Radius.circular(at(ends.end));
    return switch (space.side) {
      PanelEdge.left => BorderRadius.only(topRight: start, bottomRight: end),
      PanelEdge.right => BorderRadius.only(topLeft: start, bottomLeft: end),
      _ => BorderRadius.zero,
    };
  }

  /// What another bar covers of the edge toward the desktop.
  double _covered(BarEnd end) =>
      space.horizontal && end.meeting != BarMeeting.apart ? end.thickness : 0;

  /// The line of a Taskbar toward the desktop, between the bars at its ends.
  Widget _line(Widget bar) => Stack(
    fit: StackFit.expand,
    children: [
      bar,
      CustomPaint(
        painter: _LinePainter(
          side: space.side,
          start: _covered(ends.start),
          end: _covered(ends.end),
          color: space.colors.text.withValues(alpha: 0.28),
          pixel: space.pixel,
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final colors = space.colors;
    final radius = space.style.straight
        ? _corners
        : BorderRadius.circular(space.bodyRadius);
    final fill = radius == BorderRadius.zero
        ? ColoredBox(color: colors.bar, child: const SizedBox.expand())
        : DecoratedBox(
            decoration: SmoothBox(borderRadius: radius, color: colors.bar),
            child: const SizedBox.expand(),
          );
    // Denial draws what is behind a panel that one can see through.
    final bar = colors.opaque || !space.theme.backdropBlurEnabled
        ? fill
        : ShellBackdropBlur(
            blur: space.theme.backdropBlurEnabled,
            borderRadius: radius,
            child: fill,
          );
    return space.style == BarStyle.taskbar ? _line(bar) : bar;
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter({
    required this.side,
    required this.start,
    required this.end,
    required this.color,
    required this.pixel,
  });
  final PanelEdge side;
  final double start, end, pixel;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    switch (side) {
      PanelEdge.bottom => Rect.fromLTRB(start, 0, size.width - end, pixel),
      PanelEdge.left => Rect.fromLTRB(
        size.width - pixel,
        start,
        size.width,
        size.height - end,
      ),
      PanelEdge.right => Rect.fromLTRB(0, start, pixel, size.height - end),
      _ => Rect.fromLTRB(
        start,
        size.height - pixel,
        size.width - end,
        size.height,
      ),
    },
    Paint()
      ..color = color
      ..isAntiAlias = false,
  );

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.side != side ||
      old.start != start ||
      old.end != end ||
      old.color != color ||
      old.pixel != pixel;
}

/// Rebuilds one item when its own state changes.
class _Item extends ConsumerWidget {
  const _Item({
    required this.entry,
    required this.scope,
    required this.stage,
    required this.joined,
  });
  final BarEntry entry;
  final BarScope scope;
  final int stage;
  final bool joined;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(
    // The right button opens the menu of the item from each of its parts.
    child: ItemMenu(
      scope: scope,
      item: entry.id,
      child: barModule(entry.id)!
          .build(context, ref, scope, entry, stage, joined: joined),
    ),
  );
}

/// The corners of the desktop at the ends of an attached bar, in its color. A
/// bar at the top or the bottom also draws the ones where it meets a bar at
/// the side, on the inner edge of that one.
class BarCorners extends ConsumerWidget {
  const BarCorners({
    super.key,
    required this.monitorId,
    required this.side,
    required this.thickness,
    this.bars = const {},
  });
  final int monitorId;
  final PanelEdge side;
  final double thickness;

  /// Every bar on the monitor, this one too.
  final Map<PanelEdge, BarPlace> bars;

  /// How far this lies on the bar.
  static const lap = 2.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final attached = ref.watch(
      barSettingsProvider.select(
        (s) =>
            readStyle(s) == BarStyle.attached &&
            readBackground(s) != BarBackground.none,
      ),
    );
    if (!attached) return const SizedBox.shrink();
    final ends = watchBarEnds(context, ref, side: side, bars: bars);
    // A bar between two others leaves the shared corners to them.
    (double, double)? corner(BarEnd end) => switch (end.meeting) {
      BarMeeting.screen => (0, end.hug),
      BarMeeting.joined when side.isHorizontal => (end.thickness, end.hug),
      _ => null,
    };
    final colors = watchBarColors(
      context,
      ref,
      strip: BarStrip(monitorId: monitorId, side: side, thickness: thickness),
    );
    // A corner over a see-through bar would be a second shape beside it.
    return colors.opaque
        ? CustomPaint(
            size: Size.infinite,
            painter: _CornersPainter(
              side: side,
              thickness: thickness,
              color: colors.bar,
              start: corner(ends.start),
              end: corner(ends.end),
              pixel: 1 / MediaQuery.devicePixelRatioOf(context),
            ),
          )
        : const SizedBox.shrink();
  }
}

class _CornersPainter extends CustomPainter {
  const _CornersPainter({
    required this.side,
    required this.thickness,
    required this.color,
    required this.start,
    required this.end,
    required this.pixel,
  });
  final PanelEdge side;
  final Color color;
  final double thickness, pixel;

  /// How far from the end of the bar a corner is, and its radius.
  final (double, double)? start, end;

  @override
  void paint(Canvas canvas, Size size) {
    // A bar that ends inside of a pixel gets the rest of it. Without this, the
    // desktop shines through between the bar and what is joined to it.
    final rest = (thickness / pixel - 1e-3).ceil() * pixel - thickness;
    final all = Offset.zero & size, lap = BarCorners.lap + max(0.0, rest);
    final (box, strip) = switch (side) {
      PanelEdge.top || PanelEdge.hidden => (
        Rect.fromLTRB(0, lap, all.right, all.bottom),
        Rect.fromLTRB(0, lap - pixel, all.right, lap),
      ),
      PanelEdge.bottom => (
        Rect.fromLTRB(0, 0, all.right, all.bottom - lap),
        Rect.fromLTRB(0, all.bottom - lap, all.right, all.bottom - lap + pixel),
      ),
      PanelEdge.left => (
        Rect.fromLTRB(lap, 0, all.right, all.bottom),
        Rect.fromLTRB(lap - pixel, 0, lap, all.bottom),
      ),
      PanelEdge.right => (
        Rect.fromLTRB(0, 0, all.right - lap, all.bottom),
        Rect.fromLTRB(all.right - lap, 0, all.right - lap + pixel, all.bottom),
      ),
    };
    if (rest > 1e-3) {
      canvas.drawRect(
        strip,
        Paint()
          ..color = color
          ..isAntiAlias = false,
      );
    }
    final along = side.isHorizontal || side == PanelEdge.hidden
        ? const Offset(1, 0)
        : const Offset(0, 1);
    final (first, last, away) = switch (side) {
      PanelEdge.top ||
      PanelEdge.hidden => (box.topLeft, box.topRight, const Offset(0, 1)),
      PanelEdge.bottom => (
        box.bottomLeft,
        box.bottomRight,
        const Offset(0, -1),
      ),
      PanelEdge.left => (box.topLeft, box.bottomLeft, const Offset(1, 0)),
      PanelEdge.right => (box.topRight, box.bottomRight, const Offset(-1, 0)),
    };
    // The curve is on whole pixels, as the edge of the other bar is.
    double whole(double at) => (at / pixel - 1e-3).ceil() * pixel;
    if (start case (final at, final radius) when radius > 0) {
      paintHug(
        canvas,
        first + along * whole(at),
        away + along,
        radius,
        color,
        pixel,
      );
    }
    if (end case (final at, final radius) when radius > 0) {
      paintHug(
        canvas,
        last - along * whole(at),
        away - along,
        radius,
        color,
        pixel,
      );
    }
  }

  @override
  bool shouldRepaint(_CornersPainter old) =>
      old.side != side ||
      old.thickness != thickness ||
      old.color != color ||
      old.start != start ||
      old.end != end ||
      old.pixel != pixel;
}
