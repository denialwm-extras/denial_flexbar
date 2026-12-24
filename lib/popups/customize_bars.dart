// SPDX-License-Identifier: GPL-3.0-only
/// The bars in Customize bar: the row to choose one, where a bar is, and the
/// page that adds one.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../modules/button.dart' show motion;
import '../options.dart';
import '../smooth.dart';
import '../state/bar_setup.dart';
import '../state/bars.dart';
import '../taskbar_mark.dart';
import 'parts.dart';

/// Opens a small card over the panel, beside what [from] built.
typedef ShowOver = void Function(BuildContext from, double width, Widget child);

/// Comes in again each time that [token] changes.
class FadeIn extends StatefulWidget {
  const FadeIn({
    super.key,
    required this.token,
    required this.milliseconds,
    required this.child,
    this.first = false,
  });
  final Object token;
  final int milliseconds;

  /// Whether it also comes in when it is new.
  final bool first;
  final Widget child;

  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: 1);

  void _start() {
    _controller.duration = motion(context, widget.milliseconds);
    if (_controller.duration == Duration.zero) return;
    _controller.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    if (!widget.first) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start();
    });
  }

  @override
  void didUpdateWidget(FadeIn old) {
    super.didUpdateWidget(old);
    if (old.token != widget.token) _start();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _controller, child: widget.child);
}

/// The items of the other bars, with the names of the bars that have them.
Map<String, List<String>> itemsElsewhere(
  ShellSettings settings,
  DisplayLayout? layout,
  int but,
) {
  final places = <String, List<String>>{};
  for (final bar in readBars(settings)) {
    if (bar.number == but) continue;
    final items = BarLayout.decode(
      layoutOption.read(settingsOfBar(settings, bar.number)),
    );
    for (final entry in items.entries) {
      if (entry.enabled) {
        (places[entry.id] ??= []).add(barName(settings, layout, bar));
      }
    }
  }
  return places;
}

/// 'on Top', 'on Top and Left' or 'on 3 bars'.
String onBars(List<String> names) =>
    names.length > 2 ? 'on ${names.length} bars' : 'on ${inWords(names)}';

/// One card for each bar, with its switch, and what adds one more.
class BarsRow extends ConsumerStatefulWidget {
  const BarsRow({
    super.key,
    required this.chosen,
    required this.adding,
    required this.onChoose,
    required this.onAdd,
  });
  final int chosen;
  final bool adding;
  final ValueChanged<int> onChoose;
  final VoidCallback onAdd;

  @override
  ConsumerState<BarsRow> createState() => BarsRowState();
}

class BarsRowState extends ConsumerState<BarsRow> {
  static const _most = 220.0, _least = 164.0, _add = 118.0, _gap = 10.0;
  final _nodes = [
    for (var number = 0; number < barCount; number++)
      FocusNode(debugLabel: 'Bar ${number + 1}'),
  ];

  /// The bars that were there when the panel opened do not come in.
  late final Set<int> _known = {
    for (final bar in readBars(ref.read(shellSettingsProvider))) bar.number,
  };

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  /// Puts the keyboard on the card of bar [number], when it is built.
  void focus(int number) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _nodes[number].requestFocus();
  });

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    final settings = ref.watch(shellSettingsProvider);
    final layout = ref.watch(displayLayoutProvider);
    final bars = readBars(settings), full = noRoomForBar(settings, layout);
    void go(int by) {
      final at = bars.indexWhere((bar) => bar.number == widget.chosen) + by;
      if (at < 0 || at >= bars.length) return;
      widget.onChoose(bars[at].number);
      focus(bars[at].number);
    }

    final row = LayoutBuilder(
      builder: (context, size) {
        final rest =
            size.maxWidth -
            (full == null ? _add + _gap : 0) -
            _gap * (bars.length - 1);
        final width = (rest / bars.length).clamp(_least, _most).floorToDouble();
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (at, bar) in bars.indexed) ...[
                if (at > 0) const SizedBox(width: _gap),
                FadeIn(
                  key: ValueKey(bar.number),
                  token: bar.number,
                  milliseconds: 150,
                  first: !_known.contains(bar.number),
                  child: SizedBox(
                    width: width,
                    child: _BarCard(
                      bar: bar,
                      name: barName(settings, layout, bar),
                      style: _styleOf(settingsOfBar(settings, bar.number)),
                      taskbar: isTaskbar(settings, bar),
                      place: '${at + 1} of ${bars.length}',
                      chosen: !widget.adding && bar.number == widget.chosen,
                      node: _nodes[bar.number],
                      reachable: bar.number == widget.chosen,
                      onChoose: () => widget.onChoose(bar.number),
                      onTurn: (on) => turnBar(ref, bar.number, on),
                      onGo: go,
                    ),
                  ),
                ),
              ],
              if (full == null) ...[
                const SizedBox(width: _gap),
                SizedBox(
                  width: _add,
                  height: _BarCard.height,
                  child: _AddCard(chosen: widget.adding, onTap: widget.onAdd),
                ),
              ],
            ],
          ),
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        row,
        if (full != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(full, style: look.note),
            ),
          ),
      ],
    );
  }

  static String _styleOf(ShellSettings settings) =>
      readBackground(settings) == BarBackground.none
      ? BarBackground.none.label
      : readStyle(settings).label;
}

class _BarCard extends StatelessWidget {
  const _BarCard({
    required this.bar,
    required this.name,
    required this.style,
    required this.taskbar,
    required this.place,
    required this.chosen,
    required this.node,
    required this.reachable,
    required this.onChoose,
    required this.onTurn,
    required this.onGo,
  });
  final BarPlace bar;
  final String name, style, place;

  /// It has a name and a mark of its own, so its side is below.
  final bool taskbar;
  final bool chosen, reachable;
  final FocusNode node;
  final VoidCallback onChoose;
  final ValueChanged<bool> onTurn;

  /// To the bar before or after this one.
  final ValueChanged<int> onGo;

  static const height = 56.0;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final ink = chosen ? colors.ink : colors.text;
    final about = taskbar ? sideName(bar.side) : style;
    final heard = taskbar ? about.toLowerCase() : about;
    void turn() => onTurn(!bar.on);
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The row is one stop of the Tab key, and the arrows go along it.
          ExcludeFocus(
            excluding: !reachable,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.space): turn,
                const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                    onGo(-1),
                const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                    onGo(1),
              },
              child: Press(
                focusNode: node,
                onTap: onChoose,
                label: '$name, $heard, ${bar.on ? 'on' : 'off'}, $place',
                selected: chosen,
                outlined: chosen,
                color: chosen
                    ? Color.alphaBlend(colors.tint, colors.card)
                    : colors.card,
                child: Padding(
                  padding: const EdgeInsets.only(left: 12, right: 60),
                  child: Row(
                    children: [
                      if (taskbar)
                        TaskbarMark(24, color: ink)
                      else
                        SideDrawing(bar.side, color: ink),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: look.body.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              bar.on ? about : '$about · Off',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: look.note,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 4),
              // The Space key does this on the card.
              child: ExcludeFocus(
                child: PopupSwitch(
                  value: bar.on,
                  label: taskbar ? name : '$name bar',
                  onChanged: onTurn,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AddCard extends StatelessWidget {
  const _AddCard({required this.chosen, required this.onTap});
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(look.row),
        border: chosen ? null : Border.all(color: colors.track),
      ),
      child: Press(
        onTap: onTap,
        selected: chosen,
        outlined: chosen,
        color: chosen ? colors.tint : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          // Large text gets the room there is.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              children: [
                Icon(Icons.add_rounded, size: 18, color: colors.ink),
                const SizedBox(width: 8),
                Text(
                  'Add bar',
                  style: look.body.copyWith(
                    color: colors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small monitor with a bar on one side.
class SideDrawing extends StatelessWidget {
  const SideDrawing(this.side, {super.key, required this.color});
  final PanelEdge side;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 24,
    height: 18,
    padding: const EdgeInsets.all(3),
    alignment: switch (side) {
      PanelEdge.top || PanelEdge.hidden => Alignment.topCenter,
      PanelEdge.bottom => Alignment.bottomCenter,
      PanelEdge.left => Alignment.centerLeft,
      PanelEdge.right => Alignment.centerRight,
    },
    decoration: SmoothBox(
      borderRadius: const BorderRadius.all(Radius.circular(5)),
      border: Border.all(color: color, width: 1.5),
    ),
    child: SizedBox(
      width: side == PanelEdge.left || side == PanelEdge.right ? 5 : 18,
      height: side == PanelEdge.left || side == PanelEdge.right ? 12 : 5,
      child: DecoratedBox(
        decoration: SmoothBox(
          borderRadius: const BorderRadius.all(Radius.circular(1.5)),
          color: color,
        ),
      ),
    ),
  );
}

/// A small monitor with a strip on each side. The sides of other bars cannot
/// be chosen, and the reason is below.
class SidePicker extends StatelessWidget {
  const SidePicker({
    super.key,
    required this.side,
    required this.taken,
    required this.onChanged,
  });
  final PanelEdge side;
  final Map<PanelEdge, BarPlace> taken;
  final ValueChanged<PanelEdge> onChanged;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    Widget strip(PanelEdge edge) {
      final on = side == edge, blocked = !on && taken.containsKey(edge);
      final press = Press(
        onTap: blocked ? null : () => onChanged(edge),
        label: '${sideName(edge)} side${blocked ? ', has a bar' : ''}',
        selected: on,
        radius: 6,
        color: on
            ? colors.mark
            : blocked
            ? null
            : colors.block,
        child: Center(
          child: on
              ? Icon(Icons.check_rounded, size: 14, color: colors.onMark)
              : blocked
              ? Icon(Icons.block_rounded, size: 14, color: colors.dim)
              : null,
        ),
      );
      return blocked
          ? DecoratedBox(
              decoration: SmoothBox(
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: colors.track),
              ),
              child: press,
            )
          : press;
    }

    Widget name(PanelEdge edge) => ExcludeSemantics(
      child: Text(
        sideName(edge),
        style: side == edge
            ? look.note.copyWith(color: colors.ink, fontWeight: FontWeight.w600)
            : look.note,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: name(PanelEdge.top)),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: name(PanelEdge.left),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 172,
              height: 100,
              child: DecoratedBox(
                decoration: SmoothBox(
                  borderRadius: BorderRadius.circular(look.row),
                  border: Border.all(color: colors.track),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Column(
                    children: [
                      SizedBox(height: 24, child: strip(PanelEdge.top)),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            SizedBox(width: 24, child: strip(PanelEdge.left)),
                            SizedBox(width: 24, child: strip(PanelEdge.right)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(height: 24, child: strip(PanelEdge.bottom)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: name(PanelEdge.right)),
          ],
        ),
        const SizedBox(height: 4),
        Center(child: name(PanelEdge.bottom)),
        if (takenReason(taken) case final reason?) ...[
          const SizedBox(height: 8),
          Text(reason, style: look.note),
        ],
      ],
    );
  }
}

/// 'Main monitor', the name of one, or how many there are.
class MonitorsRow extends StatelessWidget {
  const MonitorsRow({
    super.key,
    required this.chosen,
    required this.show,
    required this.menu,
  });
  final List<String> chosen;
  final ShowOver show;
  final Widget menu;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text('Monitors', style: PopupLook.of(context).body)),
      Builder(
        builder: (context) => PopupLink(
          switch (chosen) {
            [] => 'Main monitor',
            [final one] => one,
            _ => '${chosen.length} monitors',
          },
          trailing: Icons.expand_more_rounded,
          onTap: () => show(context, 280, menu),
        ),
      ),
    ],
  );
}

/// The monitors to choose from. [blocked] says why some cannot be chosen.
class MonitorList extends ConsumerWidget {
  const MonitorList({
    super.key,
    required this.chosen,
    required this.blocked,
    required this.onChanged,
  });
  final List<String> chosen;
  final String? Function(List<String> monitors) blocked;
  final ValueChanged<List<String>> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = ref.watch(displayLayoutProvider);
    final outputs = barOutputs(layout);
    final names = {for (final output in outputs) output.name, ...chosen};
    Widget row(String label, bool on, List<String> next, {String? value}) {
      final reason = blocked(next);
      return MergeSemantics(
        child: Semantics(
          checked: on,
          enabled: reason == null,
          child: PopupRow(
            icon: on
                ? Icons.check_box_rounded
                : Icons.check_box_outline_blank_rounded,
            label: label,
            value: reason ?? value,
            height: 40,
            autofocus: label == 'Main monitor',
            onTap: reason == null ? () => onChanged(next) : null,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row('Main monitor', chosen.isEmpty, const []),
          for (final name in names)
            row(
              name,
              chosen.contains(name),
              // Without any name it is on the main one.
              chosen.contains(name)
                  ? [...chosen.where((other) => other != name)]
                  : [...chosen, name],
              value:
                  outputs.length > 1 &&
                      outputs.any((output) => output.name == name)
                  ? monitorName(name, layout)
                  : null,
            ),
        ],
      ),
    );
  }
}

/// Where a new bar goes and what it begins with. Nothing changes before the
/// last button.
class AddBar extends ConsumerStatefulWidget {
  const AddBar({
    super.key,
    required this.from,
    required this.show,
    required this.onCancel,
    required this.onAdded,
    required this.build,
  });

  /// The bar that was chosen before. Copy takes from it.
  final int from;
  final ShowOver show;
  final VoidCallback onCancel;
  final ValueChanged<int> onAdded;

  /// Puts the two sides and the buttons in place.
  final Widget Function(Widget where, Widget starts, Widget buttons) build;

  @override
  ConsumerState<AddBar> createState() => _AddBarState();
}

class _AddBarState extends ConsumerState<AddBar> {
  late final ValueNotifier<List<String>> _monitors;
  late PanelEdge _side;
  late BarStart _start = suggestedStart(ref.read(shellSettingsProvider));
  final _first = FocusNode(debugLabel: 'Start with');

  @override
  void initState() {
    super.initState();
    final settings = ref.read(shellSettingsProvider);
    final room = roomForBar(
      settings,
      ref.read(displayLayoutProvider),
      readBar(settings, widget.from)?.monitors ?? const [],
    );
    _monitors = ValueNotifier(room?.monitors ?? const []);
    _side = room?.side ?? PanelEdge.bottom;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _first.requestFocus();
    });
  }

  @override
  void dispose() {
    _monitors.dispose();
    _first.dispose();
    super.dispose();
  }

  void _useMonitors(List<String> monitors) {
    final settings = ref.read(shellSettingsProvider);
    final layout = ref.read(displayLayoutProvider);
    setState(() {
      _monitors.value = monitors;
      if (sidesTaken(settings, layout, monitors).containsKey(_side)) {
        _side = freeSide(settings, layout, monitors) ?? _side;
      }
    });
  }

  void _add() {
    final number = addBar(
      ref,
      start: _start,
      side: _side,
      monitors: _monitors.value,
      copied: widget.from,
    );
    if (number != null) widget.onAdded(number);
  }

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    final settings = ref.watch(shellSettingsProvider);
    final layout = ref.watch(displayLayoutProvider);
    final taken = sidesTaken(settings, layout, _monitors.value);
    final from = readBar(settings, widget.from);
    final suggested = suggestedStart(settings);
    Widget card(BarStart start) => _StartCard(
      start: start,
      note: start == BarStart.copy && from != null
          ? 'Same style and items as ${barName(settings, layout, from)}'
          : start.note,
      side: _side,
      chosen: start == _start,
      suggested: start == suggested,
      node: start == suggested ? _first : null,
      onTap: () => setState(() => _start = start),
    );
    return widget.build(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 40,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Where it goes', style: look.title),
            ),
          ),
          SidePicker(
            side: _side,
            taken: taken,
            onChanged: (side) => setState(() => _side = side),
          ),
          const SizedBox(height: 10),
          MonitorsRow(
            chosen: _monitors.value,
            show: widget.show,
            menu: ValueListenableBuilder(
              valueListenable: _monitors,
              builder: (context, chosen, _) => MonitorList(
                chosen: chosen,
                blocked: (monitors) =>
                    freeSide(
                          ref.read(shellSettingsProvider),
                          ref.read(displayLayoutProvider),
                          monitors,
                        ) ==
                        null
                    ? 'No free side'
                    : null,
                onChanged: _useMonitors,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Side, size, style and items can all be changed later.',
            style: look.note,
          ),
          const SizedBox(height: 8),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Start with', style: look.title),
          const SizedBox(height: 10),
          for (final pair in const [
            [BarStart.taskbar, BarStart.info],
            [BarStart.copy, BarStart.empty],
          ]) ...[
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: card(pair.first)),
                  const SizedBox(width: 10),
                  Expanded(child: card(pair.last)),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
      Row(
        children: [
          Expanded(
            child: Text(
              'It goes to the ${sideName(_side).toLowerCase()} side.',
              style: look.note,
            ),
          ),
          PopupLink('Cancel', onTap: widget.onCancel),
          const SizedBox(width: 8),
          PopupButton(
            'Add bar',
            icon: Icons.add_rounded,
            main: true,
            onTap: taken.containsKey(_side) ? null : _add,
          ),
        ],
      ),
    );
  }
}

class _StartCard extends StatelessWidget {
  const _StartCard({
    required this.start,
    required this.note,
    required this.side,
    required this.chosen,
    required this.suggested,
    required this.node,
    required this.onTap,
  });
  final BarStart start;
  final String note;
  final PanelEdge side;
  final bool chosen, suggested;
  final FocusNode? node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    return Press(
      focusNode: node,
      onTap: onTap,
      label: '${start.label}. $note${suggested ? '. Suggested' : ''}',
      selected: chosen,
      outlined: chosen,
      radius: look.card,
      color: chosen ? Color.alphaBlend(colors.tint, colors.card) : colors.card,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 118,
              child: CustomPaint(
                painter: _StartPainter(
                  start: start,
                  side: side,
                  ground: colors.block,
                  bar: Color.alphaBlend(
                    colors.text.withValues(alpha: 0.3),
                    colors.surface,
                  ),
                  mark: colors.text,
                  accent: colors.ink,
                  pixel: 1 / MediaQuery.devicePixelRatioOf(context),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                if (start == BarStart.taskbar) ...[
                  TaskbarMark(20, color: chosen ? colors.ink : colors.text),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    start.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: look.body.copyWith(
                      fontWeight: FontWeight.w600,
                      color: chosen ? colors.ink : null,
                    ),
                  ),
                ),
                if (suggested)
                  DecoratedBox(
                    decoration: SmoothBox(
                      borderRadius: BorderRadius.circular(10),
                      color: colors.mark,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      child: Text(
                        'Suggested',
                        style: look.note.copyWith(
                          color: colors.onMark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: look.note,
            ),
          ],
        ),
      ),
    );
  }
}

/// A monitor with the new bar on its side, and a mark for each of its items.
class _StartPainter extends CustomPainter {
  const _StartPainter({
    required this.start,
    required this.side,
    required this.ground,
    required this.bar,
    required this.mark,
    required this.accent,
    required this.pixel,
  });
  final double pixel;
  final BarStart start;
  final PanelEdge side;
  final Color ground, bar, mark, accent;

  @override
  void paint(Canvas canvas, Size size) {
    final height = size.height, width = min(size.width, height * 16 / 9);
    final screen = Rect.fromLTWH((size.width - width) / 2, 0, width, height);
    const round = Radius.circular(6);
    paintSmooth(canvas, RRect.fromRectAndRadius(screen, round), ground, pixel);
    const thick = 13.0;
    final flat = side.isHorizontal;
    final body = switch (side) {
      PanelEdge.bottom => Rect.fromLTRB(
        screen.left,
        screen.bottom - thick,
        screen.right,
        screen.bottom,
      ),
      PanelEdge.left => Rect.fromLTWH(screen.left, 0, thick, height),
      PanelEdge.right => Rect.fromLTWH(screen.right - thick, 0, thick, height),
      _ => Rect.fromLTWH(screen.left, 0, width, thick),
    };
    Radius corner(PanelEdge a, PanelEdge b) =>
        side == a || side == b ? round : Radius.zero;
    paintSmooth(
      canvas,
      RRect.fromRectAndCorners(
        body,
        topLeft: corner(PanelEdge.top, PanelEdge.left),
        topRight: corner(PanelEdge.top, PanelEdge.right),
        bottomLeft: corner(PanelEdge.bottom, PanelEdge.left),
        bottomRight: corner(PanelEdge.bottom, PanelEdge.right),
      ),
      bar,
      pixel,
    );
    final along = flat ? body.width : body.height;
    void item(double at, double length, {Color? color, double across = 6}) {
      final center = flat
          ? Offset(body.left + at, body.center.dy)
          : Offset(body.center.dx, body.top + at);
      paintSmooth(
        canvas,
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center,
            width: flat ? length : across,
            height: flat ? across : length,
          ),
          const Radius.circular(2),
        ),
        color ?? mark,
        pixel,
      );
    }

    switch (start) {
      case BarStart.taskbar:
        for (var i = 0; i < 6; i++) {
          item(
            along / 2 + (i - 2.5) * 10,
            7,
            color: i == 0 ? accent : null,
            across: 7,
          );
        }
      case BarStart.info:
        item(along / 2, 20);
        for (var i = 0; i < 3; i++) {
          item(along - 8 - i * 9, 5, across: 5);
        }
      case BarStart.copy:
        item(18, 24);
        item(along / 2, 20);
        item(along - 18, 24);
      case BarStart.empty:
    }
  }

  @override
  bool shouldRepaint(_StartPainter old) =>
      old.start != start ||
      old.side != side ||
      old.ground != ground ||
      old.bar != bar ||
      old.mark != mark ||
      old.accent != accent;
}
