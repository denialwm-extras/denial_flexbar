// SPDX-License-Identifier: GPL-3.0-only
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'parts.dart';

/// The volume, where the sound goes, the apps that play and the microphone.
class SoundCard extends ConsumerWidget {
  const SoundCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final available = ref.watch(services.volumeAvailable);
    final muted = ref.watch(services.muted);
    final devices = ref.watch(audioDevicesProvider);
    final apps = ref.watch(appAudioProvider);
    final microphone = ref.watch(microphonesProvider);
    final outputs = [
      for (final device in devices.devices)
        if (device.available) device,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PopupHead('Sound'),
        PopupPanel(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: _Level(
            name: 'volume',
            icon: muted || !available
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            value: ref.watch(services.volume),
            muted: muted,
            onMute: available ? () => services.setMuted(!muted) : null,
            onChanged: !available
                ? null
                : (value) => services
                    ..beginVolumeInteraction()
                    ..setVolume(value),
            onDone: services.commitVolume,
          ),
        ),
        if (!available) const PopupLabel('No output device'),
        if (outputs.length > 1) ...[
          const PopupLabel('Output'),
          for (final device in outputs)
            PopupRow(
              icon: device.active
                  ? Icons.check_circle_rounded
                  : Icons.speaker_rounded,
              label: device.description.isEmpty
                  ? device.name
                  : device.description,
              selected: device.active,
              onTap: devices.changing || device.active
                  ? null
                  : () => ref
                        .read(audioDevicesProvider.notifier)
                        .select(device.name),
              trailing: const SizedBox.shrink(),
            ),
        ],
        if (apps.streams.isNotEmpty) ...[
          const PopupLabel('Apps'),
          for (final stream in apps.streams)
            _Stream(key: ValueKey(stream.id), stream: stream),
        ],
        if (microphone != null) ...[
          const PopupLabel('Microphone'),
          PopupPanel(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: _Level(
              name: 'microphone',
              icon: microphone.muted
                  ? Icons.mic_off_rounded
                  : Icons.mic_rounded,
              value: microphone.level,
              muted: microphone.muted,
              onMute: () => ref
                  .read(microphonesProvider.notifier)
                  .setMuted(!microphone.muted),
              onChanged: ref.read(microphonesProvider.notifier).setLevel,
            ),
          ),
        ],
        if (devices.error ?? apps.error case final error?) PopupError(error),
      ],
    );
  }
}

class _Stream extends ConsumerWidget {
  const _Stream({super.key, required this.stream});
  final AppAudioStream stream;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context);
    final audio = ref.read(appAudioProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, top: 4),
          child: Text(
            stream.name,
            style: look.body,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        _Level(
          name: stream.name,
          icon: stream.muted
              ? Icons.volume_off_rounded
              : Icons.volume_up_rounded,
          value: stream.level,
          muted: stream.muted,
          onMute: () => audio.setMuted(stream.id, !stream.muted),
          onChanged: (value) => audio.setVolume(stream.id, value),
          onDone: (value) => audio.commitVolume(stream.id, value),
        ),
      ],
    );
  }
}

class _Level extends StatelessWidget {
  const _Level({
    required this.name,
    required this.icon,
    required this.value,
    required this.muted,
    required this.onMute,
    required this.onChanged,
    this.onDone,
  });
  final String name;
  final IconData icon;
  final double value;
  final bool muted;
  final VoidCallback? onMute;
  final ValueChanged<double>? onChanged, onDone;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      PopupIconButton(
        icon,
        '${muted ? 'Unmute' : 'Mute'} $name',
        onTap: onMute,
      ),
      Expanded(
        child: PopupSlider(
          value: value,
          label: name,
          onChanged: onChanged,
          onDone: onDone,
        ),
      ),
      SizedBox(
        width: 42,
        child: Text(
          '${(value * 100).round()}%',
          style: PopupLook.of(context).note,
          textAlign: TextAlign.end,
        ),
      ),
      const SizedBox(width: 6),
    ],
  );
}
