// SPDX-License-Identifier: GPL-3.0-only
/// The stage of the Media panel: the cover, with ropes that swing with the
/// music or without them, and next to it the player or the month.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../media.dart' show trackShare;
import '../modules/button.dart' show motion;
import '../panel_model.dart';
import '../smooth.dart';
import '../state/play_modes.dart';
import '../state/sound_levels.dart';
import 'calendar.dart';
import 'cover_view.dart';
import 'parts.dart';
import 'player_card.dart' show trackTime;
import 'ropes.dart';
import 'updates_card.dart' show blockScale;

/// How high the stage is.
const stageHeight = 316.0;

/// The ropes around the cover, and the same around the note without music.
const _field = 300.0, _noteField = 216.0;
const _note = 132.0, _noteAlone = 168.0;

/// One content in the place of another. The room stays the same.
class StageSwap extends StatelessWidget {
  const StageSwap({super.key, required this.child});

  /// Another key is another content.
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: motion(context, 240),
    switchInCurve: const Interval(0.2, 1),
    switchOutCurve: const Interval(0.5, 1),
    layoutBuilder: (now, before) => Stack(
      fit: StackFit.expand,
      children: [
        for (final old in before)
          ExcludeFocus(
            key: old.key,
            child: IgnorePointer(child: ExcludeSemantics(child: old)),
          ),
        ?now,
      ],
    ),
    child: child,
  );
}

class MediaBlock extends ConsumerStatefulWidget {
  const MediaBlock({
    super.key,
    required this.wide,
    required this.month,
    required this.calendar,
  });

  /// The two parts are side by side, and not one under the other.
  final bool wide;

  /// Whether the month is open, and whether there is one at all.
  final bool month, calendar;
  @override
  ConsumerState<MediaBlock> createState() => _MediaBlockState();
}

class _MediaBlockState extends ConsumerState<MediaBlock> {
  /// The menu is in the place of the player.
  bool _menu = false;
  final _close = FocusNode(debugLabel: 'Close the player menu'),
      _main = FocusNode(debugLabel: 'Play or pause');

  /// The title comes from the side of the track: 1 is the right.
  double _from = 1;

  /// While somebody drags the progress.
  double? _at;
  bool _hovered = false;

  /// The power is known. What that first answer changes is not a movement.
  bool _known = false, _sudden = false;
  MprisPlaybackState? _media;

  // What moves, and the sound.
  final _moving = RopeMotion();
  RopesPainter? _ropes;
  SoundLevels? _levels;
  bool _ticks = false, _moves = false;

  void _hear(SoundLevels? levels) {
    if (identical(levels, _levels)) return;
    // The reading before may be gone already, and then this does nothing.
    _levels?.removeListener(_take);
    _levels = levels?..addListener(_take);
  }

  void _take() {
    final sound = _levels!;
    // First the mode: what was heard before the change does not count.
    _follow();
    if (!sound.quiet) _moving.hear(sound.bands);
  }

  void _follow() => _moving.set(
    !_moves
        ? RopeMode.hidden
        : _levels?.quiet ?? true
        ? RopeMode.sway
        : RopeMode.music,
    ticks: _ticks,
  );

  @override
  void dispose() {
    _levels?.removeListener(_take);
    _moving.dispose();
    _close.dispose();
    _main.dispose();
    super.dispose();
  }

  double? _share() => _at ?? trackShare(_media);

  void _open(bool menu) {
    if (_menu == menu) return;
    setState(() => _menu = menu);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (menu ? _close : _main).requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = ShellServicesScope.of(context);
    final state = ref.watch(services.media).value;
    final media = state != null && state.available ? state : null;
    _media = media;
    if (media == null) _menu = false;
    final playing = media?.playing ?? false;

    // The ropes are there only when they can move.
    final wanted =
        ref.watch(shellSettingsProvider.select(movingRopesOption.read)) &&
        !MediaQuery.disableAnimationsOf(context);
    // Until it is known that power is not short they only keep their room.
    final saves = wanted ? ref.watch(savingPowerProvider).value : true;
    final roped = wanted && saves != true;
    _sudden = !_known;
    _known = saves != null;
    final seen = TickerMode.valuesOf(context).enabled;
    _moves = roped && saves == false && seen;
    _ticks = playing && seen && !_menu && !widget.month;
    _hear(
      _moves && playing && ref.watch(soundSourceProvider) != null
          ? ref.watch(soundLevelsProvider)
          : null,
    );
    _follow();

    final high = stageHeight * blockScale(context);
    final commands = ref.watch(services.mediaCommands);
    final strings = services.strings(context);
    final left = SizedBox(
      height: high,
      child: StageSwap(
        child: KeyedSubtree(
          key: ValueKey(media == null),
          child: media == null
              ? _nothing(context, roped)
              : Center(child: _cover(context, roped, media, commands)),
        ),
      ),
    );
    final Widget? child = media != null && _menu
        ? _PlayerMenu(media: media, close: _close, onClose: () => _open(false))
        : media != null && !widget.month
        ? _player(context, media, commands, strings)
        : widget.calendar
        ? _month(context, media, commands, strings)
        : null;
    final right = child == null
        ? null
        : SizedBox(
            height: high,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: StageSwap(
                child: Center(
                  key: ValueKey((media == null, _menu, widget.month)),
                  // Many players, for one, do not fit.
                  child: SingleChildScrollView(child: child),
                ),
              ),
            ),
          );
    return CallbackShortcuts(
      bindings: media == null
          ? const {}
          : {
              const SingleActivator(LogicalKeyboardKey.f10, shift: true): () =>
                  _open(true),
              const SingleActivator(LogicalKeyboardKey.contextMenu): () =>
                  _open(true),
            },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        // Without a player, the panel around it takes the press.
        onSecondaryTap: media == null ? null : () => _open(!_menu),
        onLongPress: media == null || _menu ? null : () => _open(true),
        child: right == null
            ? left
            : widget.wide
            ? Row(
                children: [
                  SizedBox(width: panelLeft, child: left),
                  const SizedBox(width: panelGap),
                  Expanded(child: right),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  left,
                  const SizedBox(height: panelGap),
                  right,
                ],
              ),
      ),
    );
  }

  /// [child] with the ropes around it, which are not there when they cannot
  /// move. There is one painter while its colors and measures are the same.
  Widget _around(double field, double cover, {required Widget child}) {
    final colors = PopupLook.of(context).panel!.ropes;
    final pixel = 1 / MediaQuery.devicePixelRatioOf(context);
    var painter = _ropes;
    if (!_moves) {
      painter = _ropes = null;
    } else if (painter == null ||
        painter.cover != cover ||
        painter.pixel != pixel ||
        !listEquals(painter.colors, colors)) {
      painter = _ropes = RopesPainter(
        moving: _moving,
        cover: cover,
        colors: colors,
        pixel: pixel,
      );
    }
    return SizedBox.square(
      dimension: field,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (painter != null)
            RepaintBoundary(
              child: CustomPaint(size: Size.square(field), painter: painter),
            ),
          KeyedSubtree(key: const ValueKey('cover'), child: child),
        ],
      ),
    );
  }

  /// The size follows whether there are ropes.
  Widget _grown(double size, ValueWidgetBuilder<double> builder) =>
      TweenAnimationBuilder(
        tween: Tween<double>(end: size),
        duration: _sudden ? Duration.zero : motion(context, 240),
        curve: Curves.easeOutCubic,
        builder: builder,
      );

  Widget _nothing(BuildContext context, bool roped) {
    final look = PopupLook.of(context), colors = look.colors;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _around(
          _noteField,
          _note,
          child: _grown(
            roped ? _note : _noteAlone,
            (_, size, _) => DecoratedBox(
              decoration: SmoothBox(
                shape: BoxShape.circle,
                color: colors.text.withValues(alpha: 0.10),
              ),
              child: SizedBox.square(
                dimension: size,
                child: Icon(
                  Icons.music_note_rounded,
                  size: 64,
                  color: colors.dim,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        MergeSemantics(
          child: Column(
            children: [
              Text(
                'Nothing playing',
                style: look.head.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Start a song in any player.',
                style: look.body.copyWith(color: colors.dim),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ],
    );
  }

  VoidCallback? _toggle(MprisPlaybackState media, MediaCommands commands) =>
      (media.playing ? media.canPause : media.canPlay)
      ? () => unawaited(commands.playPause())
      : null;

  Widget _cover(
    BuildContext context,
    bool roped,
    MprisPlaybackState media,
    MediaCommands commands,
  ) {
    final toggle = _toggle(media, commands);
    return _around(
      _field,
      coverSize,
      child: RepaintBoundary(
        child: MouseRegion(
          cursor: toggle == null ? MouseCursor.defer : SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          // The button does the same for the keyboard and for a screen reader.
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onTap: toggle,
            child: _grown(
              roped ? coverSize : coverAlone,
              (context, size, _) => RoundCover(
                url: media.artUrl,
                size: size,
                child: AnimatedOpacity(
                  opacity: _hovered && toggle != null ? 1 : 0,
                  duration: motion(context, 100),
                  child: DecoratedBox(
                    decoration: const SmoothBox(
                      shape: BoxShape.circle,
                      color: Color(0x8c000000),
                    ),
                    child: Icon(
                      media.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: size * .36,
                      color: const Color(0xffffffff),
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

  /// The largest size in which [title] is one line, or two of the small one.
  static const _large = 42.0, _smaller = 30.0;
  bool _fits(BuildContext context, String title, TextStyle style, double w) {
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout(maxWidth: w);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    return fits;
  }

  Widget _title(BuildContext context, MprisPlaybackState media, bool small) {
    final look = PopupLook.of(context);
    final title = media.title.isEmpty ? media.identity : media.title;
    final under = media.artistLabel;
    final key = ValueKey((title, under)), from = _from;
    final artist = look.title.copyWith(
      fontSize: small ? 13 : 17,
      color: look.panel!.artist,
      fontWeight: FontWeight.w500,
    );
    return AnimatedSwitcher(
      duration: motion(context, 320),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: const Interval(0.5, 1),
      layoutBuilder: (now, before) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [...before, ?now],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: child.key != key
            ? child
            : AnimatedBuilder(
                animation: animation,
                builder: (_, child) => Transform.translate(
                  offset: Offset(12 * from * (1 - animation.value), 0),
                  child: child,
                ),
                child: child,
              ),
      ),
      child: Column(
        key: key,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (small)
            Text(
              title,
              style: look.title.copyWith(fontSize: 16),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                final style = look.head.copyWith(
                  fontSize: _large,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                );
                final one = _fits(context, title, style, box.maxWidth);
                return Text(
                  title,
                  style: one ? style : style.copyWith(fontSize: _smaller),
                  maxLines: one ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                );
              },
            ),
          if (under.isNotEmpty) ...[
            if (!small) const SizedBox(height: 2),
            Text(
              under,
              style: artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }

  /// Previous, play and next, with the space between them.
  List<Widget> _keys(
    BuildContext context,
    MprisPlaybackState media,
    MediaCommands commands,
    ShellStrings strings, {
    required double play,
    required double side,
    required double icon,
    required double gap,
  }) {
    final colors = PopupLook.of(context).colors;
    return [
      PopupIconButton(
        Icons.skip_previous_rounded,
        strings.mediaPrevious,
        size: side,
        iconSize: icon,
        onTap: media.canGoPrevious
            ? () {
                _from = -1;
                unawaited(commands.previous());
              }
            : null,
      ),
      SizedBox(width: gap),
      _PlayButton(
        playing: media.playing,
        label: media.playing ? strings.mediaPause : strings.mediaPlay,
        color: colors.mark,
        icon: colors.onMark,
        size: play,
        node: _main,
        onTap: _toggle(media, commands),
      ),
      SizedBox(width: gap),
      PopupIconButton(
        Icons.skip_next_rounded,
        strings.mediaNext,
        size: side,
        iconSize: icon,
        onTap: media.canGoNext
            ? () {
                _from = 1;
                unawaited(commands.next());
              }
            : null,
      ),
    ];
  }

  /// The month, under the song when there is one.
  Widget _month(
    BuildContext context,
    MprisPlaybackState? media,
    MediaCommands commands,
    ShellStrings strings,
  ) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: MonthView.width),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (media != null) ...[
          Row(
            children: [
              const SizedBox(width: 12),
              Expanded(child: _title(context, media, true)),
              const SizedBox(width: 8),
              ..._keys(
                context,
                media,
                commands,
                strings,
                play: 44,
                side: 40,
                icon: 24,
                gap: 4,
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        MonthView(row: media == null ? 34 : 31),
      ],
    ),
  );

  Widget _player(
    BuildContext context,
    MprisPlaybackState media,
    MediaCommands commands,
    ShellStrings strings,
  ) {
    final look = PopupLook.of(context), scale = blockScale(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DecoratedBox(
          decoration: SmoothBox(
            borderRadius: BorderRadius.circular(13 * scale),
            color: look.colors.text.withValues(alpha: 0.10),
          ),
          child: SizedBox(
            height: 26 * scale,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Center(
                widthFactor: 1,
                child: Text(
                  media.identity.isEmpty ? 'Player' : media.identity,
                  style: look.note.copyWith(
                    color: look.colors.text,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _title(context, media, false),
        const SizedBox(height: 22),
        RepaintBoundary(child: _line(context, media, commands)),
        const SizedBox(height: 10),
        Row(
          children: [
            _ModeKey(media.serviceName, repeat: false),
            const Spacer(),
            ..._keys(
              context,
              media,
              commands,
              strings,
              play: 64,
              side: 48,
              icon: 32,
              gap: 14,
            ),
            const Spacer(),
            _ModeKey(media.serviceName, repeat: true),
          ],
        ),
      ],
    );
  }

  /// The progress, and under it the time and the length.
  Widget _line(
    BuildContext context,
    MprisPlaybackState media,
    MediaCommands commands,
  ) {
    final look = PopupLook.of(context), colors = look.colors;
    final timed = media.length > Duration.zero, clock = _moving.clock;
    return Column(
      children: [
        SizedBox(
          height: 20,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: TrackPainter(
                  clock: clock,
                  share: _share,
                  at: _at,
                  on: colors.mark,
                  off: colors.text.withValues(alpha: 0.22),
                  pixel: 1 / MediaQuery.devicePixelRatioOf(context),
                ),
              ),
              if (timed)
                ListenableBuilder(
                  listenable: clock,
                  builder: (_, _) => _Seek(
                    value: _share() ?? 0,
                    length: media.length,
                    color: colors.mark,
                    onChanged: media.canSeek
                        ? (value) => setState(() => _at = value)
                        : null,
                    onDone: (value) {
                      setState(() => _at = null);
                      unawaited(commands.seek(media.length * value));
                    },
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        // Its height stays for a player that tells no time.
        Row(
          children: [
            ListenableBuilder(
              listenable: clock,
              builder: (_, _) => Text(
                timed ? trackTime(media.length * (_share() ?? 0)) : '',
                style: look.note,
              ),
            ),
            const Spacer(),
            Text(timed ? trackTime(media.length) : '', style: look.note),
          ],
        ),
      ],
    );
  }
}

/// Shuffle or repeat. Its room stays when the player does not offer it.
class _ModeKey extends ConsumerWidget {
  const _ModeKey(this.player, {required this.repeat});
  final String player;
  final bool repeat;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PopupLook.of(context).colors;
    final modes = ref.watch(playModesProvider(player));
    PlayModesReading reading() => ref.read(playModesProvider(player).notifier);
    if ((repeat ? modes.repeat : modes.shuffle) == null) {
      return const SizedBox.square(dimension: 40);
    }
    final on = repeat ? modes.repeat != PlayRepeat.none : modes.shuffle!;
    final label = !repeat
        ? 'Shuffle'
        : switch (modes.repeat!) {
            PlayRepeat.none => 'Repeat: off',
            PlayRepeat.playlist => 'Repeat: everything',
            PlayRepeat.track => 'Repeat: this song',
          };
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 500),
      child: Press(
        onTap: () => unawaited(
          repeat ? reading().nextRepeat() : reading().toggleShuffle(),
        ),
        label: label,
        toggled: repeat ? null : on,
        radius: 20,
        // Not the color of the icon alone.
        color: on ? colors.block : null,
        child: SizedBox.square(
          dimension: 40,
          child: Icon(
            !repeat
                ? Icons.shuffle_rounded
                : modes.repeat == PlayRepeat.track
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            size: 20,
            color: on ? colors.ink : colors.dim,
          ),
        ),
      ),
    );
  }
}

/// Which player, and the order of its songs.
class _PlayerMenu extends ConsumerWidget {
  const _PlayerMenu({
    required this.media,
    required this.close,
    required this.onClose,
  });
  final MprisPlaybackState media;
  final FocusNode close;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context);
    final services = ShellServicesScope.of(context);
    final commands = ref.watch(services.mediaCommands);
    final players = ref.watch(services.mediaPlayers).value ?? const [];
    final modes = ref.watch(playModesProvider(media.serviceName));
    PlayModesReading reading() =>
        ref.read(playModesProvider(media.serviceName).notifier);
    const missing = 'This player does not offer it';
    return CallbackShortcuts(
      // Before the panel, which would close.
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onClose},
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    media.identity.isEmpty ? 'Player' : media.identity,
                    style: look.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              Press(
                onTap: onClose,
                focusNode: close,
                label: 'Close the player menu',
                child: SizedBox.square(
                  dimension: 40,
                  child: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: look.colors.text,
                  ),
                ),
              ),
            ],
          ),
          if (players.length > 1)
            for (final other in players)
              PopupRow(
                icon: other.playing
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                label: other.identity,
                note: other.title.isEmpty ? null : other.title,
                selected: other.serviceName == media.serviceName,
                onTap: () {
                  onClose();
                  unawaited(commands.choosePlayer(other.serviceName));
                },
              ),
          PopupRow(
            icon: Icons.shuffle_rounded,
            label: 'Shuffle',
            note: modes.shuffle == null ? missing : null,
            value: switch (modes.shuffle) {
              null => null,
              true => 'On',
              false => 'Off',
            },
            height: 40,
            onTap: modes.shuffle == null
                ? null
                : () => unawaited(reading().toggleShuffle()),
          ),
          PopupRow(
            icon: modes.repeat == PlayRepeat.track
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            label: 'Repeat',
            note: modes.repeat == null ? missing : null,
            value: switch (modes.repeat) {
              null => null,
              PlayRepeat.none => 'Off',
              PlayRepeat.playlist => 'Everything',
              PlayRepeat.track => 'This song',
            },
            height: 40,
            onTap: modes.repeat == null
                ? null
                : () => unawaited(reading().nextRepeat()),
          ),
        ],
      ),
    );
  }
}

/// Round when it is paused, and nearly square while it plays.
class _PlayButton extends StatefulWidget {
  const _PlayButton({
    required this.playing,
    required this.label,
    required this.color,
    required this.icon,
    required this.onTap,
    required this.size,
    this.node,
  });
  final double size;
  final FocusNode? node;
  final bool playing;
  final String label;
  final Color color, icon;
  final VoidCallback? onTap;
  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> {
  bool _down = false;

  void _press(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return Tooltip(
      message: widget.label,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 500),
      child: Listener(
        onPointerDown: (_) => _press(on),
        onPointerUp: (_) => _press(false),
        onPointerCancel: (_) => _press(false),
        child: AnimatedScale(
          scale: _down ? 0.92 : 1,
          duration: motion(context, _down ? 80 : 160),
          child: Press(
            onTap: widget.onTap,
            label: widget.label,
            color: widget.color.withValues(alpha: on ? 1 : 0.38),
            focusNode: widget.node,
            radius: widget.size * (widget.playing ? .32 : .5),
            change: widget.playing ? 240 : 200,
            child: SizedBox.square(
              dimension: widget.size,
              child: Icon(
                widget.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                size: widget.size * .54,
                color: widget.icon,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Moves to another place in the track. The line under it is what is seen.
class _Seek extends StatelessWidget {
  const _Seek({
    required this.value,
    required this.length,
    required this.color,
    required this.onChanged,
    required this.onDone,
  });
  final double value;
  final Duration length;
  final Color color;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double> onDone;

  @override
  Widget build(BuildContext context) => SliderTheme(
    data: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: Colors.transparent,
      inactiveTrackColor: Colors.transparent,
      disabledActiveTrackColor: Colors.transparent,
      disabledInactiveTrackColor: Colors.transparent,
      thumbShape: SliderComponentShape.noThumb,
      // Shows where the keyboard is.
      overlayColor: color.withValues(alpha: 0.22),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
      padding: EdgeInsets.zero,
    ),
    child: MergeSemantics(
      child: Semantics(
        label: 'Track position',
        child: Slider(
          value: value.clamp(0, 1),
          onChanged: onChanged,
          onChangeEnd: onDone,
          semanticFormatterCallback: (value) => trackTime(length * value),
        ),
      ),
    ),
  );
}
