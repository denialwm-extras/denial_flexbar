// SPDX-License-Identifier: GPL-3.0-only
/// Every item that the bar knows.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/localization.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../look.dart';
import '../media.dart';
import '../space.dart';
import '../state/popup.dart';
import '../state/shell_action.dart';
import 'apps.dart';
import 'button.dart';
import 'media.dart';
import 'module.dart';
import 'status.dart';
import 'tasks.dart';
import 'tray.dart';
import 'usage.dart';
import 'workspaces.dart';

/// The items by the id that the layout saves.
final Map<String, BarModule> _modules = {
  for (final module in const <BarModule>[
    LauncherModule(),
    WorkspacesModule(),
    PlayerModule(),
    VolumeModule(),
    PositionModule(),
    TitleModule(),
    AppsModule(),
    ClockModule(),
    TrayModule(),
    UsageModule(),
    AudioModule(),
    NetworkModule(),
    BluetoothModule(),
    BatteryModule(),
    UpdatesModule(),
    ClockModule.media(),
    TasksModule(),
    NotificationsModule(),
    PowerModule(),
    SettingsModule(),
    MoreModule(),
  ])
    module.id: module,
};

/// The item with this id, or null for one that this version does not know.
/// Such an item stays in the layout and is never shown.
BarModule? barModule(String id) =>
    id.startsWith(spacerPrefix) ? const SpacerModule() : _modules[id];

class ClockModule extends BarModule {
  const ClockModule()
    : media = false,
      super('clock', 'Clock', Icons.schedule_rounded, leave: 11);

  /// The clock that opens the Media panel. SPEC 24.8.
  const ClockModule.media()
    : media = true,
      super(
        'panel',
        'Media Clock',
        Icons.space_dashboard_rounded,
        leave: 11,
        popup: BarPopupKind.panel,
      );

  final bool media;

  /// The one switch of the Media Clock is about the day of the week too.
  BarPart get _date => BarPart('date', media ? 'Show date' : 'Date');

  bool _showsTime(BarEntry entry) => media || _time.of(entry);
  bool _showsSeconds(BarEntry entry) => !media && _seconds.of(entry);
  bool _showsWeekday(BarSpace space, BarEntry entry) =>
      media ? space.horizontal && _date.of(entry) : _weekday.of(entry);

  static const _time = BarPart('time', 'Time'),
      _weekday = BarPart('weekday', 'Day of the week'),
      _seconds = BarPart('seconds', 'Seconds', initial: false, content: false);

  static const _dashboard = {
    'dashboard': 'Denial dashboard',
    'panel': 'Media panel',
  };
  static const _all = ItemChoice('opens', 'Clicking it opens', {
    'sidebar': 'Sidebar',
    ..._dashboard,
  });

  /// What a click can open. The sidebar is a choice only where it is
  /// installed, and then it is the first one.
  static ItemChoice get opens => shellAction(sidebarAction) != null
      ? _all
      : const ItemChoice('opens', 'Clicking it opens', _dashboard);

  /// The action of the sidebar, when this clock opens it. Without the sidebar
  /// the clock opens the dashboard, whatever was chosen.
  static ShellAction? _sidebar(BarEntry? entry) =>
      entry != null && _all.of(entry) == 'sidebar'
      ? shellAction(sidebarAction)
      : null;

  static void _open(ShellServices services, BarEntry? entry, int? monitorId) =>
      switch (_sidebar(entry)) {
        final action? => runShellAction(action, services, monitorId),
        null => services.openDashboard(),
      };

  /// Without a choice, the clock of the bar is like the others of Denial.
  BarPart _hours(bool denial) => BarPart(
    'hours24',
    media ? '24-hour clock' : '24-hour time',
    initial: denial,
    content: false,
  );

  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => [
    if (!media) _time,
    _date,
    if (!media) ...[_weekday, _seconds],
    _hours(isTwentyFourHourClock(context)),
    if (!media) opens,
  ];

  String _timeText(BarScope scope, BarEntry entry, DateTime now) {
    final hours24 = _hours(scope.clock.hours24).of(entry);
    String two(int value) => value.toString().padLeft(2, '0');
    final text = hours24 == scope.clock.hours24
        ? scope.strings.time(now)
        : hours24
        ? '${two(now.hour)}:${two(now.minute)}'
        : '${now.hour % 12 == 0 ? 12 : now.hour % 12}:${two(now.minute)} '
              '${now.hour < 12 ? 'AM' : 'PM'}';
    return !_showsSeconds(entry)
        ? text
        : text.replaceFirstMapped(
            RegExp(r'\d+\D\d+'),
            (match) => '${match[0]}:${two(now.second)}',
          );
  }

  /// The date as Denial writes it, with or without the day of the week.
  String _dateText(BarScope scope, BarEntry entry, DateTime now, int stage) {
    if (stage >= 3 && _showsTime(entry)) return '';
    if (!scope.space.horizontal) {
      // The day alone. All of the date is in the tip.
      return [
        if (_showsWeekday(scope.space, entry) &&
            _weekdayStyle(scope, entry, now) != null)
          scope.clock.weekday(now),
        if (_date.of(entry)) '${now.day}',
      ].join(' ');
    }
    final day = scope.clock.weekday(now), date = scope.strings.shortDate(now);
    return switch ((_showsWeekday(scope.space, entry), _date.of(entry))) {
      (true, true) => date,
      (true, false) => day,
      (false, true) =>
        date.replaceFirst(day, '').replaceAll(RegExp(r'^[\s,.]+|[\s,]+$'), ''),
      (false, false) => '',
    };
  }

  TextStyle _timeStyle(BarSpace space) {
    final weight = media ? FontWeight.w600 : FontWeight.w700;
    return space.horizontal
        ? space.text(space.small ? 13 : 15, weight: weight)
        : space.fit('00', space.text(space.small ? 14 : 18, weight: weight));
  }

  /// The day of the week on an upright bar, or null when it has no room. All
  /// seven are measured, so that the bar is the same every day.
  TextStyle? _weekdayStyle(BarScope scope, BarEntry entry, DateTime now) {
    final space = scope.space;
    final week = [
      for (var i = 0; i < 7; i++)
        scope.clock.weekday(DateTime(now.year, now.month, now.day + i)),
    ];
    TextStyle size(double value) =>
        space.text(value, color: space.caption.color);
    for (final style in [size(11), size(10)]) {
      if (week.every((day) => space.fits(day, style))) return style;
    }
    // Without anything else the item would be empty.
    return _showsTime(entry) || _date.of(entry)
        ? null
        : week.fold<TextStyle>(size(10), (style, day) => space.fit(day, style));
  }

  TextStyle _dateStyle(BarScope scope, BarEntry entry, DateTime now) {
    final space = scope.space;
    if (space.horizontal) return space.caption;
    final day = _showsWeekday(scope.space, entry)
        ? _weekdayStyle(scope, entry, now)
        : null;
    return day ?? space.fit('00', space.text(11, color: space.caption.color));
  }

  static List<String> _lines(BarSpace space, String text) => space.horizontal
      ? [text]
      // Hours over minutes and the day of the week over the day, always.
      : text.split(RegExp(r'[\s:]+')).where((w) => w.isNotEmpty).toList();

  DateTime _now(BarEntry entry, AsyncValue<DateTime> clock) =>
      _showsSeconds(entry) && _showsTime(entry)
      ? DateTime.now()
      : clock.value ?? DateTime.now();

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    final space = scope.space, time = _showsTime(entry);
    // The widest digit in the place of each one, so nothing moves.
    String wide(String text) => text.replaceAll(RegExp(r'\d'), '0');
    final (clock, dates, dateStyle) = ref.watch(
      scope.services.clock.select((clock) {
        final now = clock.value ?? DateTime.now();
        return (
          time ? wide(_timeText(scope, entry, now)) : '',
          wide(_dateText(scope, entry, now, 0)),
          _dateStyle(scope, entry, now),
        );
      }),
    );
    double part(String text, TextStyle style) {
      final lines = _lines(space, text);
      return space.horizontal
          ? space.widest(lines, style)
          : lines.fold(
              0,
              (sum, line) => sum + space.measure(line, style).height,
            );
    }

    return [
      for (var stage = 0; stage < 5; stage++)
        switch (stage >= 3 && time ? '' : dates) {
          '' when !time => 0,
          final date => space.up(
            (space.horizontal ? (space.small ? 12 : 20) : 10) +
                (time ? part(clock, _timeStyle(space)) : 0) +
                (date.isEmpty ? 0 : part(date, dateStyle)) +
                (time && date.isNotEmpty ? _between(space) : 0),
          ),
        },
    ];
  }

  static double _between(BarSpace space) =>
      space.horizontal ? (space.small ? 6 : 8) : 3;

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) {
    final space = scope.space, strings = scope.strings;
    final clock = ref.watch(scope.services.clock);
    final time = _showsTime(entry);
    final minute = clock.value ?? DateTime.now();
    final panel = media || _all.of(entry) == 'panel',
        sidebar = !panel && _all.of(entry) == 'sidebar';
    return ShellActionBuilder(
      id: sidebarAction,
      builder: (context, action) {
        final opens = sidebar && action != null
            ? action.label(context)
            : panel
            ? 'Open media panel'
            : strings.openDashboard;
        return ModuleButton(
          scope: scope,
          item: id,
          label: media
              ? '$name, ${strings.time(minute)}, opens the media panel'
              : '${strings.time(minute)}, ${strings.shortDate(minute)}. $opens',
          tip: '${strings.shortDate(minute)}\n$opens',
          atPress: sidebar && action != null,
          popup: panel ? BarPopupKind.panel : null,
          onTap: panel
              ? null
              : () => _open(scope.services, entry, scope.monitorId),
          child: EverySecond(
            active: time && _showsSeconds(entry),
            builder: (context) {
              final now = _now(entry, clock);
              final date = _dateText(scope, entry, now, stage);
              return Flex(
                direction: space.horizontal ? Axis.horizontal : Axis.vertical,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (time)
                    for (final line in _lines(
                      space,
                      _timeText(scope, entry, now),
                    ))
                      BarText(line, space, _timeStyle(space)),
                  if (time && date.isNotEmpty)
                    SizedBox.square(dimension: _between(space)),
                  if (date.isNotEmpty)
                    for (final line in _lines(space, date))
                      BarText(
                        line,
                        space,
                        _dateStyle(scope, entry, now),
                        width: space.horizontal ? null : space.item,
                      ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  @override
  void openRow(
    BarRow row,
    ShellServices services,
    BarEntry? entry,
    int? monitorId,
  ) => _open(services, entry, monitorId);

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) => (
    value: ref.watch(
      services.clock.select(
        (clock) => strings.time(clock.value ?? DateTime.now()),
      ),
    ),
    open: services.openDashboard,
  );
}

/// The window in use. A bar at the side has no room for it.
class TitleModule extends BarModule {
  const TitleModule()
    : super('title', 'Active window', Icons.web_asset_rounded);

  static const _icon = BarPart('icon', 'App icon'),
      _title = BarPart('title', 'Title'),
      _width = ItemLevel(
        'width',
        'Title width',
        initial: 220,
        min: 80,
        max: 480,
        step: 10,
        unit: ' px',
      );
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_icon, _title, _width];

  static (String, String)? _active(List<ApplicationWindow> windows) {
    for (final window in windows) {
      if (window.active && !window.minimized) {
        return (
          window.appId,
          window.title.isEmpty ? window.appId : window.title,
        );
      }
    }
    return null;
  }

  ProviderListenable<(String, String)?> _watch(BarScope scope) =>
      scope.services.windows(scope.monitorId).select(_active);

  double _text(BarScope scope, BarEntry entry, String title) =>
      !_title.of(entry)
      ? 0
      : min(
          scope.space.measure(title, scope.space.value).width,
          _width.of(entry),
        );

  static double _iconSize(BarSpace space) => space.icon + 2;

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    final space = scope.space;
    if (!space.horizontal || !_title.of(entry) && !_icon.of(entry)) {
      return const [0];
    }
    final active = ref.watch(_watch(scope));
    if (active == null) return const [0];
    final text = _text(scope, entry, active.$2), icon = _icon.of(entry);
    return [
      space.up(
        2 * textEnd(space, const ['']) +
            (icon ? _iconSize(space) : 0) +
            (icon && text > 0 ? 7 : 0) +
            text,
      ),
      0,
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
    final space = scope.space;
    final active = ref.watch(_watch(scope));
    if (active == null) return const SizedBox.shrink();
    final text = _text(scope, entry, active.$2), icon = _icon.of(entry);
    return Semantics(
      label: 'Active window: ${active.$2}',
      child: ExcludeSemantics(
        child: Padding(
          padding: space.around,
          // Only a see-through bar gives this one a background.
          child: ItemFrame(
            space: space,
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon)
                    SizedBox.square(
                      dimension: _iconSize(space),
                      child: scope.services.buildApplicationIcon(
                        context,
                        active.$1,
                      ),
                    ),
                  if (icon && text > 0) const SizedBox(width: 7),
                  if (text > 0)
                    BarText(active.$2, space, space.value, width: text),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty room between two items.
class SpacerModule extends BarModule {
  const SpacerModule() : super('spacer', 'Spacer', Icons.space_bar_rounded);

  static const _length = ItemLevel(
    'length',
    'Length',
    initial: 24,
    min: 4,
    max: 200,
    step: 4,
    unit: ' px',
  );
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_length];

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    final width = _length.of(entry);
    return [width, width, width / 2, 0];
  }

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) => const SizedBox.expand();
}
