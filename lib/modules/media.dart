// SPDX-License-Identifier: GPL-3.0-only
/// The player, and the track as an item of its own.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../look.dart';
import '../media.dart';
import '../smooth.dart';
import '../space.dart';
import '../state/popup.dart';
import '../state/views.dart';
import 'button.dart';
import 'module.dart';
import 'status.dart';

class PlayerModule extends BarModule {
  const PlayerModule()
    : super(
        'player',
        'Player',
        Icons.music_note_rounded,
        leave: 9,
        popup: BarPopupKind.player,
      );

  static const _cover = BarPart('cover', 'Cover'),
      _ring = BarPart('ring', 'Progress ring', content: false),
      _title = BarPart('title', 'Title'),
      _artist = BarPart('artist', 'Artist'),
      _skip = BarPart('skip', 'Previous and next'),
      _pause = BarPart('pause', 'Play and pause'),
      _long = ItemChoice('long', 'Long titles', {
        'shorten': 'Shorten',
        'scroll': 'Scroll',
      }),
      _width = ItemLevel(
        'width',
        'Title width',
        initial: 210,
        min: 100,
        max: 400,
        step: 10,
        unit: ' px',
      );

  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_cover, _ring, _title, _artist, _skip, _pause, _long, _width];

  static double _disc(BarSpace space) =>
      space.snap(space.item - (space.small ? 2 : 6));
  static double _button(BarSpace space) => space.small ? 22 : 26;

  /// Before the round cover, or before the text.
  static double _start(BarSpace space, double cover) =>
      cover > 0 ? (space.item - cover) / 2 : _end(space);
  static double _end(BarSpace space) => space.horizontal
      ? space.itemEnd(
          space.small ? 6 : 10,
          space.measure('0', space.value).height,
        )
      : 8;

  String _text(BarEntry entry, PlayerView view, int stage) => [
    if (_title.of(entry)) view.title,
    if (_artist.of(entry) && (stage < 1 || !_title.of(entry))) view.artist,
  ].where((part) => part.isNotEmpty).join(' · ');

  double _textWidth(
    BarSpace space,
    BarEntry entry,
    PlayerView view,
    int stage,
  ) {
    if (!space.horizontal || stage > 2) return 0;
    final text = _text(entry, view, stage);
    if (text.isEmpty) return 0;
    final most = _width.of(entry) * (stage < 1 ? 1 : 0.57);
    return min(space.measure(text, space.value).width, most.roundToDouble());
  }

  /// Previous, pause and next that show at this step.
  (bool, bool, bool) _controls(BarSpace space, BarEntry entry, int stage) {
    final skip = _skip.of(entry), pause = _pause.of(entry);
    // A bar at the side has room for the main one only.
    if (!space.horizontal) return (false, pause && stage < 3, false);
    return (skip && stage < 2, pause, skip && stage < 4);
  }

  /// The length of the cover and the text, and of the buttons.
  (double, double) _lengths(BarScope scope, BarEntry entry, int stage) {
    final view = scope.player.view, space = scope.space;
    if (view == null) return (0, 0);
    final cover = _cover.of(entry) ? _disc(space) : 0.0;
    final text = _textWidth(space, entry, view, stage);
    final (previous, pause, next) = _controls(space, entry, stage);
    final buttons =
        [previous, pause, next].where((on) => on).length * _button(space);
    // Around: near the round cover less, before text more.
    final edge = _start(space, cover);
    final main = cover == 0 && text == 0
        ? 0.0
        : space.up(
            edge +
                cover +
                (cover > 0 && text > 0 ? 7 : 0) +
                text +
                (buttons > 0 ? 2 : (text > 0 ? _end(space) : edge)),
          );
    return (main, buttons > 0 ? space.up(buttons + 3) : 0);
  }

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) => [
    for (var stage = 0; stage < 5; stage++)
      switch (_lengths(scope, entry, stage)) {
        (final main, final buttons) => main + buttons,
      },
  ];

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) => ListenableBuilder(
    listenable: scope.player,
    builder: (context, _) {
      final view = scope.player.view;
      if (view == null) return const SizedBox.shrink();
      return _bar(
        ref.watch(scope.services.mediaCommands),
        scope,
        entry,
        stage,
        view,
      );
    },
  );

  Widget _bar(
    MediaCommands commands,
    BarScope scope,
    BarEntry entry,
    int stage,
    PlayerView view,
  ) {
    final space = scope.space, strings = scope.strings;
    final (main, buttons) = _lengths(scope, entry, stage);
    final (previous, pause, next) = _controls(space, entry, stage);
    final text = _textWidth(space, entry, view, stage);
    final cover = _cover.of(entry) ? _disc(space) : 0.0;
    final edge = _start(space, cover);
    PartButton button(
      IconData icon,
      String label,
      bool on,
      Future<void> Function() action,
    ) => PartButton(
      scope: scope,
      icon: icon,
      label: label,
      size: _button(space),
      onTap: on ? () => unawaited(action()) : null,
    );
    final controls = Center(
      child: Flex(
        direction: space.horizontal ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (previous)
            button(
              Icons.skip_previous_rounded,
              strings.mediaPrevious,
              view.canPrevious,
              commands.previous,
            ),
          if (pause)
            button(
              view.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              view.playing ? strings.mediaPause : strings.mediaPlay,
              view.canToggle,
              commands.playPause,
            ),
          if (next)
            button(
              Icons.skip_next_rounded,
              strings.mediaNext,
              view.canNext,
              commands.next,
            ),
        ],
      ),
    );
    return Stack(
      children: [
        // One background for the text and the buttons.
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
        Flex(
          direction: space.horizontal ? Axis.horizontal : Axis.vertical,
          children: [
            if (main > 0)
              SizedBox(
                width: space.horizontal ? main : space.thickness,
                height: space.horizontal ? space.thickness : main,
                child: ModuleButton(
                  scope: scope,
                  item: id,
                  label: '${strings.mediaControls}: ${view.line}',
                  group: false,
                  popup: popup,
                  onMiddle: () => unawaited(commands.playPause()),
                  onBack: () => unawaited(commands.previous()),
                  onForward: () => unawaited(commands.next()),
                  child: Align(
                    alignment: space.horizontal
                        ? Alignment.centerLeft
                        : Alignment.topCenter,
                    child: Padding(
                      padding: space.horizontal
                          ? EdgeInsets.only(left: edge)
                          : EdgeInsets.only(top: edge),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (cover > 0)
                            _Disc(
                              scope: scope,
                              view: view,
                              size: cover,
                              ring: _ring.of(entry),
                            ),
                          if (cover > 0 && text > 0) const SizedBox(width: 7),
                          if (text > 0)
                            if (_long.of(entry) == 'scroll')
                              SizedBox(
                                width: text,
                                child: MovingText(
                                  _text(entry, view, stage),
                                  style: space.value,
                                  scaler: space.textScaler,
                                  pixel: space.pixel,
                                  moving: view.playing,
                                  edge: edgePaint(space),
                                ),
                              )
                            else
                              BarText(
                                _text(entry, view, stage),
                                space,
                                space.value,
                                width: text,
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (buttons > 0) Expanded(child: controls),
          ],
        ),
      ],
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) => (
    value: ref.watch(
      services.media.select((media) => PlayerView.of(media.value)?.title),
    ),
    open: null,
  );
}

/// The round cover, in a ring that shows how much of the track has played.
class _Disc extends ConsumerWidget {
  const _Disc({
    required this.scope,
    required this.view,
    required this.size,
    required this.ring,
  });
  final BarScope scope;
  final PlayerView view;
  final double size;
  final bool ring;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final space = scope.space, colors = space.colors;
    final inner = ring ? size - 6 : size;
    final cover = Cover(url: view.art, size: inner, radius: inner / 2);
    if (!ring) return cover;
    final media = ref.watch(scope.services.media).value;
    return SizedBox.square(
      dimension: size,
      child: RepaintBoundary(
        child: EverySecond(
          active: view.playing,
          builder: (context) => CustomPaint(
            painter: _RingPainter(
              trackShare(media),
              colors.ink,
              colors.track,
              colors.edge,
              space.pixel,
            ),
            child: Center(child: cover),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.share, this.color, this.track, this.edge, this.pixel);
  final double? share;
  final Color color, track;
  final Color? edge;
  final double pixel;

  @override
  void paint(Canvas canvas, Size size) {
    final share = this.share;
    if (share == null) return;
    final center = size.center(Offset.zero), radius = size.width / 2 - 1;
    if (edge case final edge?) {
      const wide = 2 + 2 * BarSpace.edge;
      paintSmoothArc(canvas, center, radius, 2 * pi, wide, edge, pixel);
    }
    paintSmoothArc(canvas, center, radius, 2 * pi, 2, track, pixel);
    if (share > 0) {
      paintSmoothArc(canvas, center, radius, share * 2 * pi, 2, color, pixel);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.share != share ||
      old.color != color ||
      old.track != track ||
      old.edge != edge ||
      old.pixel != pixel;
}

/// The frame of an item with a level: a button for the whole item, and the
/// parts of it, which take their own clicks, above that.
class _LevelItem extends StatelessWidget {
  const _LevelItem({
    required this.space,
    required this.button,
    this.onStep,
    required this.children,
  });
  final BarSpace space;
  final Widget button;

  /// The wheel, over each part of it.
  final ValueChanged<int>? onStep;

  /// From the start, or from the top.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => StepArea(
    onStep: onStep,
    child: Stack(
      children: [
        Positioned.fill(child: button),
        Positioned.fill(
          child: Center(
            child: Flex(
              direction: space.horizontal ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, child) in children.indexed) ...[
                  if (i > 0) SizedBox.square(dimension: _gap(space)),
                  child,
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );

  static double _gap(BarSpace space) => space.horizontal ? 7 : 4;

  static double length(BarSpace space, List<double> parts) => parts.isEmpty
      ? 0
      : space.up(
          parts.fold(0.0, (sum, part) => sum + part) +
              (parts.length - 1) * _gap(space) +
              2 *
                  space.itemEnd(
                    space.small ? 6 : 9,
                    space.horizontal
                        ? space.measure('0', space.value).height
                        : space.item - 8,
                  ),
        );

  /// A level is shorter when the bar has little room.
  static double line(BarSpace space, int stage) =>
      space.snap(stage < 2 ? 72 : 48);

  static double text(BarSpace space, String widest) =>
      switch (space.measure(widest, space.value)) {
        final size => space.up(space.horizontal ? size.width : size.height),
      };
}

/// A part of an item, as thick as the whole bar, so that it can also be used
/// at the edge of the screen.
Widget _along(BarSpace space, double length, Widget child) => SizedBox(
  width: space.horizontal ? length : space.thickness,
  height: space.horizontal ? space.thickness : length,
  child: child,
);

/// The text of an item with a level. Clicks go to the item behind it.
class _LevelText extends StatelessWidget {
  const _LevelText(this.space, this.text, this.widest);
  final BarSpace space;
  final String text, widest;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: _along(
        space,
        _LevelItem.text(space, widest),
        Padding(
          padding: space.around,
          child: Center(child: BarText(text, space, space.value)),
        ),
      ),
    ),
  );
}

/// The volume as a line to drag.
class VolumeModule extends BarModule {
  const VolumeModule()
    : super(
        'volume',
        'Volume bar',
        Icons.volume_up_rounded,
        leave: 2,
        popup: BarPopupKind.sound,
      );

  static const _icon = BarPart('icon', 'Icon'),
      _bar = BarPart('bar', 'Bar'),
      _number = BarPart('number', 'Number');
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_icon, _bar, _number];

  static double _button(BarSpace space) => space.snap(max(space.icon + 6, 24));

  /// Denial can be louder than 100%, and the item is as long then.
  static String _widest(BarSpace space) => percentText(space, '100');

  bool _numbered(BarEntry entry, int stage) =>
      _number.of(entry) && (stage < 2 || !_bar.of(entry) && !_icon.of(entry));

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) => [
    for (var stage = 0; stage < 5; stage++)
      _LevelItem.length(scope.space, [
        if (_icon.of(entry)) _button(scope.space),
        if (_bar.of(entry)) _LevelItem.line(scope.space, stage),
        if (_numbered(entry, stage))
          _LevelItem.text(scope.space, _widest(scope.space)),
      ]),
  ];

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) {
    final space = scope.space, services = scope.services;
    final available = ref.watch(services.volumeAvailable);
    final volume = ref.watch(services.volume);
    final muted = ref.watch(services.muted);
    final view = watchAudio(ref, services, scope.strings);
    void mute() {
      if (ref.read(services.volumeAvailable)) {
        services.setMuted(!ref.read(services.muted));
      }
    }

    final parts = [
      if (_icon.of(entry))
        PartButton(
          scope: scope,
          icon: view.icon,
          label: muted ? 'Unmute' : 'Mute',
          size: _button(space),
          onTap: available ? mute : null,
        ),
      if (_bar.of(entry))
        _along(
          space,
          _LevelItem.line(space, stage),
          _LevelControl(
            scope: scope,
            value: volume,
            color: view.off ? space.colors.dim : space.colors.ink,
            label: scope.strings.volumeTitle,
            text: (value) => '${(value * 100).round()}%',
            onSet: available
                ? (value) => services
                    ..beginVolumeInteraction()
                    ..setVolume(value)
                : null,
            onDone: () => services.commitVolume(ref.read(services.volume)),
          ),
        ),
      if (_numbered(entry, stage))
        _LevelText(
          space,
          !available
              ? noReading
              : muted
              ? 'Off'
              : percentText(space, '${(volume * 100).round()}'),
          _widest(space),
        ),
    ];
    return _LevelItem(
      space: space,
      onStep: (step) => stepVolume(ref, services, step),
      button: ModuleButton(
        scope: scope,
        item: id,
        label: view.label,
        group: !joined,
        popup: popup,
        onMiddle: mute,
        child: const SizedBox.shrink(),
      ),
      children: space.horizontal ? parts : parts.reversed.toList(),
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) =>
      const AudioModule().row(ref, services, strings);
}

/// Minutes and seconds, with hours when there are any.
String trackTime(Duration time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final rest = two(time.inSeconds % 60);
  return time.inHours > 0
      ? '${time.inHours}:${two(time.inMinutes % 60)}:$rest'
      : '${time.inMinutes}:$rest';
}

/// Where the track is, as a line to drag. It shows only with a track.
class PositionModule extends BarModule {
  const PositionModule()
    : super(
        'position',
        'Track position',
        Icons.linear_scale_rounded,
        leave: 1,
        popup: BarPopupKind.player,
      );

  static const _elapsed = BarPart('elapsed', 'Elapsed time'),
      _bar = BarPart('bar', 'Bar'),
      _total = BarPart('total', 'Total time');
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_elapsed, _bar, _total];

  /// What shows. Without a length there is only the time that has passed.
  ({bool elapsed, bool bar, bool total}) _shown(
    BarEntry entry,
    Duration length,
    int stage,
  ) {
    final known = length > Duration.zero;
    final bar = _bar.of(entry) && known;
    return (
      elapsed: _elapsed.of(entry) && (stage < 3 || !bar),
      bar: bar,
      total: _total.of(entry) && known && (stage < 2 || !bar),
    );
  }

  static String _widest(Duration length) =>
      trackTime(length > Duration.zero ? length : const Duration(minutes: 10))
          .replaceAll(RegExp(r'\d'), '0');

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    if (scope.player.view == null) return const [0];
    final length = ref.watch(
      scope.services.media.select((m) => m.value?.length ?? Duration.zero),
    );
    final space = scope.space, text = _LevelItem.text(space, _widest(length));
    return [
      for (var stage = 0; stage < 5; stage++)
        switch (_shown(entry, length, stage)) {
          (:final elapsed, :final bar, :final total) => _LevelItem.length(
            space,
            [
              if (elapsed) text,
              if (bar) _LevelItem.line(space, stage),
              if (total) text,
            ],
          ),
        },
    ];
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) => _Position(
    scope: scope,
    line: _LevelItem.line(scope.space, stage),
    shown: (length) => _shown(entry, length, stage),
    button: (tip) => ModuleButton(
      scope: scope,
      item: id,
      label: tip,
      group: !joined,
      popup: popup,
      onMiddle: () =>
          unawaited(ref.read(scope.services.mediaCommands).playPause()),
      child: const SizedBox.shrink(),
    ),
  );

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) =>
      const PlayerModule().row(ref, services, strings);
}

/// A level that a press or a drag sets.
class _LevelControl extends StatefulWidget {
  const _LevelControl({
    required this.scope,
    required this.value,
    required this.color,
    required this.label,
    required this.text,
    required this.onSet,
    this.onDone,
  });
  final BarScope scope;
  final double value;
  final Color color;
  final String label;

  /// What a value is called.
  final String Function(double value) text;
  final ValueChanged<double>? onSet;
  final VoidCallback? onDone;

  @override
  State<_LevelControl> createState() => _LevelControlState();
}

class _LevelControlState extends State<_LevelControl> {
  bool _hovered = false, _held = false;

  void _set(Offset at) {
    final size = context.size!;
    final share = widget.scope.space.horizontal
        ? at.dx / size.width
        : 1 - at.dy / size.height;
    widget.onSet?.call(share.clamp(0.0, 1.0));
    if (!_held) setState(() => _held = true);
  }

  void _done() {
    setState(() => _held = false);
    widget.onDone?.call();
  }

  static const _by = 0.05;

  /// Denial can be louder than 100%: a step up never lowers that.
  double _after(double by) =>
      (widget.value + by).clamp(0.0, max(1.0, by > 0 ? widget.value : 1.0));

  void _step(double by) {
    widget.onSet?.call(_after(by));
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final space = widget.scope.space, on = widget.onSet != null;
    final along = on && space.horizontal, up = on && !space.horizontal;
    return Semantics(
      container: true,
      slider: true,
      label: widget.label,
      value: widget.text(widget.value),
      onIncrease: on ? () => _step(_by) : null,
      onDecrease: on ? () => _step(-_by) : null,
      increasedValue: on ? widget.text(_after(_by)) : null,
      decreasedValue: on ? widget.text(_after(-_by)) : null,
      child: MouseRegion(
        cursor: on ? widget.scope.services.linkCursor : MouseCursor.defer,
        opaque: false,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: on ? HitTestBehavior.opaque : HitTestBehavior.translucent,
          // Two fingers on a touchpad are the wheel, not a drag.
          supportedDevices: const {
            PointerDeviceKind.mouse,
            PointerDeviceKind.touch,
            PointerDeviceKind.stylus,
            PointerDeviceKind.invertedStylus,
            PointerDeviceKind.unknown,
          },
          onTapDown: on ? (d) => _set(d.localPosition) : null,
          onTapUp: on ? (_) => _done() : null,
          onHorizontalDragUpdate: along ? (d) => _set(d.localPosition) : null,
          onHorizontalDragEnd: along ? (_) => _done() : null,
          onHorizontalDragCancel: along ? _cancel : null,
          onVerticalDragUpdate: up ? (d) => _set(d.localPosition) : null,
          onVerticalDragEnd: up ? (_) => _done() : null,
          onVerticalDragCancel: up ? _cancel : null,
          child: Padding(
            padding: space.around,
            child: SizedBox.expand(
              child: LevelLine(
                space: space,
                value: widget.value,
                color: widget.color,
                knob: on && (_hovered || _held),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _cancel() {
    if (_held && mounted) _done();
  }
}

class _Position extends ConsumerStatefulWidget {
  const _Position({
    required this.scope,
    required this.line,
    required this.shown,
    required this.button,
  });
  final BarScope scope;
  final double line;
  final ({bool elapsed, bool bar, bool total}) Function(Duration length) shown;
  final Widget Function(String tip) button;
  @override
  ConsumerState<_Position> createState() => _PositionState();
}

class _PositionState extends ConsumerState<_Position> {
  /// While somebody drags.
  double? _at;

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope, space = scope.space, services = scope.services;
    final media = ref.watch(services.media).value;
    final view = scope.player.view;
    if (view == null) return const SizedBox.shrink();
    final commands = ref.watch(services.mediaCommands);
    final length = media?.length ?? Duration.zero;
    final (:elapsed, :bar, :total) = widget.shown(length);
    final seeks = media != null && media.canSeek && length > Duration.zero;
    final widest = PositionModule._widest(length);
    return EverySecond(
      active: media?.playing ?? false,
      builder: (context) {
        final share = _at ?? trackShare(media);
        final now = _at != null
            ? length * _at!
            : media?.positionAt(DateTime.now()) ?? Duration.zero;
        return _LevelItem(
          space: space,
          // Without the time, which would be read out every second.
          button: widget.button('Track position\n${view.line}'),
          children: [
            if (elapsed) _LevelText(space, trackTime(now), widest),
            if (bar)
              _along(
                space,
                widget.line,
                _LevelControl(
                  scope: scope,
                  value: share ?? 0,
                  color: space.colors.ink,
                  label: 'Track position',
                  text: (value) =>
                      '${trackTime(length * value)} of ${trackTime(length)}',
                  onSet: seeks ? (value) => setState(() => _at = value) : null,
                  onDone: () {
                    final at = _at;
                    if (at == null) return;
                    setState(() => _at = null);
                    unawaited(commands.seek(length * at));
                  },
                ),
              ),
            if (total) _LevelText(space, trackTime(length), widest),
          ],
        );
      },
    );
  }
}

/// One line of text. When it is longer than its box and [moving], it passes
/// by, and waits a moment at its start each time.
///
/// A timer moves it one device pixel at a time. A ticker would ask the whole
/// shell for a frame at every refresh of the monitor, most of them with nothing
/// new, and also during the wait.
class MovingText extends StatefulWidget {
  const MovingText(
    this.text, {
    super.key,
    required this.style,
    required this.scaler,
    required this.pixel,
    required this.moving,
    this.edge,
  });
  final String text;
  final TextStyle style;
  final TextScaler scaler;
  final double pixel;
  final bool moving;

  /// The line around the glyphs when nothing is behind them.
  final Paint? edge;

  /// Pixels per second, between two rounds, and the wait at the start.
  static const speed = 30.0, space = 40.0;
  static const wait = Duration(seconds: 2);

  @override
  State<MovingText> createState() => MovingTextState();
}

class MovingTextState extends State<MovingText> {
  final _offset = ValueNotifier(0.0);
  Timer? _timer;
  TextPainter? _painter, _around;
  bool _hovered = false;

  @visibleForTesting
  bool get isMoving => _timer != null;

  TextPainter _paintOf(TextStyle style) => TextPainter(
    text: TextSpan(text: widget.text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: widget.scaler,
    maxLines: 1,
  )..layout();

  TextPainter get _line => _painter ??= _paintOf(widget.style);
  TextPainter? get _edge => widget.edge == null
      ? null
      : _around ??= _paintOf(
          // A style has a color or a paint, not both.
          widget.style.copyWith(foreground: widget.edge),
        );

  void _forget() {
    _painter?.dispose();
    _around?.dispose();
    _painter = _around = null;
  }

  /// The pointer holds the text where it is.
  void _hover(bool value) {
    _hovered = value;
    if (value) _hold();
    setState(() {});
  }

  void _hold() {
    _timer?.cancel();
    _timer = null;
  }

  /// Waits at the start, and then takes a step for each device pixel.
  void _go() {
    _hold();
    void run() => _timer = Timer.periodic(
      Duration(microseconds: (widget.pixel / MovingText.speed * 1e6).round()),
      (_) => _step(),
    );
    if (_offset.value > 0) return run();
    _timer = Timer(MovingText.wait, run);
  }

  void _step() {
    final at = _offset.value + widget.pixel;
    if (at >= _line.width + MovingText.space) {
      _offset.value = 0;
      return _go();
    }
    _offset.value = at;
  }

  void _follow(bool moves) {
    if (moves && _hovered) return;
    if (moves == isMoving && (moves || _offset.value == 0)) return;
    if (moves) {
      // After the pointer left, from where it was.
      _go();
    } else {
      _hold();
      // The next build shows it, and this can run in one.
      _offset.value = 0;
    }
  }

  @override
  void didUpdateWidget(MovingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.scaler != widget.scaler ||
        oldWidget.edge?.color != widget.edge?.color) {
      _forget();
      if (oldWidget.text != widget.text) {
        _offset.value = 0;
        if (isMoving) _go();
      }
    }
    if (isMoving && oldWidget.pixel != widget.pixel) _go();
  }

  @override
  void dispose() {
    _hold();
    _forget();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        liquidMotionReducedOf(context);
    // Out of sight it stands still.
    final shown = TickerMode.valuesOf(context).enabled;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final moves = widget.moving && !still && shown && _line.width > width;
        if (_line.width > width && !moves) {
          _follow(false);
          Widget line(TextStyle style) => Text(
            widget.text,
            style: style,
            textScaler: widget.scaler,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          );
          return Stack(
            children: [
              if (widget.edge case final edge?)
                ExcludeSemantics(
                  child: line(widget.style.copyWith(foreground: edge)),
                ),
              line(widget.style),
            ],
          );
        }
        _follow(moves);
        return MouseRegion(
          opaque: false,
          onEnter: (_) => _hover(true),
          onExit: (_) => _hover(false),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size(width, _line.height.ceilToDouble()),
              painter: _MovingPainter(_line, _edge, _offset, moves),
            ),
          ),
        );
      },
    );
  }
}

class _MovingPainter extends CustomPainter {
  _MovingPainter(this.line, this.edge, this.offset, this.repeat)
    : super(repaint: offset);
  final TextPainter line;
  final TextPainter? edge;
  final ValueListenable<double> offset;
  final bool repeat;

  void _draw(Canvas canvas, double at) {
    edge?.paint(canvas, Offset(at, 0));
    line.paint(canvas, Offset(at, 0));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (!repeat) return _draw(canvas, 0);
    canvas.clipRect(Offset.zero & size);
    _draw(canvas, -offset.value);
    final next = line.width + MovingText.space - offset.value;
    if (next < size.width) _draw(canvas, next);
  }

  @override
  bool shouldRepaint(_MovingPainter old) =>
      !identical(old.line, line) ||
      !identical(old.edge, edge) ||
      old.repeat != repeat;
}
