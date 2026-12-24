// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../media.dart';
import 'parts.dart';

class PlayerCard extends ConsumerWidget {
  const PlayerCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final strings = services.strings(context);
    final look = PopupLook.of(context);
    final media = ref.watch(services.media).value;
    final commands = ref.watch(services.mediaCommands);
    final players = ref.watch(services.mediaPlayers).value ?? const [];
    if (media == null || !media.available) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'Nothing is playing',
          style: look.note,
          textAlign: TextAlign.center,
        ),
      );
    }
    PopupIconButton button(
      IconData icon,
      String label,
      bool on,
      Future<void> Function() action, {
      bool main = false,
    }) => PopupIconButton(
      icon,
      label,
      onTap: on ? () => unawaited(action()) : null,
      size: main ? 56 : 44,
      iconSize: main ? 30 : 24,
      main: main,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Cover(url: media.artUrl, size: 112, radius: look.card),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    media.title.isEmpty ? media.identity : media.title,
                    style: look.head,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (media.artistLabel.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      media.artistLabel,
                      style: look.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (media.album.isNotEmpty)
                    Text(
                      media.album,
                      style: look.note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
              ),
            ),
          ],
        ),
        if (media.length > Duration.zero) ...[
          const SizedBox(height: 10),
          _Position(media: media, onSeek: commands.seek),
        ],
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            button(
              Icons.skip_previous_rounded,
              strings.mediaPrevious,
              media.canGoPrevious,
              commands.previous,
            ),
            const SizedBox(width: 12),
            button(
              media.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              media.playing ? strings.mediaPause : strings.mediaPlay,
              media.playing ? media.canPause : media.canPlay,
              commands.playPause,
              main: true,
            ),
            const SizedBox(width: 12),
            button(
              Icons.skip_next_rounded,
              strings.mediaNext,
              media.canGoNext,
              commands.next,
            ),
          ],
        ),
        if (players.length > 1) ...[
          const PopupLabel('Player'),
          for (final player in players)
            PopupRow(
              icon: player.playing
                  ? Icons.play_arrow_rounded
                  : Icons.pause_rounded,
              label: player.identity,
              note: player.title.isEmpty ? null : player.title,
              selected: player.serviceName == media.serviceName,
              onTap: () => unawaited(commands.choosePlayer(player.serviceName)),
            ),
        ],
      ],
    );
  }
}

/// "3:56", with the hours of a long one.
String trackTime(Duration at) {
  String two(int value) => '${value % 60}'.padLeft(2, '0');
  return at.inHours > 0
      ? '${at.inHours}:${two(at.inMinutes)}:${two(at.inSeconds)}'
      : '${at.inMinutes}:${two(at.inSeconds)}';
}

class _Position extends StatefulWidget {
  const _Position({required this.media, required this.onSeek});
  final MprisPlaybackState media;
  final Future<void> Function(Duration) onSeek;
  @override
  State<_Position> createState() => _PositionState();
}

class _PositionState extends State<_Position> {
  /// While somebody drags.
  double? _at;

  @override
  Widget build(BuildContext context) {
    final media = widget.media, note = PopupLook.of(context).note;
    return EverySecond(
      active: media.playing,
      builder: (context) {
        final share = _at ?? trackShare(media) ?? 0;
        return Column(
          children: [
            PopupSlider(
              value: share,
              label: 'Track position',
              text: (value) => trackTime(media.length * value),
              onChanged: media.canSeek
                  ? (value) => setState(() => _at = value)
                  : null,
              onDone: (value) {
                setState(() => _at = null);
                unawaited(widget.onSeek(media.length * value));
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(trackTime(media.length * share), style: note),
                  Text(trackTime(media.length), style: note),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
