// SPDX-License-Identifier: GPL-3.0-only
/// A bar that comes and goes over the edge of its monitor. SPEC 21.7.
library;

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'modules/button.dart';
import 'state/bars.dart';
import 'state/bars_room.dart';

/// Slides what it has in when somebody turned bar [number] on, and out when
/// the bar goes. Denial takes the surface away once the room of the bar is
/// free again, so [keepsRoom] waits with that until the bar is gone.
class BarSlide extends ConsumerStatefulWidget {
  const BarSlide({
    super.key,
    required this.number,
    required this.side,
    required this.thickness,
    required this.visible,
    this.keepsRoom = false,
    required this.child,
  });

  final int number;
  final PanelEdge side;

  /// How far it goes.
  final double thickness;
  final bool visible, keepsRoom;
  final Widget child;

  @override
  ConsumerState<BarSlide> createState() => _BarSlideState();
}

class _BarSlideState extends ConsumerState<BarSlide>
    with SingleTickerProviderStateMixin {
  /// 1 is in its place.
  late final AnimationController _at;
  late bool _enters = widget.visible && barsRoom.enters(widget.number);
  bool _leaves = false;

  @override
  void initState() {
    super.initState();
    _at = AnimationController(vsync: this, value: _enters ? 0 : 1);
    ref.listenManual(
      shellSettingsProvider.select(
        (settings) => readBar(settings, widget.number)?.on ?? false,
      ),
      (_, on) => on ? _come() : _go(),
    );
  }

  bool get _moves => widget.visible && motion(context, 1) > Duration.zero;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tell();
    if (!_enters) return;
    _enters = false;
    // The corners of the bar, and the other monitors, start with this one.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => barsRoom.entered(widget.number),
    );
    _come();
  }

  @override
  void didUpdateWidget(BarSlide old) {
    super.didUpdateWidget(old);
    _tell();
  }

  void _tell() {
    if (widget.keepsRoom) barsRoom.canSlide(widget.number, this, _moves);
  }

  void _come() {
    _leaves = false;
    if (!_moves) {
      _at.value = 1;
      return;
    }
    _at.animateTo(
      1,
      duration: motion(context, 200),
      curve: Motion.md3EmphasizedDecelerate,
    );
  }

  void _go() {
    if (!_moves) return;
    _leaves = true;
    _at
        .animateBack(
          0,
          duration: motion(context, 160),
          curve: Motion.md3EmphasizedAccelerate,
        )
        .whenCompleteOrCancel(() {
          if (mounted && _leaves) barsRoom.left(widget.number, this);
        });
  }

  @override
  void dispose() {
    barsRoom.canSlide(widget.number, this, false);
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _at,
    builder: (context, child) {
      final out = (1 - _at.value) * widget.thickness;
      return Transform.translate(
        offset: switch (widget.side) {
          PanelEdge.top || PanelEdge.hidden => Offset(0, -out),
          PanelEdge.bottom => Offset(0, out),
          PanelEdge.left => Offset(-out, 0),
          PanelEdge.right => Offset(out, 0),
        },
        child: IgnorePointer(ignoring: _leaves, child: child),
      );
    },
    child: widget.child,
  );
}
