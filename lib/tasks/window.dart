// SPDX-License-Identifier: GPL-3.0-only
/// The window of the Task Manager: its place, its frame, its pages and what
/// opens inside of it. SPEC 23.1 and 23.7.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/effects.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../modules/button.dart' show motion;
import '../neighbors.dart';
import '../popups/parts.dart';
import '../smooth.dart';
import 'buddy.dart';
import 'columns.dart';
import 'confirm.dart';
import 'ending.dart';
import 'feed.dart';
import 'history_page.dart';
import 'manager.dart';
import 'model.dart';
import 'overview.dart';
import 'page.dart';
import 'picks.dart';
import 'place.dart';
import 'rows.dart';
import 'worker.dart';

/// Shows the manager when it is open on this monitor. Closed, it is nothing.
class TaskManagerLayer extends StatefulWidget {
  const TaskManagerLayer({
    super.key,
    required this.services,
    required this.monitorId,
    required this.monitorName,
    required this.isMain,
    required this.taken,
  });
  final ShellServices services;
  final int monitorId;
  final String monitorName;
  final bool isMain;

  /// What the bars take from the sides of the monitor.
  final EdgeInsets taken;

  @override
  State<TaskManagerLayer> createState() => _TaskManagerLayerState();
}

class _TaskManagerLayerState extends State<TaskManagerLayer>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this);
  bool _open = false, _there = false;

  bool get _mine =>
      taskManager.isOpen &&
      (taskManager.monitorId == widget.monitorId ||
          taskManager.monitorId == null && widget.isMain);

  @override
  void initState() {
    super.initState();
    taskManager.addListener(_follow);
    _open = _there = _mine;
    if (_open) _progress.value = 1;
  }

  @override
  void dispose() {
    taskManager.removeListener(_follow);
    _progress.dispose();
    super.dispose();
  }

  void _follow() {
    if (!mounted || _mine == _open) return;
    setState(() => _open = _mine);
    if (_open) {
      setState(() => _there = true);
      unawaited(
        _progress.animateTo(
          1,
          duration: motion(context, 200),
          curve: Motion.md3EmphasizedDecelerate,
        ),
      );
    } else {
      _progress
          .animateBack(
            0,
            duration: motion(context, 140),
            curve: Motion.md3EmphasizedAccelerate,
          )
          .whenCompleteOrCancel(() {
            if (mounted && !_open) setState(() => _there = false);
          });
    }
  }

  @override
  Widget build(BuildContext context) => !_there
      ? const SizedBox.shrink()
      : ShellServicesScope(
          services: widget.services,
          child: IgnorePointer(
            ignoring: !_open,
            child: LayoutBuilder(
              builder: (context, constraints) => TaskWindow(
                open: _open,
                progress: _progress,
                monitorName: widget.monitorName,
                room: roomFor(
                  widget.taken.deflateRect(Offset.zero & constraints.biggest),
                ),
              ),
            ),
          ),
        );
}

class TaskWindow extends ConsumerStatefulWidget {
  const TaskWindow({
    super.key,
    required this.open,
    required this.progress,
    required this.monitorName,
    required this.room,
  });
  final bool open;
  final Animation<double> progress;
  final String monitorName;

  /// Where the window can be.
  final Rect room;

  @override
  ConsumerState<TaskWindow> createState() => TaskWindowState();
}

/// Something that opens inside of the window, below [at].
class _Menu {
  const _Menu(this.at, this.width, this.builder);
  final Rect at;
  final double width;
  final WidgetBuilder builder;
}

class TaskWindowState extends ConsumerState<TaskWindow> {
  final _box = GlobalKey();
  late final _place = ValueNotifier(_saved());
  late TaskPage page =
      taskManager.start ?? TaskPage.of(pageOption.read(_settings));
  late final TaskFeed feed;
  late final Ending ending;
  final appPicks = Picks(), processPicks = Picks();
  final search = TextEditingController();
  final searchFocus = FocusNode(debugLabel: 'Task Manager search');
  final listFocus = FocusNode(debugLabel: 'Task Manager list');
  final _pageFocus = FocusNode(debugLabel: 'Task Manager page');
  final _scope = FocusScopeNode(debugLabel: 'Task Manager');
  FocusNode? _before;
  _Menu? _menu;
  EndRequest? _asked;
  Whose whose = Whose.own;
  bool details = false;

  /// The size of the window, and what is right of the sidebar.
  Size size = windowSize;
  double area = 800;

  /// Too narrow for texts in the buttons, and for the less important columns.
  bool get tight => size.width < 860;
  bool get slim => size.width < 760;

  /// Whether the details take the whole page.
  bool get cover => details && page == TaskPage.apps && tight;
  final Set<Object> closedRows = {};
  AppIndex? _apps;
  ProviderSubscription<List<GpuLoad>>? _cards;
  ProviderSubscription<LoadSeries>? _heat;

  ShellSettings get _settings => ref.read(shellSettingsProvider);
  Picks get picks => page == TaskPage.processes ? processPicks : appPicks;

  Rect _saved() => placeWindow(
    readPlaces(placeOption.read(_settings))[widget.monitorName],
    widget.room,
  );

  @override
  void initState() {
    super.initState();
    feed = TaskFeed(
      start: ref.read(processSourceProvider),
      apps: () => _apps!,
      cards: () => cards,
    )..addListener(_tick);
    ending = Ending(ref.read(processSourceProvider), onDone: feed.again);
    taskManager.addListener(_follow);
    HardwareKeyboard.instance.addHandler(_escape);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusPage();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = ShellServicesScope.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    _cards ??= container.listen(services.gpus, (_, _) {});
    _heat ??= container.listen(services.cpu, (_, _) {});
    // Hidden, for example while the screen is locked.
    feed.pause(paused: !TickerMode.valuesOf(context).enabled);
  }

  @override
  void didUpdateWidget(TaskWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A bar that comes moves the window only as far as it must, and gives the
    // place back when it goes.
    if (oldWidget.room != widget.room) _place.value = _saved();
    if (oldWidget.open && !widget.open) {
      _menu = null;
      _asked = null;
    }
  }

  @override
  void dispose() {
    taskManager.removeListener(_follow);
    HardwareKeyboard.instance.removeHandler(_escape);
    _cards?.close();
    _heat?.close();
    ending.dispose();
    feed.dispose();
    for (final it in [_place, appPicks, processPicks, search]) {
      it.dispose();
    }
    for (final node in [searchFocus, listFocus, _pageFocus, _scope]) {
      node.dispose();
    }
    super.dispose();
  }

  void _follow() {
    if (!mounted) return;
    setState(() {});
    if (taskManager.isOpen && taskManager.focused && !_scope.hasFocus) {
      _scope.requestFocus();
      if (_scope.focusedChild == null) _focusPage();
    } else if (!taskManager.focused && _scope.hasFocus) {
      _scope.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
    }
  }

  void _focusPage() => switch (page) {
    TaskPage.apps || TaskPage.processes => searchFocus.requestFocus(),
    _ => _pageFocus.requestFocus(),
  };

  void _tick() {
    if (!mounted) return;
    final alive = {
      for (final row in feed.appList) row.key,
      for (final proc in feed.processes ?? const <Proc>[]) proc.key,
    };
    if (feed.processes != null) {
      appPicks.keep(alive.contains);
      processPicks.keep(alive.contains);
      closedRows.removeWhere((key) => !alive.contains(key));
    }
  }

  // The graphics cards and the heat, as Denial reads them.

  List<CardLoad> get cards => [
    for (final gpu in _cards?.read() ?? const <GpuLoad>[])
      (
        id: gpu.id,
        label: gpu.label,
        load: gpu.series.current,
        temperature: gpu.series.temperatureC,
      ),
  ];
  double? get heat => _heat?.read().temperatureC;

  // The pages.

  void go(TaskPage next) {
    if (next == page) return;
    pageOption.save(ref, next.name);
    setState(() {
      page = next;
      _menu = null;
      search.clear();
    });
  }

  void showDetails({required bool on}) {
    if (page == TaskPage.overview) go(TaskPage.apps);
    setState(() => details = on);
  }

  void show(Whose next) => setState(() => whose = next);

  void change(VoidCallback act) => setState(act);

  // What opens inside.

  /// Opens a menu below the widget of [from], or at [point] of the screen.
  void openMenu(
    BuildContext from, {
    required double width,
    required WidgetBuilder builder,
    Offset? point,
  }) {
    final window = _box.currentContext!.findRenderObject()! as RenderBox;
    final Rect at;
    if (point != null) {
      at = window.globalToLocal(point) & Size.zero;
    } else {
      final box = from.findRenderObject()! as RenderBox;
      at = MatrixUtils.transformRect(
        box.getTransformTo(window),
        Offset.zero & box.size,
      );
    }
    if (_menu == null && _asked == null) {
      _before = FocusManager.instance.primaryFocus;
    }
    setState(() => _menu = _Menu(at, width, builder));
  }

  void _back() {
    final node = _before;
    _before = null;
    if (node?.context != null) node!.requestFocus();
  }

  void closeMenu() {
    if (_menu == null) return;
    setState(() => _menu = null);
    _back();
  }

  /// Asks, or sends at once when nobody wants to be asked.
  void end(Iterable<TaskRow> rows, Signal signal, {EndRequest? request}) {
    final wanted = request ?? EndRequest.of(rows, signal);
    if (wanted == null || wanted.forbidden) return;
    if (!wanted.asks(wanted: askOption.read(_settings))) {
      unawaited(ending.send(wanted));
      return;
    }
    // A menu gives the keyboard back before it goes.
    _before ??= FocusManager.instance.primaryFocus;
    setState(() {
      _menu = null;
      _asked = wanted;
    });
  }

  void _answer({required bool yes, bool never = false}) {
    final request = _asked!;
    setState(() => _asked = null);
    _back();
    if (!yes) return;
    if (never) askOption.save(ref, false);
    unawaited(ending.send(request));
  }

  /// From the inside to the outside. It is asked before the widgets, because
  /// a text field would keep the key.
  bool _escape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        !widget.open ||
        !taskManager.focused ||
        !_scope.hasFocus) {
      return false;
    }
    if (_menu != null) {
      closeMenu();
    } else if (_asked != null) {
      _answer(yes: false);
    } else if (search.text.isNotEmpty) {
      search.clear();
    } else if (cover) {
      setState(() => details = false);
    } else {
      taskManager.close();
    }
    return true;
  }

  // The place.

  void _keepPlace() => placeOption.save(
    ref,
    writePlaces({
      ...readPlaces(placeOption.read(_settings)),
      widget.monitorName: _place.value,
    }),
  );

  Rect? _from;
  Offset _pulled = Offset.zero;

  void _start(DragStartDetails _) {
    _from = _place.value;
    _pulled = Offset.zero;
  }

  void _move(DragUpdateDetails drag) {
    _pulled += drag.delta;
    _place.value = placeWindow(_from!.shift(_pulled), widget.room);
  }

  void _resize(Pull pull, DragUpdateDetails drag) {
    _pulled += drag.delta;
    _place.value = resizeWindow(_from!, pull, _pulled, widget.room);
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final installed = ref.watch(services.applications);
    if (!identical(_apps?.installed, installed)) _apps = AppIndex(installed);
    final gpu =
        page != TaskPage.history &&
        TaskColumns.of(
          ref.watch(
            shellSettingsProvider.select(
              (page == TaskPage.processes
                      ? processColumnsOption
                      : appColumnsOption)
                  .read,
            ),
          ),
        ).shown.contains(TaskColumn.gpu);
    feed.want(
      switch (page) {
        TaskPage.history => Wanted.none,
        TaskPage.processes when whose != Whose.own => Wanted.all,
        _ => Wanted.own,
      },
      overview: page == TaskPage.overview,
      gpu: gpu,
    );
    final focused = taskManager.focused;
    return ShellOutsidePressScope(
      debugLabel: 'Task Manager',
      active: widget.open,
      keyboardPolicy: widget.open && focused
          ? ShellKeyboardPolicy.capture
          : ShellKeyboardPolicy.none,
      onOutsidePress: () => taskManager.focus(on: false),
      child: CustomSingleChildLayout(
        delegate: _AtPlace(_place),
        child: RepaintBoundary(
          child: ShellInputRegion(
            debugLabel: 'Task Manager',
            active: widget.open,
            child: Listener(
              onPointerDown: (_) => taskManager.focus(on: true),
              child: FocusScope(
                node: _scope,
                child: _Frame(
                  key: _box,
                  progress: widget.progress,
                  focused: focused,
                  child: LayoutBuilder(
                    builder: (context, constraints) =>
                        _inside(context, constraints.biggest),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _inside(BuildContext context, Size size) {
    final look = PopupLook.of(context), colors = look.colors;
    final focused = taskManager.focused;
    final wide =
        size.width >= 760 &&
        ref.watch(shellSettingsProvider.select(pageNamesOption.read));
    final menu = _menu, asked = _asked;
    this.size = size;
    area = size.width - (wide ? 184 : 56);
    final body = switch (page) {
      TaskPage.overview => OverviewPage(window: this),
      TaskPage.history => HistoryPage(window: this),
      _ => TablePage(window: this, page: page),
    };
    return Stack(
      children: [
        // While something is asked, the rest waits.
        ExcludeFocus(
          excluding: asked != null || menu != null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Sidebar(window: this, wide: wide, room: size.width >= 760),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: _start,
                      onPanUpdate: _move,
                      onPanEnd: (_) => _keepPlace(),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  page.label,
                                  style: look.head.copyWith(
                                    fontSize: 16,
                                    color: focused ? colors.text : colors.dim,
                                  ),
                                ),
                              ),
                            ),
                            PopupIconButton(
                              Icons.close_rounded,
                              'Close',
                              onTap: taskManager.close,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: AnimatedSwitcher(
                          duration: motion(context, 120),
                          layoutBuilder: (child, old) => Stack(
                            fit: StackFit.expand,
                            children: [...old, ?child],
                          ),
                          child: _Room(
                            key: ValueKey(page),
                            // Graphs become narrower without losing anything. A table does not.
                            least: page == TaskPage.history
                                ? const Size(320, 424)
                                : const Size(540, 424),
                            child: body,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        for (final pull in _pulls)
          _Edge(
            pull: pull,
            onStart: _start,
            onUpdate: (drag) => _resize(pull, drag),
            onEnd: _keepPlace,
          ),
        if (menu != null) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: closeMenu,
              onSecondaryTap: closeMenu,
            ),
          ),
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: _BelowIt(menu.at, menu.width),
              child: MenuBox(key: ObjectKey(menu), child: menu.builder),
            ),
          ),
        ],
        if (asked != null)
          Positioned.fill(
            child: ColoredBox(
              color: Colors.black.withValues(alpha: 0.5),
              child: Center(
                child: ConfirmBox(
                  key: ObjectKey(asked),
                  request: asked,
                  onAnswer: _answer,
                ),
              ),
            ),
          ),
      ],
    );
  }

  static const List<Pull> _pulls = [
    (x: 0, y: -1),
    (x: 0, y: 1),
    (x: -1, y: 0),
    (x: 1, y: 0),
    (x: -1, y: -1),
    (x: 1, y: -1),
    (x: -1, y: 1),
    (x: 1, y: 1),
  ];
}

/// The page. On a screen smaller than the least window it scrolls.
class _Room extends StatelessWidget {
  const _Room({super.key, required this.least, required this.child});
  final Size least;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.biggest;
      if (room.width >= least.width && room.height >= least.height) {
        return child;
      }
      return SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: max(room.width, least.width),
            height: max(room.height, least.height),
            child: child,
          ),
        ),
      );
    },
  );
}

class _AtPlace extends SingleChildLayoutDelegate {
  _AtPlace(this.place) : super(relayout: place);
  final ValueNotifier<Rect> place;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(place.value.size);
  @override
  Offset getPositionForChild(Size size, Size childSize) => place.value.topLeft;
  @override
  bool shouldRelayout(_AtPlace old) => old.place != place;
}

/// Below what it belongs to, or above it, and whole inside of the window.
class _BelowIt extends SingleChildLayoutDelegate {
  const _BelowIt(this.at, this.width);
  final Rect at;
  final double width;
  static const _edge = 8.0;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: min(width, constraints.maxWidth - 2 * _edge),
        maxWidth: min(width, constraints.maxWidth - 2 * _edge),
        maxHeight: max(0, constraints.maxHeight - 2 * _edge),
      );
  @override
  Offset getPositionForChild(Size size, Size child) {
    final below = at.bottom + 4;
    final y = below + child.height <= size.height - _edge
        ? below
        : at.top - 4 - child.height;
    // From the side that has more room.
    final x = at.center.dx > size.width / 2 && at.width > 0
        ? at.right - child.width
        : at.left;
    return Offset(
      x.clamp(_edge, max(_edge, size.width - _edge - child.width)),
      y.clamp(_edge, max(_edge, size.height - _edge - child.height)),
    );
  }

  @override
  bool shouldRelayout(_BelowIt old) => old.at != at || old.width != width;
}

class _Edge extends StatelessWidget {
  const _Edge({
    required this.pull,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });
  final Pull pull;
  final GestureDragStartCallback onStart;
  final GestureDragUpdateCallback onUpdate;
  final VoidCallback onEnd;
  static const _width = 8.0;

  @override
  Widget build(BuildContext context) {
    final (:x, :y) = pull;
    return Positioned(
      left: x <= 0 ? 0 : null,
      right: x >= 0 ? 0 : null,
      top: y <= 0 ? 0 : null,
      bottom: y >= 0 ? 0 : null,
      width: x == 0 ? null : _width,
      height: y == 0 ? null : _width,
      child: MouseRegion(
        cursor: x == 0
            ? SystemMouseCursors.resizeUpDown
            : y == 0
            ? SystemMouseCursors.resizeLeftRight
            : x == y
            ? SystemMouseCursors.resizeUpLeftDownRight
            : SystemMouseCursors.resizeUpRightDownLeft,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: onStart,
          onPanUpdate: onUpdate,
          onPanEnd: (_) => onEnd(),
        ),
      ),
    );
  }
}

/// The background and the line around it. They are as the popups of the first
/// bar.
class _Frame extends ConsumerWidget {
  const _Frame({
    super.key,
    required this.progress,
    required this.focused,
    required this.child,
  });
  final Animation<double> progress;
  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    final radius = BorderRadius.circular(look.theme.outerRadius(19));
    final alpha = ref.watch(
      shellSettingsProvider.select(
        (s) => popupOpacity(settingsOfFirstBar(s), look.theme),
      ),
    );
    return FadeTransition(
      opacity: progress,
      child: ScaleTransition(
        scale: progress.drive(Tween(begin: 0.96, end: 1)),
        // The pages stay the same ones when only their background changes.
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (alpha < 1 && look.theme.backdropBlurEnabled)
              ShellBackdropBlur(
                key: const ValueKey('behind'),
                blur: true,
                borderRadius: radius,
                child: const SizedBox.expand(),
              ),
            DecoratedBox(
              key: const ValueKey('window'),
              decoration: SmoothBox(
                borderRadius: radius,
                color: colors.surface.withValues(alpha: alpha),
              ),
              position: DecorationPosition.background,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: SmoothBox(
                  borderRadius: radius,
                  border: Border.all(
                    color: focused
                        ? colors.ink.withValues(alpha: 0.6)
                        : colors.line,
                    width: focused ? 1.5 : 1,
                  ),
                ),
                child: SmoothClip(
                  radius: radius,
                  child: Material(
                    type: MaterialType.transparency,
                    child: DefaultTextStyle(style: look.body, child: child),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.window,
    required this.wide,
    required this.room,
  });
  final TaskWindowState window;

  /// With names, and whether there is room for them.
  final bool wide, room;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    final focused = taskManager.focused;
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          right: BorderSide(color: colors.line, width: pixel),
        ),
      ),
      child: SizedBox(
        width: wide ? 184 : 56,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: window._start,
                onPanUpdate: window._move,
                onPanEnd: (_) => window._keepPlace(),
                child: SizedBox(
                  height: 40,
                  child: Row(
                    children: [
                      SizedBox(width: wide ? 12 : 10),
                      BuddyIcon(
                        size: 20,
                        color: focused ? colors.ink : colors.dim,
                      ),
                      if (wide) ...[
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Task Manager',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: look.title.copyWith(
                              color: focused ? colors.text : colors.dim,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              for (final page in TaskPage.values)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Chosen(
                    on: page == window.page,
                    child: _tip(
                      page.label,
                      Press(
                        onTap: () => window.go(page),
                        label: page.label,
                        selected: page == window.page,
                        color: page == window.page ? colors.tint : null,
                        focusNode: page == window.page
                            ? window._pageFocus
                            : null,
                        child: SizedBox(
                          height: 40,
                          child: Row(
                            children: [
                              SizedBox(width: wide ? 12 : 10),
                              Icon(
                                page.icon,
                                size: 20,
                                color: page == window.page
                                    ? colors.ink
                                    : colors.text,
                              ),
                              if (wide) ...[
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    page.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: look.body,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              if (room)
                Align(
                  alignment: Alignment.centerLeft,
                  child: PopupIconButton(
                    wide ? Icons.menu_open_rounded : Icons.menu_rounded,
                    wide ? 'Hide the names' : 'Show the names',
                    onTap: () => pageNamesOption.save(ref, !wide),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tip(String text, Widget child) => wide
      ? child
      : Tooltip(
          message: text,
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 500),
          child: child,
        );
}

/// A small line in the accent beside what is chosen. The color behind it is
/// too weak alone in a light theme.
class Chosen extends StatelessWidget {
  const Chosen({super.key, required this.on, required this.child});
  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      if (on)
        Positioned(
          left: 3,
          top: 0,
          bottom: 0,
          child: Center(
            child: DecoratedBox(
              decoration: SmoothBox(
                color: PopupLook.of(context).colors.ink,
                borderRadius: BorderRadius.circular(1.5),
              ),
              child: const SizedBox(width: 3, height: 18),
            ),
          ),
        ),
    ],
  );
}
