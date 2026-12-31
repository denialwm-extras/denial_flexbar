// SPDX-License-Identifier: GPL-3.0-only
/// The screen that changes the whole bar.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../colors.dart';
import '../layout_model.dart';
import '../modules/items.dart';
import '../neighbors.dart';
import '../options.dart';
import '../smooth.dart';
import '../state/bar_setup.dart';
import '../state/bars.dart';
import '../state/history.dart';
import '../state/popup.dart';
import '../state/updates.dart';
import '../taskbar_mark.dart';
import 'customize_bars.dart';
import 'menu_cards.dart' show itemsOff;
import 'options_card.dart';
import 'panel_page.dart';
import 'parts.dart';
import 'shapes.dart';

/// Whether an item has a card in one of the columns.
bool onBar(BarEntry entry) => entry.enabled && barModule(entry.id) != null;

/// The desktops above [count] that have windows, in order.
List<int> desktopsLost(Iterable<int> occupied, int count) =>
    occupied.where((desktop) => desktop > count).toSet().toList()..sort();

String lostWarning(List<int> lost, int count) => switch (lost) {
  [final one] => 'Windows on desktop $one will move to desktop $count.',
  _ =>
    'Windows on desktops ${lost.take(lost.length - 1).join(', ')} and '
        '${lost.last} will move to desktop $count.',
};

/// A small card over the screen: the menu or the options of an item, or the
/// monitors.
typedef _Over = ({Rect anchor, double width, String? item, Widget child});

/// Everything below the row of the bars is for the one that is chosen.
class CustomizePanel extends ConsumerStatefulWidget {
  const CustomizePanel({super.key});
  @override
  ConsumerState<CustomizePanel> createState() => _CustomizePanelState();
}

class _CustomizePanelState extends ConsumerState<CustomizePanel> {
  /// It stays when the bar is removed, so that Undo comes back to it.
  late int _bar = ref.read(barNumberProvider);
  bool _adding = false;

  @override
  void initState() {
    super.initState();
    if (barPopup.popup?.item != taskbarPage) return;
    final settings = ref.read(shellSettingsProvider);
    final bar = readBars(settings)
        .where((bar) => isTaskbar(settings, bar))
        .firstOrNull;
    if (bar != null) {
      _bar = bar.number;
    } else {
      // Adding begins with a Taskbar when there is none.
      _adding = noRoomForBar(settings, ref.read(displayLayoutProvider)) == null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bars = readBars(ref.watch(shellSettingsProvider));
    final bar = bars.any((bar) => bar.number == _bar)
        ? _bar
        : bars.firstOrNull?.number ?? 0;
    barPopup.edited = bar;
    return OfBar(
      bar,
      child: _Panel(
        bar: bar,
        adding: _adding,
        onChoose: (number) => setState(() {
          _bar = number;
          _adding = false;
        }),
        onAdd: (adding) => setState(() => _adding = adding),
      ),
    );
  }
}

class _Panel extends ConsumerStatefulWidget {
  const _Panel({
    required this.bar,
    required this.adding,
    required this.onChoose,
    required this.onAdd,
  });
  final int bar;
  final bool adding;
  final ValueChanged<int> onChoose;
  final ValueChanged<bool> onAdd;
  @override
  ConsumerState<_Panel> createState() => _PanelState();
}

class _PanelState extends ConsumerState<_Panel> {
  final _row = GlobalKey<BarsRowState>();
  final _panel = GlobalKey(), _left = ScrollController();
  final _right = ScrollController();
  final _nodes = <String, FocusNode>{}, _cards = <String, GlobalKey>{};
  _Over? _over;
  FocusNode? _before;

  /// The page of the Media panel is in the place of the items.
  late bool _mediaPanel = barPopup.popup?.item == 'panel';

  FocusNode _node(String id) => _nodes[id] ??= FocusNode(debugLabel: id);
  GlobalKey _card(String id) => _cards[id] ??= GlobalKey(debugLabel: id);

  @override
  void dispose() {
    for (final node in _nodes.values) {
      node.dispose();
    }
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  void _show(BuildContext from, double width, Widget child, {String? item}) {
    final box = from.findRenderObject()! as RenderBox;
    final panel = _panel.currentContext!.findRenderObject()!;
    setState(() {
      _before ??= FocusManager.instance.primaryFocus;
      _over = (
        anchor: box.localToGlobal(Offset.zero, ancestor: panel) & box.size,
        width: width,
        item: item,
        child: child,
      );
    });
  }

  void _hide() {
    final item = _over?.item, before = _before;
    setState(() {
      _over = null;
      _before = null;
    });
    // Back to where it was opened, when that is still here.
    final node = item == null ? before : _nodes[item];
    if (node?.context != null) node!.requestFocus();
  }

  void _options(String id) {
    if (id == 'panel') {
      return setState(() {
        _mediaPanel = true;
        _over = null;
        _before = null;
      });
    }
    final card = _card(id).currentContext;
    if (card == null) return;
    _show(
      card,
      BarPopupKind.options.width,
      Padding(
        padding: const EdgeInsets.all(16),
        child: OptionsCard(id: id, onClose: _hide),
      ),
      item: id,
    );
  }

  void _backToItems() {
    setState(() => _mediaPanel = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_nodes['panel']?.context != null) _nodes['panel']!.requestFocus();
    });
  }

  void _menu(String id, BuildContext from) => _show(
    from,
    220,
    _ItemMenu(id: id, panel: this),
    item: id,
  );

  void _move(String id, BarZone zone, int index) {
    changeLayout(ref, (layout) => layout.moveShown(id, zone, index, onBar));
    _node(id).requestFocus();
  }

  void _remove(String id) {
    final layout = ref.read(barLayoutProvider);
    final shown = layout.entries.where(onBar).map((e) => e.id).toList();
    final at = shown.indexOf(id);
    changeLayout(ref, (layout) => layout.remove(id));
    if (shown.length > 1) {
      _node(shown[at + 1 < shown.length ? at + 1 : at - 1]).requestFocus();
    }
  }

  /// Alt and an arrow move an item inside of its column or to the next one.
  KeyEventResult _keys(String id, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.delete) {
      _remove(id);
      return KeyEventResult.handled;
    }
    if (!HardwareKeyboard.instance.isAltPressed) return KeyEventResult.ignored;
    final layout = ref.read(barLayoutProvider);
    final zone = layout.zoneOf(id);
    if (zone == null) return KeyEventResult.ignored;
    final shown = layout[zone].where(onBar).toList();
    final at = shown.indexWhere((e) => e.id == id);
    if (key == LogicalKeyboardKey.arrowUp) {
      if (at > 0) _move(id, zone, at - 1);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      if (at + 1 < shown.length) _move(id, zone, at + 1);
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final next = zone.index + (key == LogicalKeyboardKey.arrowRight ? 1 : -1);
      if (next >= 0 && next < BarZone.values.length) {
        final other = BarZone.values[next];
        _move(id, other, layout[other].where(onBar).length);
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _choose(int number) {
    widget.onChoose(number);
    _row.currentState?.focus(number);
  }

  void _removeBar() {
    final bars = readBars(ref.read(shellSettingsProvider));
    removeBar(ref, widget.bar);
    _row.currentState?.focus(
      bars.firstWhere((bar) => bar.number != widget.bar).number,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref
            .read(_newsProvider.notifier)
            .say('Bar removed. Undo brings it back as it was.');
      }
    });
  }

  void _cancelAdd() {
    widget.onAdd(false);
    _row.currentState?.focus(widget.bar);
  }

  /// Side by side, or one under the other where there is little room.
  Widget _sides({
    required bool two,
    required Widget? head,
    required Widget left,
    required Widget right,
    Widget? buttons,
  }) {
    if (!two) {
      return _Rolling(
        controller: _left,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [?head, left, const SizedBox(height: 24), right, ?buttons],
        ),
      );
    }
    final roll = Scrollbar(
      controller: _right,
      child: SingleChildScrollView(
        controller: _right,
        padding: const EdgeInsets.only(right: 24),
        child: right,
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 324,
          child: _Rolling(
            controller: _left,
            padding: const EdgeInsets.fromLTRB(24, 0, 10, 0),
            child: left,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: buttons == null
              ? roll
              : Column(
                  children: [
                    Expanded(child: roll),
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 24),
                      child: buttons,
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), over = _over;
    final settings = ref.watch(shellSettingsProvider);
    final now = readBar(settings, widget.bar);
    final taskbar = now != null && isTaskbar(settings, now);
    final row = BarsRow(
      key: _row,
      chosen: widget.bar,
      adding: widget.adding,
      onChoose: widget.onChoose,
      onAdd: () => widget.onAdd(true),
    );
    final body = LayoutBuilder(
      builder: (context, size) {
        final two = size.maxWidth >= 760 && size.maxHeight >= 490;
        // With very little room the bars roll away too.
        final fixed = two || size.maxHeight >= 420;
        final head = fixed
            ? null
            : Padding(padding: const EdgeInsets.only(bottom: 14), child: row);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (fixed)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
                child: row,
              ),
            Expanded(
              child: FadeIn(
                token: (widget.bar, widget.adding, _mediaPanel),
                milliseconds: 100,
                child: widget.adding
                    ? AddBar(
                        from: widget.bar,
                        show: _show,
                        onCancel: _cancelAdd,
                        onAdded: _choose,
                        build: (where, starts, buttons) => _sides(
                          two: two,
                          head: head,
                          left: where,
                          right: starts,
                          buttons: buttons,
                        ),
                      )
                    : _sides(
                        two: two,
                        head: head,
                        left: _LookSide(key: ValueKey(widget.bar), panel: this),
                        right: _mediaPanel
                            ? PanelPage(onBack: _backToItems)
                            : _ItemsSide(panel: this),
                      ),
              ),
            ),
          ],
        );
      },
    );
    return Overlay.wrap(
      key: _panel,
      child: CallbackShortcuts(
        // Esc closes what is on top first.
        bindings: {
          if (over != null)
            const SingleActivator(LogicalKeyboardKey.escape): _hide
          else if (widget.adding)
            const SingleActivator(LogicalKeyboardKey.escape): _cancelAdd
          else if (_mediaPanel)
            const SingleActivator(LogicalKeyboardKey.escape): _backToItems,
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: over != null,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 20, 8),
                    child: PopupHead(
                      taskbar && !widget.adding
                          ? taskbarSettings
                          : 'Customize bar',
                      actions: [
                        PopupIconButton(
                          Icons.close_rounded,
                          'Close',
                          onTap: barPopup.close,
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: body),
                  _Footer(adding: widget.adding),
                ],
              ),
            ),
            if (over != null) ...[
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _hide,
                  onSecondaryTap: _hide,
                ),
              ),
              CustomSingleChildLayout(
                delegate: _Beside(over.anchor, over.width),
                child: PopupFocus(
                  child: DecoratedBox(
                    decoration: SmoothBox(
                      borderRadius: BorderRadius.circular(look.card),
                      color: look.colors.surface,
                      border: Border.all(color: look.colors.track),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: SingleChildScrollView(child: over.child),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// What scrolls, with a bar that is always there when something is out of
/// sight, and a soft edge where more follows below.
class _Rolling extends StatefulWidget {
  const _Rolling({
    required this.controller,
    required this.padding,
    required this.child,
  });
  final ScrollController controller;
  final EdgeInsets padding;
  final Widget child;

  @override
  State<_Rolling> createState() => _RollingState();
}

class _RollingState extends State<_Rolling> {
  static const _soft = 24.0, _thin = 4.0;

  /// How much of the soft edge shows: less when the end is near.
  double _below = 0;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_clear);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_clear);
    super.dispose();
  }

  /// What the keyboard is on does not stay under the soft edge.
  void _clear() {
    final at = FocusManager.instance.primaryFocus?.context;
    if (!mounted || at == null || !widget.controller.hasClients) return;
    final scroll = Scrollable.maybeOf(at);
    final position = widget.controller.position;
    if (scroll?.position != position) return;
    final view = scroll!.context.findRenderObject(),
        box = at.findRenderObject();
    if (view is! RenderBox || box is! RenderBox) return;
    if (!view.hasSize || !box.hasSize || box.size.height > view.size.height) {
      return;
    }
    final end = box.localToGlobal(Offset(0, box.size.height), ancestor: view);
    final hidden = end.dy - (view.size.height - _soft);
    if (hidden <= 0) return;
    position.jumpTo(min(position.pixels + hidden, position.maxScrollExtent));
  }

  bool _read(ScrollMetrics metrics) {
    final below = min(_soft, metrics.extentAfter);
    if (below != _below) setState(() => _below = below);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PopupLook.of(context).colors;
    return ScrollConfiguration(
      // Without the one of the system on top of this one.
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (now) => now.depth == 0 && _read(now.metrics),
        child: NotificationListener<ScrollNotification>(
          onNotification: (now) => now.depth == 0 && _read(now.metrics),
          child: RawScrollbar(
            controller: widget.controller,
            thumbVisibility: true,
            thickness: _thin,
            radius: const Radius.circular(_thin / 2),
            // 4 px from the content.
            crossAxisMargin: widget.padding.right - 4 - _thin,
            thumbColor: colors.dim,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (area) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [Color(0xFF000000), Color(0x00000000)],
                stops: [area.height > 0 ? 1 - _below / area.height : 1, 1],
              ).createShader(area),
              child: SingleChildScrollView(
                controller: widget.controller,
                padding: widget.padding,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Under what opened it, or over it, inside of the screen.
class _Beside extends SingleChildLayoutDelegate {
  const _Beside(this.anchor, this.width);
  final Rect anchor;
  final double width;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = min(this.width, constraints.maxWidth - 16);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: constraints.maxHeight - 16,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = anchor.bottom + 4;
    final y = below + childSize.height <= size.height - 8
        ? below
        : anchor.top - 4 - childSize.height;
    return Offset(
      (anchor.right - childSize.width).clamp(
        8.0,
        max(8.0, size.width - childSize.width - 8),
      ),
      y.clamp(8.0, max(8.0, size.height - childSize.height - 8)),
    ).round();
  }

  @override
  bool shouldRelayout(_Beside old) =>
      old.anchor != anchor || old.width != width;
}

extension on Offset {
  Offset round() => Offset(dx.roundToDouble(), dy.roundToDouble());
}

/// What Undo would bring back after the last change, when that needs words.
class _News extends Notifier<String?> {
  @override
  String? build() {
    ref.listen(shellSettingsProvider, (old, now) => state = null);
    return null;
  }

  void say(String news) => state = news;
}

final _newsProvider = NotifierProvider.autoDispose<_News, String?>(_News.new);

class _Footer extends ConsumerWidget {
  const _Footer({required this.adding});

  /// A bar that is not there yet has nothing to take back.
  final bool adding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), news = ref.watch(_newsProvider);
    final settings = ref.watch(shellSettingsProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 24, 18),
      child: Row(
        children: [
          ListenableBuilder(
            listenable: barHistory,
            builder: (context, _) => PopupLink(
              'Undo',
              icon: Icons.undo_rounded,
              onTap:
                  !adding &&
                      barHistory.canUndo(settings, ref.watch(barNumberProvider))
                  ? () => barHistory.undo(ref)
                  : null,
            ),
          ),
          PopupLink(
            'Restore defaults',
            onTap: adding ? null : () => barHistory.restoreDefaults(ref),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                news ??
                    (adding
                        ? 'Nothing changes until you add it'
                        : 'Changes apply right away'),
                textAlign: TextAlign.end,
                style: look.note,
              ),
            ),
          ),
          const SizedBox(width: 14),
          PopupButton('Done', main: true, onTap: barPopup.close),
        ],
      ),
    );
  }
}

/// The apps are what a Taskbar is for, so their options come first.
class _AppsGroup extends ConsumerWidget {
  const _AppsGroup();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), module = barModule('apps')!;
    final entry = ref.watch(barLayoutProvider.select((l) => l.entry('apps')));
    if (entry == null || !entry.enabled) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PopupPanel(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(module.name, style: look.title),
            OptionRows(
              id: module.id,
              entry: entry,
              options: module.options(
                context,
                ref,
                ShellServicesScope.of(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How the bar looks and where it is.
class _LookSide extends ConsumerStatefulWidget {
  const _LookSide({super.key, required this.panel});
  final _PanelState panel;
  @override
  ConsumerState<_LookSide> createState() => _LookSideState();
}

class _LookSideState extends ConsumerState<_LookSide> {
  /// Sliders that write only when they are released.
  double? _thickness, _desktops;

  /// Fewer desktops, which wait for an answer.
  int? _asked;

  Iterable<int> get _occupied => ref
      .read(shellControllerProvider)
      .openAppWindows
      .map((window) => window.workspaceId);

  void _setDesktops(int count) {
    final before = ref.read(shellSettingsProvider).layout.workspaceCount;
    setState(() => _desktops = _asked = null);
    if (count == before) return;
    if (count < before && desktopsLost(_occupied, count).isNotEmpty) {
      return setState(() {
        _asked = count;
        _desktops = count.toDouble();
      });
    }
    _useDesktops(count);
  }

  void _useDesktops(int count) => barHistory.change(
    ref,
    () => ref
        .read(shellSettingsProvider.notifier)
        .setWorkspaceCount(count.toDouble()),
  );

  Widget _switch(
    String label,
    bool value,
    ValueChanged<bool>? onChanged, {
    String? note,
  }) => PopupSetting(
    label: label,
    note: note,
    value: value,
    onChanged: onChanged,
  );

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final settings = ref.watch(barSettingsProvider), layout = settings.layout;
    final background = readBackground(settings);
    final bare = background == BarBackground.none;
    final thickness = _thickness ?? layout.systemBarThickness;
    final opacity = background == BarBackground.own
        ? opacityOption.read(settings) / 100
        : look.theme.effectivePanelOpacity;
    final backed = !bare && opacity < 0.85;
    final asked = _asked;
    final outputs = layout.systemBarOutputNames;
    final all = ref.watch(shellSettingsProvider);
    final displays = ref.watch(displayLayoutProvider);
    final number = ref.watch(barNumberProvider), bar = readBar(all, number);
    void save(VoidCallback apply, {Object? key}) =>
        barHistory.change(ref, apply, key: key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 40,
          child: Row(
            children: [
              if (bar != null && isTaskbar(all, bar)) ...[
                TaskbarMark(20, color: colors.text),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    bar == null ? 'Bar' : barName(all, displays, bar),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: look.title,
                  ),
                ),
              ),
              if (readBars(all).length > 1)
                PopupLink(
                  'Remove',
                  icon: Icons.delete_outline_rounded,
                  onTap: widget.panel._removeBar,
                ),
            ],
          ),
        ),
        if (bar != null && isTaskbar(all, bar)) const _AppsGroup(),
        SidePicker(
          side: layout.systemBarSide ?? PanelEdge.top,
          taken: sidesTaken(all, displays, outputs, but: number),
          onChanged: (side) => save(() => moveBar(ref, side)),
        ),
        const SizedBox(height: 10),
        Text('Background', style: look.title),
        const SizedBox(height: 6),
        PopupSegments(
          values: {for (final b in BarBackground.values) b: b.label},
          value: background,
          onChanged: (value) => save(() => setBackground(ref, value)),
        ),
        const SizedBox(height: 6),
        if (background == BarBackground.own)
          PopupLevel(
            label: 'Opacity',
            value: opacityOption.read(settings),
            min: 0,
            max: 100,
            step: 5,
            text: (value) => '${value.round()}%',
            onChanged: (value) =>
                save(() => opacityOption.keepForBar(ref, value), key: 'opacity'),
            onDone: (_) => barHistory.endStep(),
          )
        else
          Text(
            bare
                ? 'Only the icons and the text, over your wallpaper.'
                : 'Uses the opacity, colors and roundness of your system.',
            style: look.note,
          ),
        const SizedBox(height: 8),
        if (bare) ...[
          Text('Text and icons', style: look.title),
          const SizedBox(height: 6),
          PopupSegments(
            values: {for (final ink in BarInk.values) ink: ink.label},
            value: readInk(settings),
            onChanged: (value) => save(() => inkOption.keepForBar(ref, value.name)),
          ),
          const SizedBox(height: 6),
          Text(
            'Automatic follows the wallpaper behind the bar.',
            style: look.note,
          ),
        ] else ...[
          PopupChoice(
            values: {for (final style in BarStyle.values) style: style.label},
            value: readStyle(settings),
            onChanged: (value) => save(() => setStyle(ref, value)),
            columns: 3,
            mark: (style, _) => _StyleDrawing(style),
            lead: (style, color) => style == BarStyle.taskbar
                ? TaskbarMark(14, color: color)
                : null,
          ),
          const SizedBox(height: 6),
          _switch(
            'Group backgrounds',
            backed || groupsOption.read(settings),
            backed
                ? null
                : (value) => save(() => groupsOption.keepForBar(ref, value)),
            note: backed ? 'Needed for readable text' : null,
          ),
        ],
        const SizedBox(height: 8),
        _switch(
          'See-through popups',
          seeThroughOption.read(settings),
          (value) => save(() => seeThroughOption.save(ref, value)),
          note: 'Popups and Task Manager match the bar.',
        ),
        if (popupOpacity(settings, look.theme) < BarColors.safeOpacity)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 16, color: colors.dim),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Text may be hard to read on some wallpapers.',
                      style: look.note,
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 8),
        const ShapesSection(),
        _switch(
          'Separators',
          separatorsOption.read(settings),
          (value) => save(() => separatorsOption.keepForBar(ref, value)),
        ),
        PopupLevel(
          label: 'Bar size',
          value: thickness,
          min: 24,
          max: 112,
          step: 1,
          text: (value) => '${value.round()} px',
          onChanged: (value) => setState(() => _thickness = value),
          // Denial moves the windows for each size, so only the last one
          // goes there.
          onDone: (value) {
            setState(() => _thickness = null);
            if (value != layout.systemBarThickness) {
              save(() => resizeBar(ref, value));
            }
          },
        ),
        PopupLevel(
          label: 'Content size',
          value: contentSizeOption.read(settings),
          min: contentSizeOption.min,
          max: contentSizeOption.max,
          step: 5,
          text: (value) => '${value.round()}%',
          onChanged: (value) =>
              save(() => contentSizeOption.keepForBar(ref, value), key: 'content'),
          onDone: (_) => barHistory.endStep(),
        ),
        if (layout.workspacesEnabled)
          PopupLevel(
            label: 'Desktops',
            value: _desktops ?? layout.workspaceCount.toDouble(),
            min: 2,
            max: 9,
            step: 1,
            ticks: true,
            text: (value) => '${value.round()}',
            onChanged: (value) => setState(() => _desktops = value),
            onDone: (value) => _setDesktops(value.round()),
          )
        else
          _switch(
            'Desktops',
            false,
            (value) => ref
                .read(shellSettingsProvider.notifier)
                .setWorkspacesEnabled(value),
            note: 'Off in Denial',
          ),
        if (asked != null)
          _FewerDesktops(
            key: ValueKey(asked),
            count: asked,
            lost: desktopsLost(_occupied, asked),
            onCancel: () => setState(() => _desktops = _asked = null),
            onUse: () {
              final before = layout.workspaceCount;
              setState(() => _desktops = _asked = null);
              _useDesktops(asked);
              // After Denial's own news about the new number.
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) {
                  ref
                      .read(_newsProvider.notifier)
                      .say(
                        'Undo brings back $before desktops, but not where the '
                        'windows were.',
                      );
                }
              });
            },
          ),
        MonitorsRow(
          chosen: outputs,
          show: widget.panel._show,
          menu: const _Monitors(),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// Says what fewer desktops do to the windows, before it happens.
class _FewerDesktops extends StatelessWidget {
  const _FewerDesktops({
    super.key,
    required this.count,
    required this.lost,
    required this.onCancel,
    required this.onUse,
  });
  final int count;
  final List<int> lost;
  final VoidCallback onCancel, onUse;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: PopupFocus(
          leave: true,
          child: PopupPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  lost.isEmpty
                      ? 'No windows are on those desktops now.'
                      : lostWarning(lost, count),
                  style: look.title,
                ),
                const SizedBox(height: 4),
                Text(
                  'They stay there if you add desktops again.',
                  style: look.note,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: PopupButton(
                        'Cancel',
                        autofocus: true,
                        onTap: onCancel,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: PopupButton(
                        'Use $count',
                        main: true,
                        onTap: onUse,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Monitors extends ConsumerWidget {
  const _Monitors();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(shellSettingsProvider);
    final displays = ref.watch(displayLayoutProvider);
    final layout = ref.watch(barSettingsProvider.select((s) => s.layout));
    final number = ref.watch(barNumberProvider);
    final side = layout.systemBarSide ?? PanelEdge.top;
    return MonitorList(
      chosen: layout.systemBarOutputNames,
      blocked: (monitors) =>
          sidesTaken(all, displays, monitors, but: number).containsKey(side)
          ? 'Has a bar on ${sideName(side)}'
          : null,
      onChanged: (monitors) =>
          barHistory.change(ref, () => placeBar(ref, number, side, monitors)),
    );
  }
}

/// A bar on a small monitor. A Taskbar is at the bottom, with its apps.
class _StyleDrawing extends StatelessWidget {
  const _StyleDrawing(this.style);
  final BarStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = PopupLook.of(context).colors;
    Widget bar(BorderRadius radius) => DecoratedBox(
      decoration: SmoothBox(borderRadius: radius, color: colors.text),
      child: const SizedBox(width: double.infinity, height: 9),
    );
    const round = BorderRadius.all(Radius.circular(4.5));
    return Container(
      height: 40,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      alignment: style == BarStyle.taskbar
          ? Alignment.bottomCenter
          : Alignment.topCenter,
      padding: style.straight ? EdgeInsets.zero : const EdgeInsets.all(5),
      decoration: SmoothBox(
        borderRadius: const BorderRadius.all(Radius.circular(6)),
        color: colors.block,
      ),
      child: switch (style) {
        BarStyle.attached => bar(
          const BorderRadius.vertical(top: Radius.circular(6)),
        ),
        BarStyle.taskbar => Stack(
          alignment: Alignment.center,
          children: [
            bar(const BorderRadius.vertical(bottom: Radius.circular(6))),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < 4; i++)
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: SmoothBox(
                      borderRadius: const BorderRadius.all(
                        Radius.circular(1.5),
                      ),
                      color: colors.surface.withValues(alpha: 1),
                    ),
                  ),
              ],
            ),
          ],
        ),
        BarStyle.floating => bar(round),
        BarStyle.islands => Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: bar(round)),
            ],
          ],
        ),
      },
    );
  }
}

String zoneName(BarZone zone, {required bool horizontal}) => switch (zone) {
  BarZone.start => horizontal ? 'Start' : 'Top',
  BarZone.center => horizontal ? 'Center' : 'Middle',
  BarZone.end => horizontal ? 'End' : 'Bottom',
};

/// What is on the bar, and what is not.
class _ItemsSide extends ConsumerWidget {
  const _ItemsSide({required this.panel});
  final _PanelState panel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context);
    final layout = ref.watch(barLayoutProvider);
    final horizontal = ref.watch(
      barSettingsProvider.select(
        (s) => (s.layout.systemBarSide ?? PanelEdge.top).isHorizontal,
      ),
    );
    final unreadable = ref.watch(
      barSettingsProvider.select(layoutIsUnreadable),
    );
    final all = ref.watch(shellSettingsProvider), bars = readBars(all);
    final elsewhere = itemsElsewhere(
      all,
      ref.watch(displayLayoutProvider),
      ref.watch(barNumberProvider),
    );
    Widget notice(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        liveRegion: true,
        child: PopupPanel(child: Text(text, style: look.body)),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!bars.any((bar) => bar.on))
          notice(
            'No bar is on the screen. Turn one on above to bring it back. You '
            'can always open this panel with the shortcut “Open bar settings” '
            'or from the plugin in Settings.',
          ),
        Row(
          children: [
            Text('Items on the bar', style: look.title),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Drag to move, or use the item menu',
                textAlign: TextAlign.end,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: look.note,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (unreadable)
          notice(
            'Your saved items are from another version, so the bar shows the '
            'default ones. A copy is kept when you change something.',
          ),
        if (!layout.entries.any(onBar))
          notice(
            'Nothing is on the bar. Right-click where it was, use the shortcut '
            '"Open bar settings", or open the plugin in Settings to come back '
            'here.',
          ),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final zone in BarZone.values) ...[
                if (zone.index > 0) const SizedBox(width: 10),
                Expanded(
                  child: _Column(
                    panel: panel,
                    zone: zone,
                    height: bars.length > 1 ? 290 : 430,
                    name: zoneName(zone, horizontal: horizontal),
                    items: [
                      for (final e in layout[zone])
                        if (onBar(e)) e.id,
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          bars.length > 1 ? 'Not on this bar' : 'Not on the bar',
          style: look.title,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in itemsOff(layout, canUpdate: canUpdateSystem(ref)))
              _Chip(
                id: id,
                key: ValueKey(id),
                places: elsewhere[id] ?? const [],
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _Column extends ConsumerStatefulWidget {
  const _Column({
    required this.panel,
    required this.zone,
    required this.name,
    required this.items,
    required this.height,
  });
  final _PanelState panel;
  final BarZone zone;
  final String name;
  final List<String> items;

  /// The least one.
  final double height;
  @override
  ConsumerState<_Column> createState() => _ColumnState();
}

class _ColumnState extends ConsumerState<_Column> {
  /// Where the item over this column would land.
  int? _at;

  int _index(DragTargetDetails<String> details) {
    var index = 0;
    for (final id in widget.items) {
      if (id == details.data) continue;
      final box =
          widget.panel._card(id).currentContext?.findRenderObject()
              as RenderBox?;
      if (box == null) continue;
      if (box.localToGlobal(box.size.center(Offset.zero)).dy <
          details.offset.dy) {
        index++;
      }
    }
    return index;
  }

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    Widget line(bool on) => SizedBox(
      height: 8,
      child: Center(
        child: AnimatedContainer(
          duration: Duration.zero,
          height: on ? 3 : 0,
          decoration: SmoothBox(
            borderRadius: const BorderRadius.all(Radius.circular(1.5)),
            color: colors.ink,
          ),
        ),
      ),
    );
    return DragTarget<String>(
      onMove: (details) {
        final at = _index(details);
        if (at != _at) setState(() => _at = at);
      },
      onLeave: (_) => setState(() => _at = null),
      onAcceptWithDetails: (details) {
        final at = _index(details);
        setState(() => _at = null);
        widget.panel._move(details.data, widget.zone, at);
      },
      builder: (context, dragged, _) {
        // The place counts the other items, and the one that moves is still
        // here as a faint card.
        final moving = dragged.firstOrNull;
        var index = 0;
        final children = <Widget>[];
        for (final id in widget.items) {
          children.add(line(id != moving && _at == index));
          if (id != moving) index++;
          children.add(
            _Card(key: widget.panel._card(id), id: id, panel: widget.panel),
          );
        }
        return Semantics(
          container: true,
          label: widget.name,
          explicitChildNodes: true,
          child: DecoratedBox(
            decoration: SmoothBox(
              borderRadius: BorderRadius.circular(look.card),
              color: moving == null ? colors.card : colors.tint,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.height),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: ExcludeSemantics(
                        child: Text(widget.name, style: look.note),
                      ),
                    ),
                    if (widget.items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Text(
                          '+ Drop items here',
                          textAlign: TextAlign.center,
                          style: look.note,
                        ),
                      ),
                    ...children,
                    line(_at != null && _at == index && index > 0),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What follows the pointer.
Widget _dragged(BuildContext context, String id) {
  final look = PopupLook.of(context), module = barModule(id)!;
  return FractionalTranslation(
    translation: const Offset(-0.1, -0.5),
    child: DecoratedBox(
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(look.row),
        color: Color.alphaBlend(look.colors.tint, look.colors.surface),
        border: Border.all(color: look.colors.ink),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            module.picture(18, look.colors.text),
            const SizedBox(width: 8),
            Text(module.name, style: look.body),
          ],
        ),
      ),
    ),
  );
}

class _Card extends StatefulWidget {
  const _Card({super.key, required this.id, required this.panel});
  final String id;
  final _PanelState panel;
  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final id = widget.id, panel = widget.panel, module = barModule(id)!;
    final selected = panel._over?.item == id;
    final body = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (value) => setState(() => _focused = value),
      onKeyEvent: (_, event) => panel._keys(id, event),
      child: GestureDetector(
        onSecondaryTapUp: (_) => panel._menu(id, context),
        child: Press(
          focusNode: panel._node(id),
          onTap: () => panel._options(id),
          color: selected ? colors.open : colors.card,
          selected: selected,
          child: SizedBox(
            height: 40,
            child: Row(
              children: [
                const SizedBox(width: 6),
                Icon(Icons.drag_indicator_rounded, size: 16, color: colors.dim),
                const SizedBox(width: 6),
                module.picture(18, colors.text),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    module.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: look.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (_hovered || _focused || selected)
                  PopupIconButton(
                    Icons.close_rounded,
                    'Remove ${module.name}',
                    size: 28,
                    iconSize: 16,
                    onTap: () => panel._remove(id),
                  ),
                Builder(
                  builder: (context) => PopupIconButton(
                    Icons.more_vert_rounded,
                    '${module.name} menu',
                    size: 28,
                    iconSize: 18,
                    onTap: () => panel._menu(id, context),
                  ),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Draggable<String>(
        data: id,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        maxSimultaneousDrags: 1,
        feedback: _dragged(context, id),
        child: body,
      ),
    );
  }
}

/// Something that can be added.
class _Chip extends ConsumerWidget {
  const _Chip({super.key, required this.id, required this.places});
  final String id;

  /// The other bars that have it.
  final List<String> places;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), module = barModule(id)!;
    return Draggable<String>(
      data: id,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      maxSimultaneousDrags: 1,
      feedback: _dragged(context, id),
      child: Press(
        onTap: () => changeLayout(ref, (layout) => layout.add(id)),
        label:
            'Add ${module.name}'
            '${places.isEmpty ? '' : ', ${onBars(places)}'}',
        color: look.colors.card,
        child: SizedBox(
          height: 40,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                module.picture(18, look.colors.text),
                const SizedBox(width: 8),
                Text(module.name, style: look.body),
                if (places.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      onBars(places),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: look.note,
                    ),
                  ),
                ],
                const SizedBox(width: 10),
                Icon(Icons.add_rounded, size: 16, color: look.colors.dim),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ItemMenu extends ConsumerWidget {
  const _ItemMenu({required this.id, required this.panel});
  final String id;
  final _PanelState panel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(barLayoutProvider), zone = layout.zoneOf(id);
    if (zone == null) return const SizedBox.shrink();
    final horizontal =
        (ref.watch(barSettingsProvider).layout.systemBarSide ?? PanelEdge.top)
            .isHorizontal;
    final shown = layout[zone].where(onBar).toList();
    final at = shown.indexWhere((e) => e.id == id);
    Widget row(IconData icon, String label, VoidCallback? onTap) => PopupRow(
      icon: icon,
      label: label,
      height: 38,
      autofocus: label == 'Options',
      onTap: onTap == null
          ? null
          : () {
              panel._hide();
              onTap();
            },
    );
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row(Icons.checklist_rounded, 'Options', () => panel._options(id)),
          for (final to in BarZone.values)
            row(
              switch (to) {
                BarZone.start => Icons.first_page_rounded,
                BarZone.center => Icons.vertical_align_center_rounded,
                BarZone.end => Icons.last_page_rounded,
              },
              'Move to ${zoneName(to, horizontal: horizontal)}',
              to == zone
                  ? null
                  : () => panel._move(id, to, layout[to].where(onBar).length),
            ),
          row(
            Icons.arrow_upward_rounded,
            'Move earlier',
            at > 0 ? () => panel._move(id, zone, at - 1) : null,
          ),
          row(
            Icons.arrow_downward_rounded,
            'Move later',
            at + 1 < shown.length ? () => panel._move(id, zone, at + 1) : null,
          ),
          row(
            Icons.remove_circle_outline_rounded,
            'Remove',
            () => panel._remove(id),
          ),
        ],
      ),
    );
  }
}
