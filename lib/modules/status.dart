// SPDX-License-Identifier: GPL-3.0-only
/// The items that are one icon, some with a short number.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../colors.dart';
import '../fit.dart';
import '../layout_model.dart';
import '../look.dart';
import '../panel_model.dart';
import '../smooth.dart';
import '../space.dart';
import '../state/popup.dart';
import '../state/system_files.dart';
import '../state/updates.dart';
import '../state/views.dart';
import 'button.dart';
import 'module.dart';

/// The length of an item with one icon.
double iconLength(BarSpace space) =>
    space.snap(max(space.icon + (space.small ? 8 : 14), 24));

const _between = 5.0;

double _numberSize(BarSpace space, String widest) {
  final size = space.measure(widest, space.value);
  return space.horizontal ? size.width : size.height;
}

/// The room before and after the [texts] of an item.
double textEnd(BarSpace space, List<String> texts) => space.itemEnd(
  !space.horizontal || space.small ? 5 : 10,
  space.horizontal
      ? space.measure('0', space.value).height
      : min(space.item, space.widest(texts, space.value)),
);

/// The length of an item with an icon, some short texts, or both. [widest] has
/// the most room that each text needs, so that nothing moves when one changes.
double statusLength(
  BarSpace space, {
  required bool icon,
  List<String> widest = const [],
}) {
  if (widest.isEmpty) return icon ? iconLength(space) : 0;
  final texts = widest.fold(0.0, (sum, text) => sum + _numberSize(space, text));
  final parts = widest.length + (icon ? 1 : 0);
  // An icon at the end is nearly as high as a text.
  return space.up(
    2 * textEnd(space, widest) +
        texts +
        (icon ? space.icon : 0) +
        (parts - 1) * (space.horizontal ? _between : 1),
  );
}

/// An icon with short texts beside it, or below it on a bar at the side.
class StatusMark extends StatelessWidget {
  const StatusMark({
    super.key,
    required this.space,
    required this.view,
    this.icon = true,
    this.texts = const [],
    this.dot = false,
    this.size,
  });
  final BarSpace space;
  final StatusView view;
  final bool icon, dot;
  final List<String> texts;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final colors = space.colors;
    final color = view.warning
        ? colors.error
        : view.off
        ? colors.dim
        : colors.text;
    Widget mark = BarIcon(view.icon, space, size: size, color: color);
    if (dot && view.badge > 0) {
      mark = Stack(
        clipBehavior: Clip.none,
        children: [
          mark,
          Positioned(
            top: 0,
            right: 0,
            child: Container(
              width: 8,
              height: 8,
              decoration: SmoothBox(
                color: colors.ink,
                shape: BoxShape.circle,
                border: Border.all(
                  color:
                      colors.edge ??
                      (colors.bare
                          ? (colors.text == lightInk ? darkInk : lightInk)
                          : colors.surface),
                  width: 1.5,
                ),
              ),
            ),
          ),
        ],
      );
    }
    if (texts.isEmpty) return icon ? mark : const SizedBox.shrink();
    final style = space.value.copyWith(color: color);
    return Flex(
      direction: space.horizontal ? Axis.horizontal : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon) mark,
        for (final (i, text) in texts.indexed) ...[
          if (icon || i > 0)
            SizedBox(
              width: space.horizontal ? _between : 0,
              height: space.horizontal ? 0 : 1,
            ),
          if (space.horizontal)
            BarText(text, space, style)
          else
            BarText(text, space, style, width: space.item),
        ],
      ],
    );
  }
}

/// A percentage. On a narrow bar only the number fits.
String percentText(BarSpace space, String text) =>
    !RegExp(r'^\d+$').hasMatch(text) || !space.fits('100%', space.value)
    ? text
    : '$text%';

const _step = 0.05;

/// One step of the wheel. Denial can be louder than 100%: a step up never
/// goes past that, and never lowers a volume that is there already.
void stepVolume(WidgetRef ref, ShellServices services, int step) {
  if (!ref.read(services.volumeAvailable)) return;
  final now = ref.read(services.volume);
  if (step > 0 && now >= 1) return;
  final next = step > 0 ? min(1.0, now + _step) : max(0.0, now - _step);
  if (next == now) return;
  services
    ..beginVolumeInteraction()
    ..setVolume(next)
    ..commitVolume(next);
}

StatusView watchAudio(
  WidgetRef ref,
  ShellServices services,
  ShellStrings strings,
) => audioView(
  volume: ref.watch(services.volume),
  available: ref.watch(services.volumeAvailable),
  muted: ref.watch(services.muted),
  strings: strings,
);

const _icon = BarPart('icon', 'Icon');

class AudioModule extends BarModule {
  const AudioModule()
    : super(
        'audio',
        'Sound',
        Icons.volume_up_rounded,
        leave: 7,
        joins: true,
        popup: BarPopupKind.sound,
      );

  static const _number = BarPart('number', 'Volume number', initial: false);
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_icon, _number];

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) => [
    statusLength(
      scope.space,
      icon: _icon.of(entry),
      widest: [if (_number.of(entry)) percentText(scope.space, '100')],
    ),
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
    final services = scope.services;
    final view = watchAudio(ref, services, scope.strings);
    return ModuleButton(
      scope: scope,
      item: id,
      label: view.label,
      group: !joined,
      popup: popup,
      onMiddle: () {
        if (ref.read(services.volumeAvailable)) {
          services.setMuted(!ref.read(services.muted));
        }
      },
      onWheel: (step) => stepVolume(ref, services, step),
      child: StatusMark(
        space: scope.space,
        view: view,
        icon: _icon.of(entry),
        texts: [
          if (_number.of(entry))
            if (view.text case final text?) percentText(scope.space, text),
        ],
      ),
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) {
    final view = watchAudio(ref, services, strings);
    return (
      value: view.off && view.text != noReading ? 'Muted' : '${view.text}%',
      open: null,
    );
  }
}

class NetworkModule extends BarModule {
  const NetworkModule()
    : super(
        'network',
        'Network',
        Icons.network_wifi_rounded,
        leave: 6,
        joins: true,
        popup: BarPopupKind.network,
      );

  static const _name = BarPart('name', 'Name', initial: false),
      _speed = BarPart('speed', 'Speed', initial: false);
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_icon, _name, _speed];

  /// The name of the network, in no more room than this.
  static const _most = 140.0;

  /// Three signs at most, so that the item is always as long.
  static String _short(double bytes) {
    var value = bytes / 1000;
    for (final unit in const ['K', 'M', 'G']) {
      if (value < 999.5 || unit == 'G') {
        return '${value < 9.95 && unit != 'K' ? value.toStringAsFixed(1) : value.round()}$unit';
      }
      value /= 1000;
    }
    return '';
  }

  static String _long(double bytes) => bytes < 999500
      ? '${(bytes / 1000).round()} kB/s'
      : '${(bytes / 1e6).toStringAsFixed(1)} MB/s';

  String? _network(WidgetRef ref) => ref.watch(
    networkConnectivityProvider.select(
      (state) => state.snapshot.networks
          .where((network) => network.connected)
          .firstOrNull
          ?.ssid,
    ),
  );

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    final space = scope.space;
    final name = _name.of(entry) ? _network(ref) : null;
    double length(bool named) {
      final wide = named && name != null
          ? space.horizontal
                ? min(_numberSize(space, name), _most) + _between
                : _numberSize(space, name) + 1
          : 0.0;
      final rest = statusLength(
        space,
        icon: _icon.of(entry),
        widest: [
          if (_speed.of(entry)) ...const ['↓999K', '↑999K'],
        ],
      );
      if (wide == 0) return rest;
      return space.up(wide + (rest == 0 ? 2 * textEnd(space, [name!]) : rest));
    }

    return [length(true), length(true), length(false)];
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) {
    final space = scope.space;
    final view = ref.watch(
      networkConnectivityProvider.select(
        (state) => networkView(state.snapshot, scope.strings),
      ),
    );
    final speed = _speed.of(entry) ? ref.watch(netSpeedProvider) : null;
    final name = _name.of(entry) && stage < 2 ? _network(ref) : null;
    final mark = StatusMark(
      space: space,
      view: view,
      icon: _icon.of(entry),
      texts: [
        if (_speed.of(entry)) ...[
          '↓${speed == null ? noReading : _short(speed.down)}',
          '↑${speed == null ? noReading : _short(speed.up)}',
        ],
      ],
    );
    return ModuleButton(
      scope: scope,
      item: id,
      label: [
        view.label,
        if (speed != null) 'Down ${_long(speed.down)}, up ${_long(speed.up)}',
      ].join('\n'),
      group: !joined,
      popup: popup,
      child: name == null
          ? mark
          : Flex(
              direction: space.horizontal ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              children: [
                mark,
                if (_icon.of(entry) || _speed.of(entry))
                  SizedBox(
                    width: space.horizontal ? _between : 0,
                    height: space.horizontal ? 0 : 1,
                  ),
                BarText(
                  name,
                  space,
                  space.value,
                  width: space.horizontal
                      ? min(_numberSize(space, name).ceilToDouble() + 1, _most)
                      : space.item,
                ),
              ],
            ),
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) => (
    value: ref.watch(
      networkConnectivityProvider.select(
        (state) => state.snapshot.networks
            .where((network) => network.connected)
            .firstOrNull
            ?.ssid,
      ),
    ),
    open: null,
  );
}

class BluetoothModule extends BarModule {
  const BluetoothModule()
    : super(
        'bluetooth',
        'Bluetooth',
        Icons.bluetooth_rounded,
        leave: 5,
        joins: true,
        popup: BarPopupKind.bluetooth,
      );

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) => [
    ref.watch(bluetoothProvider.select((state) => state.available))
        ? iconLength(scope.space)
        : 0,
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
    final view = ref.watch(bluetoothProvider.select(bluetoothView));
    return ModuleButton(
      scope: scope,
      item: id,
      label: view.label,
      group: !joined,
      popup: popup,
      child: StatusMark(space: scope.space, view: view),
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) => (
    value: ref.watch(
      bluetoothProvider.select((state) => state.powered ? 'On' : 'Off'),
    ),
    open: null,
  );
}

class BatteryModule extends BarModule {
  const BatteryModule()
    : super(
        'battery',
        'Battery',
        Icons.battery_5_bar_rounded,
        leave: 4,
        joins: true,
      );

  static const _number = BarPart('number', 'Percentage'),
      _left = BarPart('time', 'Time left', initial: false);
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_icon, _number, _left];

  /// Hours and minutes, on a line each at the side.
  static List<String> _parts(BarSpace space, Duration time) {
    final hours = '${time.inHours}h', minutes = '${time.inMinutes % 60}m';
    return space.horizontal ? ['$hours $minutes'] : [hours, minutes];
  }

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    if (ref.watch(scope.services.battery.select((b) => b.capacity == null))) {
      return const [0];
    }
    final time =
        _left.of(entry) &&
        ref.watch(batteryTimeProvider.select((left) => left != null));
    double length(bool time) => statusLength(
      scope.space,
      icon: _icon.of(entry),
      widest: [
        if (_number.of(entry)) percentText(scope.space, '100'),
        if (time)
          ..._parts(scope.space, const Duration(hours: 10, minutes: 50)),
      ],
    );
    return [length(time), length(time), length(time && !_number.of(entry))];
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) {
    final battery = ref.watch(scope.services.battery);
    if (battery.capacity == null) return const SizedBox.shrink();
    final view = batteryView(battery, scope.strings);
    final left = _left.of(entry) ? ref.watch(batteryTimeProvider) : null;
    return ModuleButton(
      scope: scope,
      item: id,
      label: [
        view.label,
        if (left != null)
          '${left.inHours} h ${left.inMinutes % 60} min '
              '${battery.charging ? 'until full' : 'left'}',
      ].join('\n'),
      group: !joined,
      onTap: scope.services.openPowerSettings,
      child: StatusMark(
        space: scope.space,
        view: view,
        icon: _icon.of(entry),
        texts: [
          if (_number.of(entry))
            if (view.text case final text?) percentText(scope.space, text),
          if (left != null && (stage < 2 || !_number.of(entry)))
            ..._parts(scope.space, left),
        ],
      ),
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) => (
    value: switch (ref.watch(services.battery).capacity) {
      final capacity? => '$capacity%',
      null => null,
    },
    open: services.openPowerSettings,
  );
}

class NotificationsModule extends BarModule {
  const NotificationsModule()
    : super(
        'notifications',
        'Notifications',
        Icons.notifications_none_rounded,
        leave: 3,
        popup: BarPopupKind.notifications,
      );

  static const _bell = BarPart('icon', 'Bell'),
      _mark = ItemChoice('mark', 'Unread', {
        'dot': 'Dot',
        'number': 'Number',
        'none': 'No mark',
      });
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_bell, _mark];

  @override
  bool isEmpty(BarEntry entry, List<ItemOption> options) =>
      !_bell.of(entry) && _mark.of(entry) != 'number';

  /// Above this the count is "99+", which is also the widest one.
  static String _short(int count) => count > 99 ? '99+' : '$count';

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    final icon = _bell.of(entry), count = _mark.of(entry) == 'number';
    if (!icon && !count) return const [0];
    final unread = !count
        ? 0
        : ref.watch(
            desktopNotificationsProvider.select((state) => state.unreadCount),
          );
    return [
      statusLength(
        scope.space,
        icon: icon,
        widest: [
          if (count && unread > 0)
            _short(unread).replaceAll(RegExp('[0-9]'), '0'),
        ],
      ),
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
  }) {
    final view = ref.watch(
      desktopNotificationsProvider.select(
        (state) => notificationsView(
          unread: state.unreadCount,
          silent: state.doNotDisturb,
        ),
      ),
    );
    final count = _mark.of(entry) == 'number' && view.badge > 0;
    return ModuleButton(
      scope: scope,
      item: id,
      label: view.label,
      group: !joined,
      popup: popup,
      onMiddle: () => unawaited(
        Future.sync(
          ref.read(desktopNotificationsProvider.notifier).toggleDoNotDisturb,
        ),
      ),
      child: StatusMark(
        space: scope.space,
        view: view,
        icon: _bell.of(entry),
        texts: [if (count) _short(view.badge)],
        dot: _mark.of(entry) == 'dot',
        size: scope.space.bigIcon,
      ),
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) => (
    value: switch (ref.watch(
      desktopNotificationsProvider.select((state) => state.unreadCount),
    )) {
      0 => null,
      final count => '$count unread',
    },
    open: null,
  );
}

/// An icon that only opens something.
abstract class _IconModule extends BarModule {
  const _IconModule(
    super.id,
    super.name,
    super.icon, {
    super.leave,
    super.popup,
  });

  VoidCallback? action(ShellServices services) => null;

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) => [
    iconLength(scope.space),
  ];

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) => ModuleButton(
    scope: scope,
    item: id,
    label: name,
    group: !joined,
    popup: popup,
    onTap: action(scope.services),
    child: BarIcon(icon, scope.space, size: scope.space.bigIcon),
  );

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) =>
      (value: null, open: action(services));
}

class LauncherModule extends _IconModule {
  const LauncherModule()
    : super('launcher', 'App launcher', Icons.apps_rounded, leave: 8);
  @override
  VoidCallback? action(ShellServices services) => services.toggleLauncher;
}

/// Opens a list of the session actions. Nothing here ends the session at once.
class PowerModule extends _IconModule {
  const PowerModule()
    : super(
        'power',
        'Power',
        Icons.power_settings_new_rounded,
        leave: lastToLeave + 1,
        popup: BarPopupKind.power,
      );
}

class SettingsModule extends _IconModule {
  const SettingsModule()
    : super(
        'settings',
        'Bar settings',
        Icons.tune_rounded,
        leave: lastToLeave,
        popup: BarPopupKind.customize,
      );
}

/// The packages that can be updated. It is not there while everything is up to
/// date, and says so when it could not find out.
class UpdatesModule extends BarModule {
  const UpdatesModule()
    : super(
        'updates',
        'Updates',
        Icons.system_update_alt_rounded,
        leave: 4,
        popup: BarPopupKind.updates,
      );

  /// Null while there is nothing to show.
  static StatusView? _view(WidgetRef ref) {
    if (!canUpdateSystem(ref)) return null;
    final on = ref.watch(shellSettingsProvider.select(checkUpdatesOption.read));
    final state = ref.watch(updatesProvider);
    if (!on) {
      return const StatusView(
        icon: Icons.system_update_alt_rounded,
        label: 'Updates: checks are off',
        off: true,
      );
    }
    if (state.problem != null) {
      return StatusView(
        icon: state.problem == UpdatesProblem.offline
            ? Icons.cloud_off_rounded
            : Icons.sync_problem_rounded,
        label: 'Updates: could not check',
        off: true,
      );
    }
    final total = state.total;
    if (state.upToDate || (total == null && state.phase != UpdatesPhase.idle)) {
      return null;
    }
    return StatusView(
      icon: Icons.system_update_alt_rounded,
      label: total == null || total == 0
          ? 'Updates: not everything was checked'
          : 'Updates: $total available',
      badge: total ?? 0,
      off: total == null || total == 0,
    );
  }

  static List<String> _texts(StatusView view) => [
    if (view.badge > 0) NotificationsModule._short(view.badge),
  ];

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    final view = _view(ref);
    if (view == null) return const [0];
    return [
      statusLength(
        scope.space,
        icon: true,
        widest: [
          for (final text in _texts(view))
            text.replaceAll(RegExp('[0-9]'), '0'),
        ],
      ),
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
  }) {
    final view = _view(ref);
    if (view == null) return const SizedBox.shrink();
    return ModuleButton(
      scope: scope,
      item: id,
      label: view.label,
      group: !joined,
      popup: popup,
      onMiddle: () => unawaited(ref.read(updatesProvider.notifier).check()),
      child: StatusMark(
        space: scope.space,
        view: view,
        icon: true,
        texts: _texts(view),
        size: scope.space.bigIcon,
      ),
    );
  }

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) => (
    value: switch (_view(ref)?.badge) {
      null || 0 => null,
      final count => '$count available',
    },
    open: null,
  );
}

/// What does not fit on the bar.
class MoreModule extends _IconModule {
  const MoreModule()
    : super('more', 'More', Icons.more_horiz_rounded, popup: BarPopupKind.more);
}
