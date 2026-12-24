// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math';

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../look.dart';
import '../state/popup.dart';
import 'module.dart';

/// Turns the wheel and two fingers on a touchpad into steps, 1 for up and -1
/// for down. Denial sends a notch of a wheel as one scroll or as some small
/// ones, and fingers as a pan with a start and an end.
class StepArea extends StatefulWidget {
  const StepArea({
    super.key,
    required this.onStep,
    this.onePerSwipe = false,
    required this.child,
  });
  final ValueChanged<int>? onStep;

  /// A swipe of any length is one step, instead of one for each [notch].
  final bool onePerSwipe;
  final Widget child;

  /// A notch of the wheel, and fingers that move as far.
  static const notch = 120.0;

  /// Fingers that move less than this only rest on the touchpad.
  static const _least = 24.0;

  @override
  State<StepArea> createState() => _StepAreaState();
}

class _StepAreaState extends State<StepArea> {
  double _sum = 0;
  bool _done = false;

  void _add(Offset by, double step) {
    final along = by.dy.abs() >= by.dx.abs() ? by.dy : by.dx;
    if (along == 0) return;
    if (along.sign != _sum.sign) _sum = 0;
    _sum += along;
    // A fraction of a pixel is lost with some scales.
    if (_sum.abs() < step - 0.5) return;
    final up = _sum < 0;
    // Never more than one step at a time, also after a very fast turn.
    _sum = _sum.remainder(step);
    if (_sum.abs() > step - 0.5) _sum = 0;
    _done = true;
    widget.onStep?.call(up ? 1 : -1);
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (event) =>
          _add((event as PointerScrollEvent).scrollDelta, StepArea.notch),
    );
  }

  void _start([_]) {
    _sum = 0;
    _done = false;
  }

  void _pan(PointerPanZoomUpdateEvent event) {
    final once = widget.onePerSwipe;
    if (once && _done) return;
    // The content follows the fingers, against the direction of a scroll.
    _add(-event.panDelta, once ? StepArea._least : StepArea.notch);
  }

  @override
  Widget build(BuildContext context) => widget.onStep == null
      ? widget.child
      : Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _wheel,
          onPointerPanZoomStart: _start,
          onPointerPanZoomUpdate: _pan,
          onPointerPanZoomEnd: _start,
          child: widget.child,
        );
}

/// Opens the menu of an item with the right button, Shift+F10 or the menu key.
class ItemMenu extends StatelessWidget {
  const ItemMenu({
    super.key,
    required this.scope,
    required this.item,
    required this.child,
  });
  final BarScope scope;
  final String? item;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    void open([Offset? at]) => barPopup.open(
      scope.popupAt(
        context,
        BarPopupKind.menu,
        item: item,
        // The menu of the bar opens where the pointer is.
        at: item == null ? at : null,
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.contextMenu): open,
        const SingleActivator(LogicalKeyboardKey.f10, shift: true): open,
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (details) => open(details.localPosition),
        child: child,
      ),
    );
  }
}

/// Shows the name of a part of the bar beside it. The bar's own surface ends
/// at the edge of the bar, so the surface of the popups draws it.
class BarTipArea extends StatefulWidget {
  const BarTipArea({
    super.key,
    required this.scope,
    required this.text,
    required this.focused,
    required this.child,
  });
  final BarScope scope;

  /// The first line is the name, and the others say more.
  final String text;
  final bool focused;
  final Widget child;

  @override
  State<BarTipArea> createState() => _BarTipAreaState();
}

class _BarTipAreaState extends State<BarTipArea> {
  BarTip? _make() => !mounted || barPopup.popup != null
      ? null
      : BarTip(
          place: widget.scope.popupAt(context, BarPopupKind.menu),
          lines: widget.text.split('\n').take(5).toList(),
        );

  @override
  void didUpdateWidget(BarTipArea old) {
    super.didUpdateWidget(old);
    if (old.focused != widget.focused) {
      widget.focused ? barTip.enter(this, _make) : barTip.leave(this);
    } else if (old.text != widget.text) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => barTip.refresh(this, _make),
      );
    }
  }

  @override
  void dispose() {
    final tips = barTip;
    WidgetsBinding.instance.addPostFrameCallback((_) => tips.leave(this));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    opaque: false,
    onEnter: (_) => barTip.enter(this, _make),
    onExit: (_) => barTip.leave(this),
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => barTip.hide(),
      onPointerSignal: (_) => barTip.hide(),
      onPointerPanZoomStart: (_) => barTip.hide(),
      child: widget.child,
    ),
  );
}

/// An item that answers the mouse, touch and the keyboard.
class ModuleButton extends StatefulWidget {
  const ModuleButton({
    super.key,
    required this.scope,
    required this.item,
    required this.label,
    required this.child,
    this.group = true,
    this.onTap,
    this.atPress = false,
    this.onMiddle,
    this.onBack,
    this.onForward,
    this.onWheel,
    this.popup,
    this.tip,
  });

  final BarScope scope;

  /// Whether [onTap] runs when the button goes down. Something that closes by
  /// itself at a press outside of it would be closed before the button is up,
  /// and the tap would open it again.
  final bool atPress;

  /// The words beside the bar, when they are not the label.
  final String? tip;

  /// The id of the item, for its menu.
  final String item;

  /// The state of the item and its name, in words.
  final String label;
  final Widget child;

  /// Whether it has a background of its own at rest.
  final bool group;
  final VoidCallback? onTap, onMiddle, onBack, onForward;

  /// Gets 1 for up and -1 for down.
  final ValueChanged<int>? onWheel;

  /// The popup that a tap opens and closes, in place of [onTap].
  final BarPopupKind? popup;

  @override
  State<ModuleButton> createState() => _ModuleButtonState();
}

class _ModuleButtonState extends State<ModuleButton> {
  bool _hovered = false, _focused = false;

  /// A press outside of a popup closes it, and a press here is outside. This
  /// says that it was open before, so the tap does not open it again.
  bool _wasOpen = false;

  bool get _open {
    final popup = barPopup.popup;
    return popup != null &&
        popup.monitorId == widget.scope.monitorId &&
        popup.bar == widget.scope.bar &&
        popup.item == widget.item &&
        popup.kind == widget.popup;
  }

  void _down(PointerDownEvent event) {
    _wasOpen = _open;
    final action = switch (event.buttons) {
      kPrimaryButton when widget.atPress => widget.onTap,
      kMiddleMouseButton => widget.onMiddle,
      kBackMouseButton => widget.onBack,
      kForwardMouseButton => widget.onForward,
      _ => null,
    };
    action?.call();
  }

  void _tap() {
    final kind = widget.popup;
    if (kind == null) return widget.onTap?.call();
    final wasOpen = _wasOpen || _open;
    _wasOpen = false;
    if (wasOpen) return barPopup.close();
    barPopup.open(widget.scope.popupAt(context, kind, item: widget.item));
  }

  @override
  Widget build(BuildContext context) => ShellInputRegion(
    debugLabel: 'Flex bar item',
    child: Semantics(
      button: true,
      label: widget.label,
      // The screen reader has no press, only this.
      onTap: widget.atPress ? _tap : null,
      child: StepArea(
        onStep: widget.onWheel,
        child: BarTipArea(
          scope: widget.scope,
          text: widget.tip ?? widget.label,
          focused: _focused,
          child: FocusableActionDetector(
            mouseCursor: widget.scope.services.linkCursor,
            onShowFocusHighlight: (value) => setState(() => _focused = value),
            onShowHoverHighlight: (value) => setState(() => _hovered = value),
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) => _tap(),
              ),
            },
            child: Listener(
              onPointerDown: _down,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: widget.atPress,
                onTap: widget.atPress ? () {} : _tap,
                child: ExcludeSemantics(
                  child: Padding(
                    padding: widget.scope.space.around,
                    child: ListenableBuilder(
                      listenable: barPopup,
                      builder: (context, child) => ItemFrame(
                        space: widget.scope.space,
                        group: widget.group,
                        hovered: _hovered,
                        open: _open,
                        focused: _focused,
                        child: child!,
                      ),
                      child: Center(child: widget.child),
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

/// A small button inside an item, such as pause. It takes clicks across the
/// whole bar, up to the edge of the screen, and looks as high as the item.
class PartButton extends StatefulWidget {
  const PartButton({
    super.key,
    required this.scope,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.size,
  });
  final BarScope scope;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  /// Its length along the bar.
  final double size;

  @override
  State<PartButton> createState() => _PartButtonState();
}

class _PartButtonState extends State<PartButton> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final space = widget.scope.space, colors = space.colors;
    final on = widget.onTap != null;
    final tile = space.snap(space.item < 32 ? space.item : space.item - 6);
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      child: BarTipArea(
        scope: widget.scope,
        text: widget.label,
        focused: _focused,
        child: FocusableActionDetector(
          enabled: on,
          mouseCursor: on
              ? widget.scope.services.linkCursor
              : MouseCursor.defer,
          onShowFocusHighlight: (value) => setState(() => _focused = value),
          onShowHoverHighlight: (value) => setState(() => _hovered = value),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => widget.onTap?.call(),
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap ?? () {},
            child: SizedBox(
              width: space.horizontal ? widget.size : space.thickness,
              height: space.horizontal ? space.thickness : widget.size,
              child: Padding(
                padding: space.around,
                child: Center(
                  child: SizedBox(
                    width: space.horizontal ? widget.size : tile,
                    height: space.horizontal ? tile : widget.size,
                    child: ItemFrame(
                      space: space,
                      hovered: on && _hovered,
                      // The same middle as the corners of the item around it.
                      corners: max(
                        0,
                        space.itemRadius - (space.item - tile) / 2,
                      ),
                      focused: _focused,
                      child: Center(
                        child: BarIcon(
                          widget.icon,
                          space,
                          color: on
                              ? colors.text
                              : colors.text.withValues(alpha: 0.4),
                        ),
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

/// How long a change takes with the animation scale of the user.
Duration motion(BuildContext context, int milliseconds) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Motion.scaled(Duration(milliseconds: milliseconds));
