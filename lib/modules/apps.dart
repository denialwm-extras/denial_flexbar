// SPDX-License-Identifier: GPL-3.0-only
/// The pinned apps and the open ones. SPEC 19.1.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../fit.dart';
import '../layout_model.dart';
import '../look.dart';
import '../options.dart';
import '../space.dart';
import '../state/bars.dart';
import '../state/open_apps.dart';
import '../state/popup.dart';
import 'button.dart';
import 'module.dart';

/// Before the key of an app that has no room, in the list for More.
const appPiece = 'apps/';

class AppsModule extends BarModule {
  const AppsModule() : super('apps', 'Apps', Icons.dashboard_rounded);

  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [windowsFrom, closedApps, appIcons];

  static double _between(BarSpace space) => max(space.pixel, space.snap(2));

  static double _length(BarSpace space, int apps) =>
      apps == 0 ? 0 : apps * space.item + (apps - 1) * _between(space);

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) => [
    _length(
      scope.space,
      watchApps(ref, scope.services, scope.monitorId, quiet: true).length,
    ),
  ];

  /// The closed ones leave before any item, from the end. The open ones stay
  /// as long as anything else can leave, and one of them stays always.
  @override
  ({List<FitPiece> first, List<FitPiece> last}) pieces(
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
  ) {
    final apps = watchApps(ref, scope.services, scope.monitorId, quiet: true);
    var left = apps.length;
    FitPiece piece(OpenApp app) =>
        (id: '$appPiece${app.key}', size: _length(scope.space, --left));
    return (
      first: [
        for (final app in apps.reversed)
          if (app.closed) piece(app),
      ],
      last: [
        for (final app
            in apps.where((app) => !app.closed).skip(1).toList()
              ..sort((a, b) => apps.indexOf(b).compareTo(apps.indexOf(a))))
          piece(app),
      ],
    );
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) => _Apps(scope: scope, icons: appIcons.of(entry) / 100);
}

class _Apps extends ConsumerStatefulWidget {
  const _Apps({required this.scope, required this.icons});
  final BarScope scope;

  /// How large the icons are, 1 for as large as the style has them.
  final double icons;
  @override
  ConsumerState<_Apps> createState() => _AppsState();
}

class _AppsState extends ConsumerState<_Apps> {
  /// The app that somebody drags, where it was, and how far it went.
  String? _dragged;
  int _from = 0;
  double _by = 0;

  double get _step =>
      widget.scope.space.item + AppsModule._between(widget.scope.space);

  int _target(int pinned) =>
      (_from + (_by / _step).round()).clamp(0, max(0, pinned - 1));

  static List<OpenApp> _moved(List<OpenApp> apps, int from, int to) {
    final next = [...apps];
    next.insert(to, next.removeAt(from));
    return next;
  }

  void _drop(List<OpenApp> pinned) {
    final from = pinned.indexWhere((app) => app.key == _dragged);
    final to = _target(pinned.length);
    setState(() => _dragged = null);
    if (from >= 0 && from != to) {
      savePinnedOrder(ref, _moved(pinned, from, to));
    }
  }

  void _nudge(List<OpenApp> pinned, OpenApp app, int by) {
    final from = pinned.indexOf(app), to = from + by;
    if (from < 0 || to < 0 || to >= pinned.length) return;
    savePinnedOrder(ref, _moved(pinned, from, to));
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, space = scope.space;
    final gone = barHidden.of(scope.monitorId, scope.bar).toSet();
    final apps = [
      for (final app in watchApps(ref, scope.services, scope.monitorId))
        if (!gone.contains('$appPiece${app.key}')) app,
    ];
    final monitors = watchMonitors(ref);
    final taskbar = ref.watch(
      barSettingsProvider.select((s) => readStyle(s) == BarStyle.taskbar),
    );
    final pinned = [
      for (final app in apps)
        if (app.pinned) app,
    ];
    final from = pinned.indexWhere((app) => app.key == _dragged);
    final order = from < 0
        ? apps
        : [
            ..._moved(pinned, from, _target(pinned.length)),
            ...apps.skip(pinned.length),
          ];
    final end = max(0.0, (pinned.length - 1) * _step);
    return ShellInputRegion(
      debugLabel: 'Flex bar apps',
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final app in apps)
            () {
              final dragged = from >= 0 && app.key == _dragged;
              final at = dragged
                  ? (_from * _step + _by).clamp(0.0, end)
                  : order.indexOf(app) * _step;
              return AnimatedPositioned(
                key: ValueKey(app.key),
                duration: _dragged == null || dragged
                    ? Duration.zero
                    : motion(context, 150),
                curve: Motion.standard,
                left: space.horizontal ? at : 0,
                top: space.horizontal ? 0 : at,
                width: space.horizontal ? space.item : space.thickness,
                height: space.horizontal ? space.thickness : space.item,
                child: _AppCell(
                  scope: scope,
                  app: app,
                  taskbar: taskbar,
                  icons: widget.icons,
                  label: appLabel(app, scope.monitorId, monitors),
                  tip: appTip(app, scope.monitorId, monitors),
                  onNudge: app.pinned ? (by) => _nudge(pinned, app, by) : null,
                  onDragStart: app.pinned
                      ? () => setState(() {
                          _dragged = app.key;
                          _from = pinned.indexOf(app);
                          _by = 0;
                        })
                      : null,
                  onDrag: (by) => setState(() => _by += by),
                  onDrop: () => _drop(pinned),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

class _AppCell extends ConsumerStatefulWidget {
  const _AppCell({
    required this.scope,
    required this.app,
    required this.taskbar,
    required this.icons,
    required this.label,
    required this.tip,
    required this.onNudge,
    required this.onDragStart,
    required this.onDrag,
    required this.onDrop,
  });
  final BarScope scope;
  final OpenApp app;
  final bool taskbar;
  final double icons;
  final String label, tip;

  /// Moves a pinned app one place, -1 for toward the start.
  final ValueChanged<int>? onNudge;
  final VoidCallback? onDragStart;
  final ValueChanged<double> onDrag;
  final VoidCallback onDrop;

  @override
  ConsumerState<_AppCell> createState() => _AppCellState();
}

class _AppCellState extends ConsumerState<_AppCell> {
  /// As long as the pointer rests before the windows show.
  static const _rest = Duration(milliseconds: 500);

  bool _hovered = false, _focused = false, _wasOpen = false;
  Timer? _timer;

  OpenApp get _app => widget.app;

  @override
  void didUpdateWidget(_AppCell old) {
    super.didUpdateWidget(old);
    if (_app.closed) _timer?.cancel();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  bool _isMine(BarPopup? popup) =>
      popup != null &&
      popup.monitorId == widget.scope.monitorId &&
      popup.bar == widget.scope.bar &&
      popup.item == _app.key &&
      (popup.kind == BarPopupKind.windows || popup.kind == BarPopupKind.app);

  BarPopup _popup(BarPopupKind kind) =>
      widget.scope.popupAt(context, kind, item: _app.key);

  void _enter(PointerEnterEvent event) {
    final open = barPopup.popup;
    if (_isMine(open)) return barPopup.stay();
    if (_app.closed || event.kind != PointerDeviceKind.mouse) return;
    // From one app to its neighbor there is no second wait.
    if (open?.passing ?? false) return _showPassing();
    _timer?.cancel();
    _timer = Timer(_rest, _showPassing);
  }

  void _exit(PointerExitEvent event) {
    _timer?.cancel();
    if (_isMine(barPopup.popup)) barPopup.leave();
  }

  void _showPassing() {
    if (!mounted || _app.closed) return;
    final open = barPopup.popup;
    if (open != null && !open.passing) return;
    final place = _popup(BarPopupKind.windows);
    barPopup.open(
      place.to(BarPopupKind.windows, item: _app.key, passing: true),
    );
  }

  void _launch() {
    final id = _app.launch;
    if (id == null) return;
    unawaited(
      widget.scope.services.launchApplication(
        id,
        monitorId: widget.scope.monitorId,
      ),
    );
  }

  /// A press outside of a popup closes it before the tap, and this says that
  /// it was open. One that only passes by stays, and a tap keeps it.
  void _down(PointerDownEvent event) {
    _timer?.cancel();
    final open = barPopup.popup;
    _wasOpen =
        _isMine(open) && open!.kind == BarPopupKind.windows && !open.passing;
    if (event.buttons == kMiddleMouseButton) {
      if (open?.passing ?? false) barPopup.close();
      _launch();
    }
  }

  void _tap() {
    final wasOpen = _wasOpen;
    _wasOpen = false;
    final windows = _app.windows;
    if (windows.length > 1) {
      if (wasOpen) return barPopup.close();
      return barPopup.open(_popup(BarPopupKind.windows));
    }
    barPopup.close();
    if (windows.isEmpty) return _launch();
    final window = windows.single;
    final services = widget.scope.services;
    if (window.here && window.active && !window.minimized) {
      return services.minimizeWindow(window.id);
    }
    goToWindow(services, window);
  }

  void _menu() {
    _timer?.cancel();
    barPopup.open(_popup(BarPopupKind.app));
  }

  void _step(int step) {
    _timer?.cancel();
    final next = nextWindow(_app, step);
    if (next != null) widget.scope.services.activateWindow(next.id);
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, space = scope.space;
    final nudge = widget.onNudge, horizontal = space.horizontal;
    void start(DragStartDetails _) {
      _timer?.cancel();
      if (barPopup.popup?.passing ?? false) barPopup.close();
      widget.onDragStart!();
    }

    void update(DragUpdateDetails details) =>
        widget.onDrag(details.primaryDelta ?? 0);
    void done([DragEndDetails? _]) => widget.onDrop();
    final sorts = widget.onDragStart != null;
    return Semantics(
      button: true,
      selected: _app.active,
      label: widget.label,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.contextMenu): _menu,
          const SingleActivator(LogicalKeyboardKey.f10, shift: true): _menu,
          if (nudge != null) ...{
            SingleActivator(
              horizontal
                  ? LogicalKeyboardKey.arrowLeft
                  : LogicalKeyboardKey.arrowUp,
              alt: true,
            ): () =>
                nudge(-1),
            SingleActivator(
              horizontal
                  ? LogicalKeyboardKey.arrowRight
                  : LogicalKeyboardKey.arrowDown,
              alt: true,
            ): () =>
                nudge(1),
          },
        },
        child: StepArea(
          onePerSwipe: true,
          onStep: _step,
          child: BarTipArea(
            scope: scope,
            text: widget.tip,
            focused: _focused,
            // After the area of the tip, so that the windows take its place.
            child: MouseRegion(
              opaque: false,
              onEnter: _enter,
              onExit: _exit,
              child: FocusableActionDetector(
                mouseCursor: scope.services.linkCursor,
                onShowFocusHighlight: (value) =>
                    setState(() => _focused = value),
                onShowHoverHighlight: (value) =>
                    setState(() => _hovered = value),
                actions: {
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) => _tap(),
                  ),
                },
                child: Listener(
                  onPointerDown: _down,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _tap,
                    onSecondaryTapUp: (_) => _menu(),
                    onHorizontalDragStart: sorts && horizontal ? start : null,
                    onHorizontalDragUpdate: sorts && horizontal ? update : null,
                    onHorizontalDragEnd: sorts && horizontal ? done : null,
                    onHorizontalDragCancel: sorts && horizontal ? done : null,
                    onVerticalDragStart: sorts && !horizontal ? start : null,
                    onVerticalDragUpdate: sorts && !horizontal ? update : null,
                    onVerticalDragEnd: sorts && !horizontal ? done : null,
                    onVerticalDragCancel: sorts && !horizontal ? done : null,
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: space.around,
                        child: ListenableBuilder(
                          listenable: barPopup,
                          builder: (context, _) => AppMark(
                            space: space,
                            app: _app,
                            taskbar: widget.taskbar,
                            icons: widget.icons,
                            hovered: _hovered,
                            focused: _focused,
                            open: _isMine(barPopup.popup),
                            icon: scope.services.buildApplicationIcon(
                              context,
                              _app.icon,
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
        ),
      ),
    );
  }
}

/// How one app looks in its cell.
class AppMark extends StatelessWidget {
  const AppMark({
    super.key,
    required this.space,
    required this.app,
    required this.taskbar,
    required this.icon,
    this.icons = 1,
    this.hovered = false,
    this.focused = false,
    this.open = false,
  });
  final BarSpace space;
  final OpenApp app;

  /// The style with a larger icon.
  final bool taskbar;
  final bool hovered, focused, open;
  final Widget icon;
  final double icons;

  /// At most this many marks in one cell.
  static const most = 3;

  /// Larger ones may go nearer to the edge of the cell.
  static double iconSize(
    BarSpace space, {
    required bool taskbar,
    double icons = 1,
  }) => space.snap(
    min(
      space.item - (icons > 1 ? 4 : 8),
      max(
        icons < 1 ? 12.0 : 16.0,
        space.item * (taskbar ? 0.72 : 0.6) * space.scale * icons,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = space.colors, side = space.side;
    final small = space.item <= 32, horizontal = space.horizontal;
    final size = iconSize(space, taskbar: taskbar, icons: icons);
    final thick = small ? 2.0 : 3.0, dot = small ? 3.0 : 5.0;
    final here = min(app.here.length, most);
    final away = min(app.away.length, most - here);
    Widget full(double along, Color color) => SizedBox(
      width: horizontal ? along : thick,
      height: horizontal ? thick : along,
      child: BarShape(space, radius: thick / 2, color: color),
    );
    final marks = [
      if (app.active)
        full(small ? 10 : 16, colors.ink)
      else
        for (var i = 0; i < here; i++) full(dot, colors.dim),
      for (var i = 0; i < away; i++)
        SizedBox.square(
          dimension: small ? 4 : 5,
          child: BarShape(
            space,
            radius: 2.5,
            ring: colors.dim,
            ringWidth: small ? 1 : 1.25,
          ),
        ),
    ];
    // The marks are at the outer edge, and below the icon in a bar at the top.
    final by = small
        ? 3.0
        : horizontal && space.item >= 36
        ? 3.0
        : 0.0;
    final edge = small ? 0.0 : 1.0;
    return ItemFrame(
      space: space,
      open: open || app.active,
      hovered: hovered,
      focused: focused,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: switch (side) {
              PanelEdge.left => EdgeInsets.only(left: by),
              PanelEdge.right => EdgeInsets.only(right: by),
              _ => EdgeInsets.only(bottom: by),
            },
            child: Center(
              child: Opacity(
                opacity: app.minimized ? 0.5 : 1,
                child: SizedBox.square(dimension: size, child: icon),
              ),
            ),
          ),
          if (marks.isNotEmpty)
            Positioned(
              left: side == PanelEdge.right ? null : (horizontal ? 0 : edge),
              right: side == PanelEdge.right ? edge : (horizontal ? 0 : null),
              top: horizontal ? null : 0,
              bottom: horizontal ? edge : 0,
              child: Flex(
                direction: horizontal ? Axis.horizontal : Axis.vertical,
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: small ? 1 : 2,
                children: marks,
              ),
            ),
          if (app.attention)
            Positioned(
              right: small ? 0 : 3,
              top: small ? 0 : 3,
              child: SizedBox.square(
                dimension: small ? 6 : 9,
                child: BarShape(
                  space,
                  radius: small ? 3 : 4.5,
                  color: colors.ink,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
