// SPDX-License-Identifier: GPL-3.0-only
/// What the Media panel shows. Every choice is one for all bars.
library;

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/foundation.dart';

const profileBlockOption = SwitchOption(
  'licorice_flexbar.panel_profile',
  initial: true,
);

/// Empty is the photo of the Denial profile, [noPhoto] none, else a path.
const profilePhotoOption = TextOption('licorice_flexbar.panel_photo');
const noPhoto = 'none';
const showPhotoOption = SwitchOption(
  'licorice_flexbar.panel_show_photo',
  initial: true,
);
const showNameOption = SwitchOption(
  'licorice_flexbar.panel_show_name',
  initial: true,
);
const showPhraseOption = SwitchOption(
  'licorice_flexbar.panel_show_phrase',
  initial: true,
);
const phraseOption = TextOption('licorice_flexbar.panel_phrase');
const phraseLimit = 80;

const dateBlockOption = SwitchOption(
  'licorice_flexbar.panel_date_block',
  initial: true,
);
const showTimeOption = SwitchOption(
  'licorice_flexbar.panel_show_time',
  initial: true,
);
const showDateOption = SwitchOption(
  'licorice_flexbar.panel_show_date',
  initial: true,
);
const showCalendarOption = SwitchOption(
  'licorice_flexbar.panel_show_calendar',
  initial: true,
);
const weekStartOption = ChoiceOption(
  'licorice_flexbar.panel_week_start',
  initial: 'system',
);
const weekStarts = {
  'system': 'System',
  'monday': 'Monday',
  'sunday': 'Sunday',
  'saturday': 'Saturday',
};

const mediaBlockOption = SwitchOption(
  'licorice_flexbar.panel_media',
  initial: true,
);

/// Whether the ropes around the cover move. The id is older than the ropes.
const movingRopesOption = SwitchOption(
  'licorice_flexbar.panel_waves',
  initial: true,
);

const updatesBlockOption = SwitchOption(
  'licorice_flexbar.panel_updates',
  initial: true,
);

/// Asks the internet. Off until somebody turns it on.
const checkUpdatesOption = SwitchOption('licorice_flexbar.updates_check');
const updatesEveryOption = ChoiceOption(
  'licorice_flexbar.updates_every',
  initial: '6h',
);
const updatesEvery = {
  '1h': 'Every hour',
  '6h': 'Every 6 hours',
  '1d': 'Every day',
  'never': 'Only when I ask',
};
const updatesAurOption = SwitchOption(
  'licorice_flexbar.updates_aur',
  initial: true,
);

/// The program name of a terminal, or empty for the one of the system.
const updatesTerminalOption = TextOption('licorice_flexbar.updates_terminal');

const extrasBlockOption = SwitchOption(
  'licorice_flexbar.panel_extras',
  initial: true,
);

/// Everything Undo brings back.
const panelOptions = <PluginOption<Object>>[
  profileBlockOption,
  profilePhotoOption,
  showPhotoOption,
  showNameOption,
  showPhraseOption,
  phraseOption,
  dateBlockOption,
  showTimeOption,
  showDateOption,
  showCalendarOption,
  weekStartOption,
  mediaBlockOption,
  movingRopesOption,
  updatesBlockOption,
  checkUpdatesOption,
  updatesEveryOption,
  updatesAurOption,
  updatesTerminalOption,
  extrasBlockOption,
];

enum PanelBlock { profile, date, media, updates, extras }

/// What is on.
@immutable
class PanelContent {
  const PanelContent({
    required this.blocks,
    required this.photo,
    required this.name,
    required this.phrase,
    required this.time,
    required this.date,
    required this.calendar,
  });

  factory PanelContent.of(ShellSettings s, {required bool canUpdate}) {
    // Without words it is the place to write some.
    final phrase = showPhraseOption.read(s);
    final photo =
            showPhotoOption.read(s) && profilePhotoOption.read(s) != noPhoto,
        name = showNameOption.read(s),
        time = showTimeOption.read(s),
        date = showDateOption.read(s),
        calendar = showCalendarOption.read(s);
    return PanelContent(
      blocks: {
        if (profileBlockOption.read(s) && (photo || name || phrase))
          PanelBlock.profile,
        if (dateBlockOption.read(s) && (time || date || calendar))
          PanelBlock.date,
        if (mediaBlockOption.read(s)) PanelBlock.media,
        if (canUpdate && updatesBlockOption.read(s)) PanelBlock.updates,
        if (extrasBlockOption.read(s)) PanelBlock.extras,
      },
      photo: photo,
      name: name,
      phrase: phrase,
      time: time,
      date: date,
      calendar: calendar,
    );
  }

  final Set<PanelBlock> blocks;
  final bool photo, name, phrase, time, date, calendar;

  @override
  bool operator ==(Object other) =>
      other is PanelContent &&
      setEquals(blocks, other.blocks) &&
      photo == other.photo &&
      name == other.name &&
      phrase == other.phrase &&
      time == other.time &&
      date == other.date &&
      calendar == other.calendar;
  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(blocks),
    photo,
    name,
    phrase,
    time,
    date,
    calendar,
  );
}

/// The two columns of the Media panel and the space between its pieces. The
/// signature is as wide as the first one.
const panelLeft = 340.0, panelRight = 542.0, panelGap = 10.0;

/// All of it, without the space around it, and as one column on a small screen.
const panelWide = panelLeft + panelGap + panelRight, panelNarrow = 412.0;

/// Larger letters than this do not fit, on the bar as well.
const panelLetters = 1.3;

/// The first day of the week, from 1 for Monday to 7 for Sunday.
int firstWeekday(String choice, Map<String, String> environment) {
  if (choice == 'monday') return DateTime.monday;
  if (choice == 'sunday') return DateTime.sunday;
  if (choice == 'saturday') return DateTime.saturday;
  final locale = [
    environment['LC_ALL'],
    environment['LC_TIME'],
    environment['LANG'],
  ].firstWhere((name) => name != null && name.isNotEmpty, orElse: () => null);
  final country = RegExp('^[a-z]+_([A-Z]{2})').firstMatch(locale ?? '')?[1];
  if (_fromSunday.contains(country)) return DateTime.sunday;
  if (_fromSaturday.contains(country)) return DateTime.saturday;
  return DateTime.monday;
}

/// Where a week starts on Sunday or Saturday, from the Unicode CLDR.
const _fromSunday = {
  'US', 'CA', 'MX', 'BR', 'JP', 'KR', 'TW', 'HK', 'MO', 'IN', 'IL', 'PH', //
  'SA', 'ZA', 'CO', 'PE', 'VE', 'ID', 'TH', 'SG', 'PK', 'BD', 'KE', 'NP',
  'DO', 'GT', 'HN', 'NI', 'PA', 'PR', 'PY', 'SV', 'JM', 'KH', 'LA', 'MM',
  'PT', 'YE', 'ZW', 'ET', 'MZ', 'TT', 'BZ', 'BO', 'BW',
};
const _fromSaturday = {
  'AF', 'BH', 'DJ', 'DZ', 'EG', 'IR', 'IQ', 'JO', 'KW', 'LY', 'OM', 'QA', //
  'SD', 'SY',
};

/// The seven days around [today], from the first day of a week.
List<DateTime> weekDays(DateTime today, int first) => [
  for (var day = 0; day < 7; day++)
    DateTime(
      today.year,
      today.month,
      today.day - (today.weekday - first) % 7 + day,
    ),
];

/// The 42 days of a calendar page, from the first day of a week.
List<DateTime> calendarDays(DateTime month, int first) {
  final start = DateTime(month.year, month.month);
  final before = (start.weekday - first) % 7;
  return [
    for (var day = 0; day < 42; day++)
      DateTime(month.year, month.month, 1 - before + day),
  ];
}
