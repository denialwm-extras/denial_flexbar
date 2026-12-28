// SPDX-License-Identifier: GPL-3.0-only
@Plugin()
library;

import 'dart:async';

import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_sdk/composition.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'bar.dart';
import 'neighbors.dart';
import 'options.dart';
import 'popups/popup_layer.dart';
import 'slide.dart';
import 'space.dart';
import 'state/bar_setup.dart';
import 'state/bars.dart';
import 'state/bars_room.dart';
import 'state/old_names.dart';
import 'state/popup.dart';
import 'tasks/window.dart';

/// The bars that show on a monitor.
Map<PanelEdge, BarPlace> barsAt(ShellSurfaceEnvironment environment) =>
    environment.output.inputOnly
    ? const {}
    : barsOn(
        environment.settings,
        environment.output.name,
        main: environment.isMainOutput,
      );

/// Where bar [number] is on a monitor, or nothing when it is not there. A bar
/// at the side is between the ones at the top and at the bottom.
Rect? barBounds(ShellSurfaceEnvironment environment, [int number = 0]) {
  final bars = barsAt(environment);
  final bar = bars.values.where((bar) => bar.number == number).firstOrNull;
  if (bar == null) return null;
  final screen = environment.output.logicalRect;
  if (bar.side.isHorizontal) {
    return ShellSurfacePlacement.edgeBounds(screen, bar.side, bar.thickness);
  }
  final taken = takenBy(bars);
  return ShellSurfacePlacement.edgeBounds(
    Rect.fromLTRB(
      screen.left,
      screen.top + taken.top,
      screen.right,
      screen.bottom - taken.bottom,
    ),
    bar.side,
    bar.thickness,
  );
}

/// Not over a fullscreen app and not over the lock screen.
bool barVisible(ShellSurfaceEnvironment environment) =>
    !environment.locked &&
    !environment.wallpaperSelectorVisible &&
    (!environment.fullscreen ||
        environment.overview ||
        environment.desktopVisible);

/// One bar of a monitor. Denial needs to know each surface when it is built,
/// so there is one class for each bar that can be.
abstract class FlexBarBase implements ShellSurface {
  const FlexBarBase(this.number);
  final int number;
  @override
  String get id => _idOf('bar', number);
  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.desktopControls;
  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment environment) =>
      switch (barBounds(environment, number)) {
        final bounds? => ShellSurfacePlacement(
          bounds: bounds,
          visible: barVisible(environment),
        ),
        null => null,
      };
  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      _Surroundings(
        surface: surface,
        builder: (context, environment) {
          final bounds = barBounds(environment, number);
          if (bounds == null) return const SizedBox.shrink();
          final bars = barsAt(environment);
          final bar = bars.values.firstWhere((bar) => bar.number == number);
          return OfBar(
            number,
            child: BarSlide(
              number: number,
              side: bar.side,
              thickness: bar.thickness,
              visible: barVisible(environment),
              keepsRoom: true,
              child: FlexBar(
                services: surface.services,
                monitorId: environment.output.monitorId,
                side: bar.side,
                thickness: bar.thickness,
                origin: bounds.topLeft - environment.output.logicalRect.topLeft,
                bars: bars,
                visible: barVisible(environment),
              ),
            ),
          );
        },
      );
}

/// The first one has the names from when there was only one.
String _idOf(String part, int number) =>
    'licorice_flexbar.$part${number == 0 ? '' : '_${number + 1}'}';

@Provides(ShellSurface)
class FlexBarSurface extends FlexBarBase {
  const FlexBarSurface() : super(0);
}

@Provides(ShellSurface)
class FlexBarSurface2 extends FlexBarBase {
  const FlexBarSurface2() : super(1);
}

@Provides(ShellSurface)
class FlexBarSurface3 extends FlexBarBase {
  const FlexBarSurface3() : super(2);
}

@Provides(ShellSurface)
class FlexBarSurface4 extends FlexBarBase {
  const FlexBarSurface4() : super(3);
}

/// Above the windows and as large as the monitor. It takes no input outside
/// of an open popup, and is empty without one.
@Provides(ShellSurface)
class FlexBarPopupSurface implements ShellSurface {
  const FlexBarPopupSurface();
  @override
  String get id => 'licorice_flexbar.popup';
  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.aboveWindows;
  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment environment) =>
      environment.output.inputOnly
      ? null
      : ShellSurfacePlacement(
          bounds: environment.output.logicalRect,
          visible: !environment.locked,
        );
  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      _Surroundings(
        surface: surface,
        onChange: _closeWithBar,
        builder: (context, environment) => _KeepRoom(
          child: Stack(
            fit: StackFit.expand,
            children: [
              TaskManagerLayer(
                services: surface.services,
                monitorId: environment.output.monitorId,
                monitorName: environment.output.name,
                isMain: environment.isMainOutput,
                taken: takenBy(barsAt(environment)),
              ),
              PopupLayer(
                services: surface.services,
                monitorId: environment.output.monitorId,
                isMain: environment.isMainOutput,
                bars: barsAt(environment),
                taken: takenBy(barsAt(environment)),
              ),
            ],
          ),
        ),
      );
}

/// Keeps the room of the bars right, also while none of them is on, and
/// follows the page in Settings. It is here because this surface is always
/// there.
class _KeepRoom extends StatefulWidget {
  const _KeepRoom({required this.child});
  final Widget child;
  @override
  State<_KeepRoom> createState() => _KeepRoomState();
}

class _KeepRoomState extends State<_KeepRoom> {
  ProviderSubscription<void>? _room, _taskbar;
  OldNames? _oldNames;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Not with a WidgetRef: that one rests while the surface is hidden.
    final container = ProviderScope.containerOf(context);
    _oldNames ??= OldNames(container);
    _room ??= container.listen(barsRoomProvider, (_, _) {});
    _taskbar ??= container.listen(taskbarFromSettingsProvider, (_, _) {});
  }

  @override
  void dispose() {
    _oldNames?.close();
    _room?.close();
    _taskbar?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A popup beside the bar leaves with it, or when the bar moves.
void _closeWithBar(ShellSurfaceEnvironment old, ShellSurfaceEnvironment now) {
  final popup = barPopup.popup;
  if (popup == null) return;
  if (now.locked || now.overview && !old.overview) return barPopup.close();
  if (popup.anchor == null || popup.monitorId != now.output.monitorId) return;
  if (!barVisible(now) ||
      barBounds(now, popup.bar) != barBounds(old, popup.bar)) {
    barPopup.close();
  }
}

/// The first bar that is on, alone: other parts of the shell read the
/// thickness of the bar from it. Denial takes the reservations in the order of
/// the names of these classes, and uses the largest one on each edge.
@Provides(ShellWorkArea)
class FlexBarWorkArea implements ShellWorkArea {
  const FlexBarWorkArea();
  @override
  ShellWorkAreaReservation? reserve(ShellLayoutSettings settings) =>
      barsRoom.reserve(0, settings);
}

/// A bar with the gap between it and the windows.
@Provides(ShellWorkArea)
class FlexBarWorkGap implements ShellWorkArea {
  const FlexBarWorkGap();
  @override
  ShellWorkAreaReservation? reserve(ShellLayoutSettings settings) =>
      barsRoom.reserve(1, settings);
}

@Provides(ShellWorkArea)
class FlexBarWorkGap2 implements ShellWorkArea {
  const FlexBarWorkGap2();
  @override
  ShellWorkAreaReservation? reserve(ShellLayoutSettings settings) =>
      barsRoom.reserve(2, settings);
}

@Provides(ShellWorkArea)
class FlexBarWorkGap3 implements ShellWorkArea {
  const FlexBarWorkGap3();
  @override
  ShellWorkAreaReservation? reserve(ShellLayoutSettings settings) =>
      barsRoom.reserve(3, settings);
}

@Provides(ShellWorkArea)
class FlexBarWorkGap4 implements ShellWorkArea {
  const FlexBarWorkGap4();
  @override
  ShellWorkAreaReservation? reserve(ShellLayoutSettings settings) =>
      barsRoom.reserve(4, settings);
}

/// The way back when the bar has no settings button, or is not on the screen.
@Provides(ShellAction)
class OpenBarSettings implements ShellAction {
  const OpenBarSettings();
  @override
  String get id => 'licorice_flexbar.settings';
  @override
  String get provider => 'Flex Bar for Denial';
  @override
  String label(BuildContext context) => 'Open bar settings';
  @override
  String description(BuildContext context) =>
      'Change the bar, also when nothing is on it.';
  @override
  void invoke(ShellActionContext context) => barPopup.open(
    BarPopup(
      kind: BarPopupKind.customize,
      monitorId: context.monitorId,
      bar: barPopup.edited,
    ),
  );
}

/// Settings draws the page of a plugin and has no room for a button there, so
/// this is a shortcut.
@Provides(ShellAction)
class OpenTaskbarSettings implements ShellAction {
  const OpenTaskbarSettings();
  @override
  String get id => 'licorice_flexbar.taskbar_settings';
  @override
  String get provider => 'Flex Bar for Denial';
  @override
  String label(BuildContext context) => 'Open Taskbar settings';
  @override
  String description(BuildContext context) =>
      'Change the Taskbar, or add one when there is none.';
  @override
  void invoke(ShellActionContext context) => barPopup.open(
    BarPopup(
      kind: BarPopupKind.customize,
      monitorId: context.monitorId,
      bar: barPopup.edited,
      item: taskbarPage,
    ),
  );
}

@Provides(ShellSettingsPage)
class FlexBarSettings implements ShellSettingsPage {
  const FlexBarSettings();
  @override
  String get id => 'licorice_flexbar.page';
  @override
  String title(BuildContext context) => 'Flex Bar for Denial';
  @override
  List<SettingsRow> rows(BuildContext context) => [
    SettingsRow(
      styleOption,
      label: 'Style',
      choices: {for (final v in BarStyle.values) v.name: v.label},
    ),
    SettingsRow(
      backgroundOption,
      label: 'Background',
      description:
          'System uses the opacity of Denial. Content only shows the icons '
          'and the text without a background.',
      choices: {for (final v in BarBackground.values) v.name: v.label},
    ),
    const SettingsRow(
      opacityOption,
      label: 'Background opacity',
      description: 'For the Custom background.',
    ),
    SettingsRow(
      inkOption,
      label: 'Text and icons',
      description:
          'For Content only. Automatic follows the wallpaper behind the bar.',
      choices: {for (final v in BarInk.values) v.name: v.label},
    ),
    const SettingsRow(groupsOption, label: 'Group backgrounds'),
    SettingsRow(
      itemShapeOption,
      label: 'Item shape',
      description: 'System follows the roundness of Denial.',
      choices: {for (final v in CornerShape.ofItems) v.name: v.label},
    ),
    const SettingsRow(
      itemRadiusOption,
      label: 'Item roundness',
      description: 'For the Rounded item shape.',
    ),
    SettingsRow(
      barShapeOption,
      label: 'Bar shape',
      description:
          'On an attached bar, this is the curve where the bar meets the '
          'desktop.',
      choices: {for (final v in CornerShape.ofBar) v.name: v.label},
    ),
    const SettingsRow(
      barRadiusOption,
      label: 'Bar roundness',
      description: 'For the Rounded bar shape.',
    ),
    const SettingsRow(
      seeThroughOption,
      label: 'See-through popups',
      description:
          'Popups and Task Manager match the bar. Turn off for solid '
          'backgrounds.',
    ),
    const SettingsRow(separatorsOption, label: 'Separators'),
    const SettingsRow(contentSizeOption, label: 'Content size'),
    const SettingsRow(
      layoutOption,
      label: 'Items',
      description:
          'The items as text, to copy or restore. Empty shows the default '
          'ones, also after you removed all of them. To choose items one by '
          'one, right-click the bar or use the shortcuts "Open bar settings" '
          'and "Open Taskbar settings".',
    ),
  ];
}

/// The round corners of the desktop beside an attached bar. They are only
/// paint: they take no input and no room.
abstract class FlexBarCornersBase implements ShellSurface {
  const FlexBarCornersBase(this.number);
  final int number;
  @override
  String get id => _idOf('corners', number);
  @override
  ShellSurfaceLayer get layer => ShellSurfaceLayer.desktopControls;
  @override
  ShellSurfacePlacement? place(ShellSurfaceEnvironment environment) =>
      switch (barBounds(environment, number)) {
        final bounds? => ShellSurfacePlacement(
          bounds: _beside(bounds, _barIn(environment).side),
          visible: barVisible(environment),
        ),
        null => null,
      };

  BarPlace _barIn(ShellSurfaceEnvironment environment) =>
      barsAt(environment).values.firstWhere((bar) => bar.number == number);

  /// It starts on the bar, to also cover the line between the two.
  static Rect _beside(Rect bar, PanelEdge side) {
    const lap = BarCorners.lap;
    return switch (side) {
      PanelEdge.top || PanelEdge.hidden => Rect.fromLTRB(
        bar.left,
        bar.bottom - lap,
        bar.right,
        bar.bottom + _room,
      ),
      PanelEdge.bottom => Rect.fromLTRB(
        bar.left,
        bar.top - _room,
        bar.right,
        bar.top + lap,
      ),
      PanelEdge.left => Rect.fromLTRB(
        bar.right - lap,
        bar.top,
        bar.right + _room,
        bar.bottom,
      ),
      PanelEdge.right => Rect.fromLTRB(
        bar.left - _room,
        bar.top,
        bar.left + lap,
        bar.bottom,
      ),
    };
  }

  /// As large as the corner can be.
  static const _room = BarSpace.mostHug + 2;

  @override
  Widget build(BuildContext context, {required ShellSurfaceContext surface}) =>
      _Surroundings(
        surface: surface,
        builder: (context, environment) {
          if (barBounds(environment, number) == null) {
            return const SizedBox.shrink();
          }
          final bar = _barIn(environment);
          return IgnorePointer(
            child: OfBar(
              number,
              child: BarSlide(
                number: number,
                side: bar.side,
                thickness: bar.thickness,
                visible: barVisible(environment),
                child: BarCorners(
                  monitorId: environment.output.monitorId,
                  side: bar.side,
                  thickness: bar.thickness,
                  bars: barsAt(environment),
                ),
              ),
            ),
          );
        },
      );
}

@Provides(ShellSurface)
class FlexBarCorners extends FlexBarCornersBase {
  const FlexBarCorners() : super(0);
}

@Provides(ShellSurface)
class FlexBarCorners2 extends FlexBarCornersBase {
  const FlexBarCorners2() : super(1);
}

@Provides(ShellSurface)
class FlexBarCorners3 extends FlexBarCornersBase {
  const FlexBarCorners3() : super(2);
}

@Provides(ShellSurface)
class FlexBarCorners4 extends FlexBarCornersBase {
  const FlexBarCorners4() : super(3);
}

/// Builds again when the monitor or the settings change.
class _Surroundings extends StatefulWidget {
  const _Surroundings({
    required this.surface,
    required this.builder,
    this.onChange,
  });
  final ShellSurfaceContext surface;
  final Widget Function(BuildContext, ShellSurfaceEnvironment) builder;
  final void Function(ShellSurfaceEnvironment old, ShellSurfaceEnvironment now)?
  onChange;

  @override
  State<_Surroundings> createState() => _SurroundingsState();
}

class _SurroundingsState extends State<_Surroundings> {
  late ShellSurfaceEnvironment _environment = widget.surface.environment;
  late final StreamSubscription<ShellSurfaceEnvironment> _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.surface.events.listen((now) {
      if (!mounted) return;
      widget.onChange?.call(_environment, now);
      setState(() => _environment = now);
    });
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _environment);
}
