// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math';

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../colors.dart';
import '../fit.dart';
import '../layout_model.dart';
import '../look.dart';
import '../options.dart';
import '../space.dart';
import '../state/views.dart';
import 'button.dart';
import 'module.dart';

/// What shows for each desktop. Its shape is a choice of its own.
enum DesktopLook {
  numbers('Numbers'),
  outlined('Outlined numbers'),
  marks('Marks'),
  apps('App icons');

  const DesktopLook(this.label);
  final String label;

  static const option = ItemChoice('look', 'Show', {
    'numbers': 'Numbers',
    'outlined': 'Outlined numbers',
    'marks': 'Marks',
    'apps': 'App icons',
  });
  static DesktopLook of(BarEntry entry) => values.byName(option.of(entry));
}

/// The shape of the desktops.
const desktopShape = ItemChoice('shape', 'Desktop shape', {
  'system': 'System',
  'pill': 'Pill',
  'circle': 'Circle',
  'square': 'Square',
  'soft': 'Rounded square',
  'rounded': 'Rounded',
});
const desktopRadius = ItemLevel(
  'radius',
  'Roundness',
  initial: 8,
  min: 0,
  max: 12,
  unit: ' px',
);
Corners desktopCorners(BarEntry entry) => (
  shape: CornerShape.values.byName(desktopShape.of(entry)),
  radius: desktopRadius.of(entry),
);

/// The corners of a desktop that is [across] high. A small one has smaller
/// corners, so that it keeps its shape.
double cornerOf(
  DesktopLook look,
  Corners corners,
  double across,
  ShellThemeData theme, [
  double unit = 1,
]) => min(across / 2, switch (corners.shape) {
  CornerShape.system =>
    look == DesktopLook.outlined ? across / 2 : theme.scaledRadius(12),
  CornerShape.pill || CornerShape.circle => across / 2,
  CornerShape.square => 0,
  CornerShape.soft => min(6 * unit, across * 0.28),
  CornerShape.rounded => corners.radius * across / 24,
});

/// How high a mark is. Corners need one pixel more to be seen.
double markOf(Corners corners) => switch (corners.shape) {
  CornerShape.square || CornerShape.soft || CornerShape.rounded => 9,
  _ => 8,
};

const _hideEmpty = BarPart(
  'hideEmpty',
  'Hide empty desktops',
  initial: false,
  content: false,
);

/// The desktops that show, in order.
List<int> _shownOf(WorkspaceStatus status, BarEntry entry) => [
  for (var i = 1; i <= status.count; i++)
    if (!_hideEmpty.of(entry) ||
        i == status.active ||
        status.occupied.contains(i))
      i,
];

/// The room of one desktop along the bar, of the one in use, and between two.
/// [high] is how high a desktop is, and [low] one that is not in use when that
/// one is smaller.
typedef _Cells = ({
  double cell,
  double active,
  double between,
  double pad,
  double high,
  double low,
});

_Cells _cells(BarSpace space, DesktopLook look, Corners corners) {
  double size(double value) => space.snap(value * space.unit);
  final small = space.small, circle = corners.shape == CornerShape.circle;
  if (look == DesktopLook.marks) {
    final mark = markOf(corners);
    return (
      cell: size(small ? 14 : 18),
      active: size((circle ? 14 : 24) + (small ? 6 : 10)),
      between: 0,
      pad: size(4),
      high: size(circle ? 14 : mark),
      low: size(mark),
    );
  }
  final outlined = look == DesktopLook.outlined;
  final high = min(size(small ? 20 : 24), space.item);
  final low = space.snap(high - 4 * space.unit);
  final long = outlined ? corners.shape == CornerShape.pill : !circle;
  // Square desktops in a very round item need more room at its ends.
  final pad = space.itemEnd(
    outlined ? 3 : (space.horizontal ? 4 : 5),
    high,
    cornerOf(look, corners, high, space.theme, space.unit),
  );
  return (
    cell: high,
    active: long ? space.snap(high * 1.6) : high,
    between: small ? 1 : 2,
    pad: pad,
    high: high,
    low: outlined || circle ? low : high,
  );
}

class WorkspacesModule extends BarModule {
  const WorkspacesModule()
    : super(
        'workspaces',
        'Desktops',
        Icons.grid_view_rounded,
        leave: lastToLeave + 2,
      );

  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) {
    final entry = ref.watch(
      barLayoutProvider.select((layout) => layout.entry(id)),
    );
    return [
      DesktopLook.option,
      desktopShape,
      if (entry != null && desktopCorners(entry).shape == CornerShape.rounded)
        desktopRadius,
      _hideEmpty,
    ];
  }

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    if (!ref.watch(scope.services.workspacesEnabled)) return const [0];
    final count = ref.watch(
      scope.services
          .workspace(scope.monitorId)
          .select((s) => _shownOf(s, entry).length),
    );
    if (count < 1) return const [0];
    final c = _cells(scope.space, DesktopLook.of(entry), desktopCorners(entry));
    return [2 * c.pad + (count - 1) * (c.cell + c.between) + c.active];
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) => _Workspaces(scope: scope, entry: entry);
}

class _Workspaces extends ConsumerStatefulWidget {
  const _Workspaces({required this.scope, required this.entry});
  final BarScope scope;
  final BarEntry entry;
  @override
  ConsumerState<_Workspaces> createState() => _WorkspacesState();
}

class _WorkspacesState extends ConsumerState<_Workspaces> {
  void _switch(int workspace) => widget.scope.services.switchWorkspace(
    monitorId: widget.scope.monitorId,
    workspaceId: workspace,
  );

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, space = scope.space;
    final status = ref.watch(scope.services.workspace(scope.monitorId));
    final view = WorkspacesView(status: status, strings: scope.strings);
    final look = DesktopLook.of(widget.entry);
    final corners = desktopCorners(widget.entry);
    final sizes = _cells(space, look, corners);
    final shown = _shownOf(status, widget.entry);
    // The app of each desktop, as one text because a list never equals
    // another one.
    final apps = look != DesktopLook.apps
        ? const <int, String>{}
        : _appsIn(
            ref.watch(
              shellControllerProvider.select(
                (state) => _appsOf(state, scope.monitorId),
              ),
            ),
          );
    return ShellInputRegion(
      debugLabel: 'Flex bar desktops',
      child: StepArea(
        onePerSwipe: true,
        onStep: (step) {
          final now = ref.read(scope.services.workspace(scope.monitorId));
          // Up is the one before. There is no step past the last one.
          final next = (now.active - step).clamp(1, now.count);
          if (next != now.active) _switch(next);
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: space.around,
                child: ItemFrame(
                  space: space,
                  group: true,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Center(
              child: Flex(
                // Another look starts at its own sizes. Sliding from the
                // ones before would not fit the room it has now.
                key: ValueKey((look, sizes)),
                direction: space.horizontal ? Axis.horizontal : Axis.vertical,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final i in shown) ...[
                    if (i != shown.first)
                      SizedBox.square(dimension: sizes.between),
                    _Desktop(
                      key: ValueKey(i),
                      scope: scope,
                      look: look,
                      corners: corners,
                      sizes: sizes,
                      number: i,
                      active: i == status.active,
                      occupied: status.occupied.contains(i),
                      app: apps[i],
                      label: view.label(i),
                      onTap: () => _switch(i),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The app with the largest window of each desktop.
String _appsOf(ShellState state, int monitorId) {
  final best = <int, (double, String)>{};
  for (final window in state.openAppWindows) {
    if (window.monitorId != monitorId || window.appId.isEmpty) continue;
    final area = window.geometryWidth * window.geometryHeight;
    if (area > (best[window.workspaceId]?.$1 ?? -1)) {
      best[window.workspaceId] = (area, window.appId);
    }
  }
  return [
    for (final MapEntry(:key, :value) in best.entries) '$key\t${value.$2}',
  ].join('\n');
}

Map<int, String> _appsIn(String text) => {
  for (final line in text.split('\n'))
    if (line.split('\t') case [final id, final app]) int.parse(id): app,
};

class _Desktop extends StatefulWidget {
  const _Desktop({
    super.key,
    required this.scope,
    required this.look,
    required this.corners,
    required this.sizes,
    required this.number,
    required this.active,
    required this.occupied,
    required this.app,
    required this.label,
    required this.onTap,
  });
  final BarScope scope;
  final DesktopLook look;
  final Corners corners;
  final _Cells sizes;
  final int number;
  final bool active, occupied;
  final String? app;
  final String label;
  final VoidCallback onTap;

  @override
  State<_Desktop> createState() => _DesktopState();
}

class _DesktopState extends State<_Desktop> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final space = widget.scope.space;
    final along = widget.active ? widget.sizes.active : widget.sizes.cell;
    return Semantics(
      button: true,
      selected: widget.active,
      label: widget.label,
      child: BarTipArea(
        scope: widget.scope,
        text: widget.label,
        focused: _focused,
        child: FocusableActionDetector(
          mouseCursor: widget.scope.services.linkCursor,
          onShowFocusHighlight: (value) => setState(() => _focused = value),
          onShowHoverHighlight: (value) => setState(() => _hovered = value),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => widget.onTap(),
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: motion(context, 200),
              curve: Motion.standard,
              width: space.horizontal ? along : space.thickness,
              height: space.horizontal ? space.thickness : along,
              child: ExcludeSemantics(
                child: Padding(
                  padding: space.around,
                  child: Center(
                    child: _Mark(
                      space: space,
                      look: widget.look,
                      corners: widget.corners,
                      sizes: widget.sizes,
                      number: widget.number,
                      active: widget.active,
                      occupied: widget.occupied,
                      hovered: _hovered,
                      focused: _focused,
                      app: switch (widget.app) {
                        final app? =>
                          widget.scope.services.buildApplicationIcon(
                            context,
                            app,
                          ),
                        null => null,
                      },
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

/// One desktop, as it looks. It has no action, so Customize bar can show it.
class _Mark extends StatelessWidget {
  const _Mark({
    required this.space,
    required this.look,
    required this.corners,
    required this.sizes,
    required this.number,
    required this.active,
    required this.occupied,
    this.hovered = false,
    this.focused = false,
    this.app,
  });
  final BarSpace space;
  final DesktopLook look;
  final Corners corners;
  final _Cells sizes;
  final int number;
  final bool active, occupied, hovered, focused;

  /// The icon of its app.
  final Widget? app;

  /// A box of [along] by [across] the bar.
  Widget _box(
    BuildContext context,
    double along,
    double across, {
    required double radius,
    Color? color,
    Color? ring,
    Widget? child,
  }) {
    return AnimatedContainer(
      duration: motion(context, 200),
      curve: Motion.standard,
      width: space.horizontal ? along : across,
      height: space.horizontal ? across : along,
      child: color == null && ring == null
          ? Center(child: child)
          : BarShape(
              space,
              radius: radius,
              color: color,
              ring: ring,
              child: child == null ? null : Center(child: child),
            ),
    );
  }

  Widget _number(double most, {required bool bold, Color? color, bool? edge}) {
    var size = most;
    if (number > 9 && sizes.low < 20) size = min(size, 10);
    return BarText(
      '$number',
      space,
      space.text(
        size,
        weight: bold ? FontWeight.w700 : FontWeight.w400,
        color: color ?? (bold ? space.colors.text : space.colors.dim),
      ),
      edge: edge ?? true,
    );
  }

  Widget _app(Widget app, double size) =>
      SizedBox.square(dimension: space.snap(size), child: app);

  @override
  Widget build(BuildContext context) {
    final colors = space.colors;
    final small = space.small, cell = sizes.cell;
    double size(double value) => space.snap(value * space.unit);
    double round(double across) =>
        cornerOf(look, corners, across, space.theme, space.unit);
    final circle = corners.shape == CornerShape.circle;
    final ring = focused ? colors.ink : null;
    // What a full shape of an occupied desktop is filled with.
    final full = Color.alphaBlend(
      colors.text.withValues(alpha: hovered ? 0.30 : 0.22),
      colors.surface,
    );

    switch (look) {
      case DesktopLook.marks:
        final n = active ? sizes.high : sizes.low;
        return _box(
          context,
          active && !circle ? size(24) : n,
          n,
          radius: round(n),
          color: active
              ? (colors.bare ? colors.text : colors.mark)
              : occupied || hovered
              ? colors.text
              : null,
          // An empty one is an outline, so that color is not the only sign.
          ring: active || occupied || hovered ? ring : ring ?? colors.dim,
        );
      case DesktopLook.outlined:
        final n = active ? sizes.high : sizes.low;
        final fill = active
            ? (colors.bare ? colors.text : colors.mark)
            : occupied
            ? (colors.bare ? colors.text : full)
            : null;
        return _box(
          context,
          active ? sizes.active : n,
          n,
          radius: round(n),
          color: fill,
          ring:
              ring ??
              (fill != null ? null : (hovered ? colors.text : colors.dim)),
          child: _number(
            small ? 10 : 11,
            bold: active || occupied,
            color: colors.bare && fill != null
                ? (colors.text == lightInk ? darkInk : lightInk)
                : active
                ? colors.onMark
                : null,
            edge: fill == null,
          ),
        );
      case DesktopLook.numbers || DesktopLook.apps when colors.bare:
        final app = this.app;
        final across = min(cell, space.item);
        final line = active
            ? Size(size(14), 3)
            : occupied
            ? const Size(4, 4)
            : null;
        return _box(
          context,
          active ? sizes.active : cell,
          space.item,
          radius: round(across),
          ring: ring,
          child: Stack(
            alignment: Alignment.center,
            children: [
              app != null
                  ? _app(app, cell * 0.66)
                  : _number(
                      active ? (small ? 13 : 15) : (small ? 11 : 13),
                      bold: active || occupied,
                      color: colors.text,
                    ),
              if (line != null)
                Align(
                  alignment: innerEdge(space),
                  child: SizedBox(
                    width: space.horizontal ? line.width : line.height,
                    height: space.horizontal ? line.height : line.width,
                    child: BarShape(
                      space,
                      radius: line.height / 2,
                      color: colors.text,
                    ),
                  ),
                ),
            ],
          ),
        );
      case DesktopLook.numbers || DesktopLook.apps:
        final app = this.app;
        final across = active ? sizes.high : sizes.low;
        return _box(
          context,
          active ? sizes.active : across,
          across,
          radius: round(across),
          color: active
              ? colors.mark
              : hovered
              ? colors.hover
              : occupied
              ? colors.text.withValues(alpha: 0.12)
              : null,
          ring: ring,
          child: app != null
              ? _app(app, cell * 0.66)
              : _number(
                  small ? 11 : 13,
                  bold: active || occupied,
                  color: active ? colors.onMark : null,
                ),
        );
    }
  }
}

/// An occupied, the current and an empty desktop, in the measures of [space].
class DesktopsSample extends StatelessWidget {
  const DesktopsSample(this.space, this.entry, {super.key});
  final BarSpace space;
  final BarEntry entry;

  @override
  Widget build(BuildContext context) {
    final look = DesktopLook.of(entry), corners = desktopCorners(entry);
    final sizes = _cells(space, look, corners);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: sizes.pad),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 3; i++) ...[
            if (i > 1) SizedBox(width: sizes.between),
            SizedBox(
              width: i == 2 ? sizes.active : sizes.cell,
              child: Center(
                child: _Mark(
                  space: space,
                  look: look,
                  corners: corners,
                  sizes: sizes,
                  number: i,
                  active: i == 2,
                  occupied: i == 1,
                  app: look == DesktopLook.apps && i < 3
                      ? FittedBox(
                          child: Icon(
                            Icons.web_asset_rounded,
                            color: i == 2 && !space.colors.bare
                                ? space.colors.onMark
                                : space.colors.text,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
