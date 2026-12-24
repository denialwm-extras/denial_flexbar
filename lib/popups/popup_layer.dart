// SPDX-License-Identifier: GPL-3.0-only
/// Shows the open popup of one monitor, above its windows.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../fused_shape.dart';
import '../modules/button.dart' show motion;
import '../neighbors.dart';
import '../smooth.dart';
import '../state/bars.dart';
import '../state/popup.dart';
import 'apps_cards.dart';
import 'connection_cards.dart';
import 'customize.dart';
import 'menu_cards.dart';
import 'notifications_card.dart';
import 'options_card.dart';
import 'panel_card.dart';
import 'parts.dart';
import 'player_card.dart';
import 'session_card.dart';
import 'sound_card.dart';
import 'updates_card.dart';
import 'usage_card.dart';

class PopupLayer extends StatefulWidget {
  const PopupLayer({
    super.key,
    required this.services,
    required this.monitorId,
    required this.isMain,
    this.taken = EdgeInsets.zero,
    this.bars = const {},
  });

  final ShellServices services;
  final int monitorId;

  /// A popup without a monitor opens on the main one.
  final bool isMain;

  /// What the bars take from the sides of this monitor.
  final EdgeInsets taken;

  /// Every bar on this monitor.
  final Map<PanelEdge, BarPlace> bars;

  @override
  State<PopupLayer> createState() => _PopupLayerState();
}

class _PopupLayerState extends State<PopupLayer>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this);

  /// The one that is open or closes.
  BarPopup? _popup;
  bool _open = false;

  /// What had the keyboard before the popup.
  FocusNode? _before;

  @override
  void initState() {
    super.initState();
    barPopup.addListener(_follow);
    barTip.addListener(_tip);
    _popup = _mine;
    _open = _popup != null;
    if (_open) _progress.value = 1;
  }

  @override
  void didUpdateWidget(PopupLayer old) {
    super.didUpdateWidget(old);
    if (_mine != _popup && _open) _follow();
  }

  @override
  void dispose() {
    barPopup.removeListener(_follow);
    barTip.removeListener(_tip);
    _progress.dispose();
    super.dispose();
  }

  BarPopup? get _mine {
    final popup = barPopup.popup;
    return popup != null &&
            (popup.monitorId == widget.monitorId ||
                popup.monitorId == null && widget.isMain)
        ? popup
        : null;
  }

  void _tip() {
    if (mounted) setState(() {});
  }

  /// With the keyboard, one goes back to the item.
  void _escape() {
    final node = _before;
    barPopup.close();
    if (node?.context != null) node!.requestFocus();
  }

  void _follow() {
    if (!mounted) return;
    final next = _mine;
    if (next == null) {
      if (!_open) return;
      setState(() => _open = false);
      _progress
          .animateBack(
            0,
            duration: motion(context, 160),
            curve: Motion.md3EmphasizedAccelerate,
          )
          .whenCompleteOrCancel(() {
            if (mounted && !_open) setState(() => _popup = null);
          });
      return;
    }
    if (identical(next, _popup) && _open) return;
    final same = _open && _popup != null && next.stays(_popup!);
    if (!_open) _before = FocusManager.instance.primaryFocus;
    setState(() {
      _popup = next;
      _open = true;
    });
    if (same) return;
    _progress
      ..value = 0
      ..animateTo(
        1,
        duration: motion(context, 220),
        curve: Motion.md3EmphasizedDecelerate,
      );
  }

  @override
  Widget build(BuildContext context) {
    final popup = _popup, tip = barTip.tip;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (popup != null)
          ShellServicesScope(
            services: widget.services,
            child: IgnorePointer(
              ignoring: !_open,
              child: OfBar(
                popup.bar,
                key: ObjectKey(popup),
                child: _OpenPopup(
                  popup: popup,
                  taken: widget.taken,
                  bars: widget.bars,
                  open: _open,
                  progress: _progress,
                  onEscape: _escape,
                ),
              ),
            ),
          ),
        if (tip != null && tip.place.monitorId == widget.monitorId)
          _TipBox(tip: tip, taken: widget.taken),
      ],
    );
  }
}

/// The name of an item. It takes no input, and the item says it by itself.
class _TipBox extends ConsumerWidget {
  const _TipBox({required this.tip, required this.taken});
  final BarTip tip;
  final EdgeInsets taken;

  /// Small words with nothing around them, and without a blur.
  static const least = 0.85;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    final alpha = ref.watch(
      shellSettingsProvider.select(
        (s) => popupOpacity(settingsOfBar(s, tip.place.bar), look.theme),
      ),
    );
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: CustomSingleChildLayout(
          delegate: _BesideItem(tip.place, pixel, taken, tip: true),
          child: DecoratedBox(
            decoration: SmoothBox(
              borderRadius: BorderRadius.circular(look.theme.scaledRadius(10)),
              color: colors.surface.withValues(alpha: max(least, alpha)),
              border: Border.all(color: colors.track, width: pixel),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (i, line) in tip.lines.indexed)
                    Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: i == 0
                          ? look.body.copyWith(fontWeight: FontWeight.w600)
                          : look.note,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OpenPopup extends ConsumerWidget {
  const _OpenPopup({
    required this.popup,
    required this.taken,
    required this.bars,
    required this.open,
    required this.progress,
    required this.onEscape,
  });
  final BarPopup popup;
  final EdgeInsets taken;
  final Map<PanelEdge, BarPlace> bars;
  final bool open;
  final Animation<double> progress;
  final VoidCallback onEscape;

  /// Where the popup stands. It is as solid as its bar, so it leaves the bar,
  /// or joins it, when that changes while it is open.
  BarPopup _place(BuildContext context, WidgetRef ref) {
    final bar = bars[popup.side];
    if (popup.anchor == null || bar == null || bar.number != popup.bar) {
      return popup;
    }
    final theme = ShellTheme.of(context);
    final fused = ref.watch(
      barSettingsProvider.select((s) => joinsBar(s, theme)),
    );
    final ends = watchBarEnds(context, ref, side: popup.side, bars: bars);
    return popup.fit(
      fused: fused,
      corner: ends.start.hug,
      cornerEnd: ends.end.hug,
      solidStart: ends.start.solid,
      solidEnd: ends.end.solid,
      round: theme.outerRadius(popupNeck),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = _place(context, ref);
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    final look = PopupLook.of(context);
    final customize = popup.kind == BarPopupKind.customize;
    final compact = switch (popup.kind) {
      BarPopupKind.menu ||
      BarPopupKind.app ||
      BarPopupKind.windows ||
      BarPopupKind.more ||
      BarPopupKind.panel ||
      BarPopupKind.power => true,
      _ => false,
    };
    final content = Material(
      type: MaterialType.transparency,
      child: DefaultTextStyle(
        style: look.body,
        child: customize
            ? const CustomizePanel()
            : SingleChildScrollView(
                padding: EdgeInsets.all(compact ? 10 : 16),
                child: switch (popup.kind) {
                  BarPopupKind.player => const PlayerCard(),
                  BarPopupKind.usage => const UsageCard(),
                  BarPopupKind.sound => const SoundCard(),
                  BarPopupKind.network => const NetworkCard(),
                  BarPopupKind.bluetooth => const BluetoothCard(),
                  BarPopupKind.notifications => const NotificationsCard(),
                  BarPopupKind.power => const SessionCard(onDone: _close),
                  BarPopupKind.updates => const UpdatesCard(),
                  BarPopupKind.panel => PanelCard(popup: popup),
                  BarPopupKind.tray => const TrayCard(),
                  BarPopupKind.more => MoreCard(popup: popup),
                  BarPopupKind.menu => MenuCard(popup: popup),
                  BarPopupKind.windows => WindowsCard(popup: popup),
                  BarPopupKind.app => AppMenuCard(popup: popup),
                  BarPopupKind.options => OptionsCard(
                    id: popup.item!,
                    onClose: _close,
                  ),
                  BarPopupKind.customize => const SizedBox.shrink(),
                },
              ),
      ),
    );
    // One that only passes by does not take the keyboard, and what closes it
    // is the pointer that leaves.
    final passing = popup.passing;
    Widget keys(Widget child) => passing
        ? MouseRegion(
            onEnter: (_) => barPopup.stay(),
            onExit: (_) => barPopup.leave(),
            child: child,
          )
        : CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): onEscape,
            },
            child: PopupFocus(child: child),
          );
    return LayoutBuilder(
      builder: (context, constraints) => ShellOutsidePressScope(
        debugLabel: 'Flex bar popup',
        active: !passing,
        keyboardPolicy: open && !passing
            ? ShellKeyboardPolicy.capture
            : ShellKeyboardPolicy.none,
        onOutsidePress: _closeIfOpen,
        child: CustomSingleChildLayout(
          delegate: _BesideItem(place, pixel, taken),
          child: ShellInputRegion(
            debugLabel: 'Flex bar popup',
            active: open,
            child: keys(
              _Shape(
                popup: place,
                progress: progress,
                screen: constraints.biggest,
                taken: taken,
                pixel: pixel,
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _closeIfOpen() {
    if (open) barPopup.close();
  }
}

void _close() => barPopup.close();

/// The background of a popup, which grows from the side of the bar, with the
/// content inside of it.
class _Shape extends ConsumerWidget {
  const _Shape({
    required this.popup,
    required this.progress,
    required this.screen,
    required this.taken,
    required this.pixel,
    required this.child,
  });
  final BarPopup popup;
  final Animation<double> progress;
  final Size screen;
  final EdgeInsets taken;
  final double pixel;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    final radius = look.theme.outerRadius(19);
    final media = popup.kind == BarPopupKind.panel;
    final alpha = ref.watch(
      barSettingsProvider.select((s) => popupOpacity(s, look.theme)),
    );
    // Only the content fades, as one group, and only while it opens.
    final faded = FadeTransition(
      opacity: progress.drive(CurveTween(curve: const Interval(0.3, 1))),
      child: child,
    );
    final panel = media ? PopupLook.ofPanel(look.theme).panel : null;
    final shape = CustomPaint(
      painter: _ShapePainter(
        popup: popup,
        progress: progress,
        screen: screen,
        taken: taken,
        color: (panel?.from ?? colors.surface).withValues(alpha: alpha),
        to: panel?.to.withValues(alpha: alpha),
        line: colors.line,
        radius: radius,
        pixel: pixel,
      ),
      child: AnimatedBuilder(
        animation: progress,
        child: faded,
        builder: (context, child) {
          final done = progress.value >= 1;
          final toward = popup.anchor == null ? Offset.zero : _away(popup.side);
          return ClipPath(
            // The content scrolls, so its box is always the limit.
            clipBehavior: Clip.hardEdge,
            clipper: _Reveal(popup, progress.value, radius),
            child: Transform.translate(
              offset: done
                  ? Offset.zero
                  : -toward * (24 * (1 - progress.value)),
              child: child,
            ),
          );
        },
      ),
    );
    final clear = alpha < 1 && look.theme.backdropBlurEnabled;
    // The content stays the same one when only its background changes.
    return Stack(
      children: [
        if (clear)
          Positioned.fill(
            key: const ValueKey('behind'),
            child: LayoutBuilder(
              builder: (context, constraints) => AnimatedBuilder(
                animation: progress,
                builder: (context, _) {
                  final body = _shown(
                    popup,
                    constraints.biggest,
                    progress.value,
                    pixel,
                  );
                  return Stack(
                    children: [
                      Positioned.fromRect(
                        rect: body,
                        child: ShellBackdropBlur(
                          blur: true,
                          borderRadius: BorderRadius.circular(
                            min(radius, body.shortestSide / 2),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        KeyedSubtree(key: const ValueKey('popup'), child: shape),
      ],
    );
  }
}

/// From the bar to the middle of the monitor.
Offset _away(PanelEdge side) => switch (side) {
  PanelEdge.top || PanelEdge.hidden => const Offset(0, 1),
  PanelEdge.bottom => const Offset(0, -1),
  PanelEdge.left => const Offset(1, 0),
  PanelEdge.right => const Offset(-1, 0),
};

/// The part of a popup of this [size] that shows at [progress].
Rect _shown(BarPopup popup, Size size, double progress, double pixel) {
  if (popup.anchor == null || progress >= 1) return Offset.zero & size;
  double grow(double extent) => (extent * progress / pixel).round() * pixel;
  return switch (popup.side) {
    PanelEdge.top ||
    PanelEdge.hidden => Rect.fromLTWH(0, 0, size.width, grow(size.height)),
    PanelEdge.bottom => Rect.fromLTRB(
      0,
      size.height - grow(size.height),
      size.width,
      size.height,
    ),
    PanelEdge.left => Rect.fromLTWH(0, 0, grow(size.width), size.height),
    PanelEdge.right => Rect.fromLTRB(
      size.width - grow(size.width),
      0,
      size.width,
      size.height,
    ),
  };
}

class _Reveal extends CustomClipper<Path> {
  const _Reveal(this.popup, this.progress, this.radius);
  final BarPopup popup;
  final double progress, radius;

  @override
  Path getClip(Size size) {
    final box = _shown(popup, size, progress, 0.01);
    // Rows that scroll stay inside of the round corners.
    return Path()..addRRect(
      RRect.fromRectAndRadius(
        box,
        Radius.circular(min(radius, box.shortestSide / 2)),
      ),
    );
  }

  @override
  bool shouldReclip(_Reveal old) =>
      old.popup != popup || old.progress != progress || old.radius != radius;
}

class _ShapePainter extends CustomPainter {
  _ShapePainter({
    required this.popup,
    required this.progress,
    required this.screen,
    required this.taken,
    required this.color,
    required this.to,
    required this.line,
    required this.radius,
    required this.pixel,
  }) : super(repaint: progress);
  final BarPopup popup;
  final Animation<double> progress;
  final Size screen;
  final EdgeInsets taken;
  final Color color, line;

  /// The color at the far corner, for a background of two.
  final Color? to;
  final double radius, pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final body = _shown(popup, size, progress.value, pixel);
    if (body.width < 2 * pixel || body.height < 2 * pixel) return;
    final to = this.to;
    // Across the whole popup, also while only a part of it shows.
    final shade = to == null ? null : Shade(color, to, Offset.zero & size);
    final side = switch (popup.side) {
      PanelEdge.top || PanelEdge.hidden => BarSide.top,
      PanelEdge.bottom => BarSide.bottom,
      PanelEdge.left => BarSide.left,
      PanelEdge.right => BarSide.right,
    };
    if (popup.fused && popup.anchor != null) {
      final place = _placeOf(popup, size, screen, taken, pixel);
      final depth = side.vertical ? body.width : body.height;
      final corner = min(radius, depth / 2);
      paintFused(
        canvas,
        body,
        side,
        color,
        pixel,
        radius: corner,
        neck: min(place.neck, depth / 2),
        flushStart: place.flushStart,
        flushEnd: place.flushEnd,
        shade: shade,
      );
      return;
    }
    final round = Radius.circular(min(radius, body.shortestSide / 2));
    final box = RRect.fromRectAndRadius(body, round);
    paintSmooth(canvas, box, color, pixel, shade: shade);
    paintSmoothBorder(canvas, box, pixel, line, pixel);
  }

  @override
  bool shouldRepaint(_ShapePainter old) =>
      old.popup != popup ||
      old.screen != screen ||
      old.taken != taken ||
      old.color != color ||
      old.to != to ||
      old.line != line ||
      old.radius != radius ||
      old.pixel != pixel;
}

PopupPlace _placeOf(
  BarPopup popup,
  Size size,
  Size screen,
  EdgeInsets taken,
  double pixel,
) => placePopup(
  side: popup.side,
  anchor: popup.anchor,
  barEdge: popup.barEdge,
  fused: popup.fused,
  corner: popup.corner,
  cornerEnd: popup.cornerEnd,
  solidStart: popup.solidStart,
  solidEnd: popup.solidEnd,
  round: popup.round,
  size: size,
  screen: screen,
  taken: taken,
  pixel: pixel,
);

class _BesideItem extends SingleChildLayoutDelegate {
  const _BesideItem(this.popup, this.pixel, this.taken, {this.tip = false});
  final BarPopup popup;
  final double pixel;

  /// As small as its words.
  final bool tip;

  /// What the bars take from the sides of the monitor.
  final EdgeInsets taken;

  /// The free room between a popup and the other side of the monitor, or the
  /// bar there.
  static const _rest = 32.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final free = taken.deflateRect(Offset.zero & constraints.biggest);
    final edge = popup.barEdge;
    double down(double v) => max(0, (v / pixel).floorToDouble() * pixel);
    if (popup.anchor == null) {
      final room = panelRoom(taken).deflateSize(constraints.biggest);
      return BoxConstraints.tight(
        Size(
          down(min(popup.kind.width, room.width)),
          down(min(800, room.height)),
        ),
      );
    }
    // Never over a bar.
    final room = switch (popup.side) {
      PanelEdge.top || PanelEdge.hidden => Size(
        free.width - 2 * popupGap,
        free.bottom - edge - _rest,
      ),
      PanelEdge.bottom => Size(
        free.width - 2 * popupGap,
        edge - free.top - _rest,
      ),
      PanelEdge.left => Size(
        free.right - edge - _rest,
        free.height - 2 * popupGap,
      ),
      PanelEdge.right => Size(
        edge - free.left - _rest,
        free.height - 2 * popupGap,
      ),
    };
    if (tip) {
      return BoxConstraints.loose(
        Size(max(0, min(320, room.width)), max(0, room.height)),
      );
    }
    if (!popup.kind.width.isFinite) {
      return BoxConstraints.loose(Size(down(room.width), down(room.height)));
    }
    final width = down(min(popup.kind.width, room.width));
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: down(room.height),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) =>
      _placeOf(popup, childSize, size, taken, pixel).offset;

  @override
  bool shouldRelayout(_BesideItem old) =>
      old.popup != popup || old.pixel != pixel || old.taken != taken;
}
