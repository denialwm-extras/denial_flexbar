// SPDX-License-Identifier: GPL-3.0-only
/// What each module says, without how it looks. The looks draw only from
/// these.
library;

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_sdk/system.dart';
import 'package:material_ui/material_ui.dart';

/// Shown in place of a number that has no reading.
const noReading = '–';

/// One icon with an optional short text.
@immutable
class StatusView {
  const StatusView({
    required this.icon,
    required this.label,
    this.text,
    this.level,
    this.badge = 0,
    this.warning = false,
    this.off = false,
  });

  final IconData icon;

  /// The whole state in words, for the tooltip and for screen readers.
  final String label;
  final String? text;

  /// From 0 to 1, for a state with an amount.
  final double? level;
  final int badge;

  /// Needs attention. The icon says it too, not only the color.
  final bool warning;

  /// Turned off or not connected.
  final bool off;

  @override
  bool operator ==(Object other) =>
      other is StatusView &&
      other.icon == icon &&
      other.label == label &&
      other.text == text &&
      other.level == level &&
      other.badge == badge &&
      other.warning == warning &&
      other.off == off;
  @override
  int get hashCode =>
      Object.hash(icon, label, text, level, badge, warning, off);
}

StatusView batteryView(BatteryStatus battery, ShellStrings strings) {
  final capacity = battery.capacity!;
  final low = capacity <= 20 && !battery.charging && !battery.held;
  return StatusView(
    icon: battery.charging
        ? Icons.battery_charging_full_rounded
        : battery.held
        ? Icons.power_rounded
        : low
        ? Icons.battery_alert_rounded
        : switch (capacity) {
            >= 95 => Icons.battery_full_rounded,
            >= 80 => Icons.battery_6_bar_rounded,
            >= 65 => Icons.battery_5_bar_rounded,
            >= 50 => Icons.battery_4_bar_rounded,
            >= 35 => Icons.battery_3_bar_rounded,
            _ => Icons.battery_2_bar_rounded,
          },
    label: '${strings.batteryTitle}: ${battery.label}',
    text: strings.numberValue(capacity),
    level: capacity / 100,
    warning: low,
  );
}

StatusView audioView({
  required double volume,
  required bool available,
  required bool muted,
  required ShellStrings strings,
}) {
  final title = strings.volumeTitle;
  if (!available) {
    return StatusView(
      icon: Icons.volume_off_rounded,
      label: '$title: no output device',
      text: noReading,
      off: true,
    );
  }
  final percent = (volume * 100).round();
  return StatusView(
    icon: muted
        ? Icons.volume_off_rounded
        : percent == 0
        ? Icons.volume_mute_rounded
        : percent < 50
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded,
    label: '$title: $percent%${muted ? ', muted' : ''}',
    text: strings.numberValue(percent),
    level: volume.clamp(0.0, 1.0),
    off: muted,
  );
}

StatusView networkView(NetworkSnapshot network, ShellStrings strings) {
  final wifi = network.networks.where((n) => n.connected).firstOrNull;
  final status = network.status;
  final linked = switch (status) {
    NetworkConnectivityStatus.local ||
    NetworkConnectivityStatus.limited ||
    NetworkConnectivityStatus.captivePortal ||
    NetworkConnectivityStatus.online => true,
    _ => false,
  };
  if (status == NetworkConnectivityStatus.connecting) {
    return const StatusView(
      icon: Icons.sync_rounded,
      label: 'Network: connecting',
      off: true,
    );
  }
  if (!linked) {
    return StatusView(
      icon: wifi == null && network.wirelessEnabled
          ? Icons.signal_wifi_statusbar_null_rounded
          : Icons.signal_wifi_off_rounded,
      label: 'Network: ${strings.notConnected}',
      off: true,
    );
  }
  final problem = switch (status) {
    NetworkConnectivityStatus.captivePortal => ', sign-in needed',
    NetworkConnectivityStatus.online => '',
    _ => ', no internet',
  };
  return StatusView(
    icon: wifi == null
        ? Icons.lan_rounded
        : problem.isNotEmpty
        ? Icons.signal_wifi_statusbar_connected_no_internet_4_rounded
        : wifi.strength >= 65
        ? Icons.network_wifi_rounded
        : wifi.strength >= 35
        ? Icons.network_wifi_2_bar_rounded
        : Icons.network_wifi_1_bar_rounded,
    label:
        '${wifi == null ? 'Network: wired' : '${strings.wifiTitle}: '
                  '${wifi.ssid}, ${wifi.strength}%'}$problem',
    warning: problem.isNotEmpty,
  );
}

StatusView bluetoothView(BluetoothState bluetooth) {
  if (!bluetooth.powered) {
    return const StatusView(
      icon: Icons.bluetooth_disabled_rounded,
      label: 'Bluetooth: off',
      off: true,
    );
  }
  final names = [
    for (final device in bluetooth.devices)
      if (device.connected) device.name,
  ];
  return StatusView(
    icon: names.isEmpty
        ? Icons.bluetooth_rounded
        : Icons.bluetooth_connected_rounded,
    label: 'Bluetooth: ${names.isEmpty ? 'on' : names.join(', ')}',
  );
}

StatusView notificationsView({required int unread, required bool silent}) =>
    StatusView(
      icon: silent
          ? Icons.notifications_off_rounded
          : unread > 0
          ? Icons.notifications_active_rounded
          : Icons.notifications_none_rounded,
      label:
          'Notifications: ${unread == 0 ? 'none unread' : '$unread unread'}'
          '${silent ? ', do not disturb' : ''}',
      badge: unread,
      off: silent,
    );

/// One meter with its last readings.
@immutable
class MeterView {
  const MeterView({
    required this.name,
    required this.series,
    this.icon = Icons.memory_rounded,
  });

  /// Short, as on the bar: CPU, GPU, RAM.
  final String name;
  final LoadSeries series;

  /// In the place of the name on a bar that is too narrow for it.
  final IconData icon;

  int? get percent => switch (series.current) {
    final value? when value.isFinite => (value * 100).round().clamp(0, 100),
    _ => null,
  };
  bool get high => (percent ?? 0) >= 90;
  String? get temperature => switch (series.temperatureC) {
    final value? when value.isFinite => '${value.round()}°',
    _ => null,
  };
  String get label =>
      '$name: ${percent == null ? 'no reading' : '$percent%'}'
      '${high ? ', high load' : ''}'
      '${temperature == null ? '' : ', ${temperature}C'}';
}

@immutable
class ClockView {
  const ClockView({required this.time, required this.date});
  final String time, date;
  @override
  bool operator ==(Object other) =>
      other is ClockView && other.time == time && other.date == date;
  @override
  int get hashCode => Object.hash(time, date);
}

/// What the bar shows of the player. The position is not here, because it
/// changes all the time.
@immutable
class PlayerView {
  const PlayerView({
    required this.title,
    required this.artist,
    required this.playing,
    this.art = '',
    this.canPrevious = false,
    this.canNext = false,
    this.canToggle = false,
  });

  /// Null when there is nothing to show.
  static PlayerView? of(MprisPlaybackState? media) =>
      media == null || !media.available
      ? null
      : PlayerView(
          title: media.title.isEmpty ? media.identity : media.title,
          artist: media.artistLabel,
          playing: media.playing,
          art: media.artUrl,
          canPrevious: media.canGoPrevious,
          canNext: media.canGoNext,
          canToggle: media.playing ? media.canPause : media.canPlay,
        );

  final String title, artist;
  final bool playing;

  /// The address of the cover.
  final String art;
  final bool canPrevious, canNext, canToggle;

  String get line => artist.isEmpty ? title : '$title · $artist';

  @override
  bool operator ==(Object other) =>
      other is PlayerView &&
      other.title == title &&
      other.artist == artist &&
      other.playing == playing &&
      other.art == art &&
      other.canPrevious == canPrevious &&
      other.canNext == canNext &&
      other.canToggle == canToggle;
  @override
  int get hashCode =>
      Object.hash(title, artist, playing, art, canPrevious, canNext, canToggle);
}

@immutable
class WorkspacesView {
  const WorkspacesView({required this.status, required this.strings});
  final WorkspaceStatus status;
  final ShellStrings strings;

  String label(int workspace) =>
      '${strings.workspaceLabel(workspace)}, '
      '${workspace == status.active
          ? strings.workspaceActive
          : status.occupied.contains(workspace)
          ? strings.workspaceOccupied
          : strings.workspaceEmpty}';
}
