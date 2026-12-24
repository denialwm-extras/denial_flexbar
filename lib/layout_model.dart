// SPDX-License-Identifier: GPL-3.0-only
/// Which modules the bar has, where they are and in what order.
///
/// The layout is saved as JSON. Text that this version cannot read gives the
/// default layout, and what it does not know inside a valid layout stays as
/// it is, so that a newer plugin finds it again.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// The three groups along the bar: from its left or upper end to the other.
enum BarZone { start, center, end }

/// One module in the layout.
@immutable
class BarEntry {
  const BarEntry(
    this.id, {
    this.enabled = true,
    this.options = const {},
    this.extra = const {},
  });

  final String id;
  final bool enabled;

  /// What somebody chose for this module, such as which of its parts show.
  /// A choice that is not here has the module's own first value.
  final Map<String, Object?> options;

  /// The fields that this version does not know.
  final Map<String, Object?> extra;

  BarEntry withEnabled(bool value) =>
      BarEntry(id, enabled: value, options: options, extra: extra);

  BarEntry withOption(String name, Object value) => BarEntry(
    id,
    enabled: enabled,
    options: {...options, name: value},
    extra: extra,
  );

  /// The number that somebody chose, or null.
  double? number(String name) => switch (options[name]) {
    final num value when value.isFinite => value.toDouble(),
    _ => null,
  };

  BarEntry withoutOptions() => BarEntry(id, enabled: enabled, extra: extra);

  bool shows(String part, {bool initial = true}) => switch (options[part]) {
    final bool value => value,
    _ => initial,
  };

  Map<String, Object?> toJson() => {
    ...extra,
    'id': id,
    'on': enabled,
    if (options.isNotEmpty) 'options': options,
  };

  static BarEntry? _read(Object? json) {
    if (json is! Map<String, Object?>) return null;
    final id = json['id'], on = json['on'] ?? true;
    final options = json['options'];
    if (id is! String || id.isEmpty || on is! bool) return null;
    return BarEntry(
      id,
      enabled: on,
      options: options is Map<String, Object?> ? options : const {},
      extra: {
        for (final MapEntry(:key, :value) in json.entries)
          if (key != 'id' &&
              key != 'on' &&
              !(key == 'options' && value is Map<String, Object?>))
            key: value,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      other is BarEntry &&
      other.id == id &&
      other.enabled == enabled &&
      _same(other.options, options) &&
      _same(other.extra, extra);
  @override
  int get hashCode => Object.hash(id, enabled, options.length, extra.length);
}

bool _same(Map<String, Object?> a, Map<String, Object?> b) =>
    identical(a, b) || jsonEncode(a) == jsonEncode(b);

/// The start of the id of a spacer. There can be more than one.
const spacerPrefix = 'spacer.';

@immutable
class BarLayout {
  const BarLayout({
    this.start = const [],
    this.center = const [],
    this.end = const [],
    this.extra = const {},
  });

  /// The layout version that this plugin reads and writes.
  static const version = 2;

  /// More than this is not a layout that somebody made.
  static const _maxLength = 64 * 1024, _maxEntries = 200;

  static const initial = BarLayout(
    start: [
      BarEntry('launcher', enabled: false),
      BarEntry('workspaces'),
      BarEntry('player'),
      BarEntry('position', enabled: false),
      BarEntry('title'),
    ],
    center: [BarEntry('clock'), BarEntry('apps', enabled: false)],
    end: [
      BarEntry('tray'),
      BarEntry('usage'),
      BarEntry('volume', enabled: false),
      BarEntry('audio'),
      BarEntry('network'),
      BarEntry('bluetooth'),
      BarEntry('battery'),
      BarEntry('updates', enabled: false),
      BarEntry('panel', enabled: false),
      BarEntry('tasks', enabled: false),
      BarEntry('notifications'),
      BarEntry('power'),
      BarEntry('settings', enabled: false),
    ],
  );

  final List<BarEntry> start, center, end;

  /// The fields beside the zones that this version does not know.
  final Map<String, Object?> extra;

  List<BarEntry> operator [](BarZone zone) => switch (zone) {
    BarZone.start => start,
    BarZone.center => center,
    BarZone.end => end,
  };

  Iterable<BarEntry> get entries sync* {
    yield* start;
    yield* center;
    yield* end;
  }

  BarEntry? entry(String id) => entries.where((e) => e.id == id).firstOrNull;

  BarZone? zoneOf(String id) =>
      BarZone.values.where((z) => this[z].any((e) => e.id == id)).firstOrNull;

  /// The layout in [text], or the default one when it is not a layout.
  factory BarLayout.decode(String text) =>
      text.isEmpty ? initial : tryDecode(text)?._complete() ?? initial;

  /// Whether [text] is exactly what this version writes. Other text is worth
  /// a copy before it is written over.
  static bool isCurrent(String text) {
    try {
      return tryDecode(text) != null &&
          (jsonDecode(text) as Map<String, Object?>)['version'] == version;
    } on FormatException {
      return false;
    }
  }

  /// The layout in [text], or null when this version cannot read it.
  static BarLayout? tryDecode(String text) {
    if (text.length > _maxLength) return null;
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, Object?>) return null;
    final saved = json['version'];
    if (saved != 1 && saved != version) return null;
    final seen = <String>{};
    final zones = <String, List<BarEntry>>{};
    for (final zone in BarZone.values) {
      final list = json[zone.name] ?? const <Object?>[];
      if (list is! List<Object?>) return null;
      final entries = zones[zone.name] = [];
      for (final item in list) {
        final entry = BarEntry._read(item);
        if (entry == null) return null;
        // A module is in one place only: the first one.
        if (seen.add(entry.id)) entries.add(entry);
      }
    }
    if (seen.length > _maxEntries) return null;
    final layout = BarLayout(
      start: zones['start']!,
      center: zones['center']!,
      end: zones['end']!,
      extra: {
        for (final MapEntry(:key, :value) in json.entries)
          if (key != 'version' && !zones.containsKey(key)) key: value,
      },
    );
    return saved == 1 ? layout._fromFirst() : layout;
  }

  /// Version 1 had one module per meter. They become the parts of Usage, in
  /// their order, where the first one that was on is.
  BarLayout _fromFirst() {
    const parts = {'cpu': 'cpu', 'gpu': 'gpu', 'memory': 'ram'};
    final meters = [
      for (final e in entries)
        if (parts.containsKey(e.id)) e,
    ];
    if (meters.isEmpty || entry('usage') != null) return this;
    final place = meters.where((e) => e.enabled).firstOrNull ?? meters.first;
    final on = meters.any((e) => e.enabled);
    final usage = BarEntry(
      'usage',
      enabled: on,
      options: {
        // With all of them off, the parts keep their first values: turning
        // Usage on then shows something.
        if (on)
          for (final part in parts.entries)
            part.value: meters.any((e) => e.id == part.key && e.enabled),
        'order': [for (final e in meters) parts[e.id]],
      },
      extra: {for (final e in meters) ...e.extra},
    );
    List<BarEntry> zone(List<BarEntry> list) => [
      for (final e in list)
        if (e.id == place.id) usage else if (!parts.containsKey(e.id)) e,
    ];
    return BarLayout(
      start: zone(start),
      center: zone(center),
      end: zone(end),
      extra: extra,
    );
  }

  /// Adds the modules that came after this layout was saved, turned off.
  BarLayout _complete() {
    final known = {for (final e in entries) e.id};
    return BarLayout(
      extra: extra,
      start: [...start, ..._new(initial.start, known)],
      center: [...center, ..._new(initial.center, known)],
      end: [...end, ..._new(initial.end, known)],
    );
  }

  static Iterable<BarEntry> _new(List<BarEntry> from, Set<String> known) =>
      from.where((e) => !known.contains(e.id)).map((e) => e.withEnabled(false));

  String encode() => jsonEncode({
    ...extra,
    'version': version,
    for (final zone in BarZone.values)
      zone.name: [for (final e in this[zone]) e.toJson()],
  });

  BarLayout _with(BarZone zone, List<BarEntry> list) => BarLayout(
    start: zone == BarZone.start ? list : start,
    center: zone == BarZone.center ? list : center,
    end: zone == BarZone.end ? list : end,
    extra: extra,
  );

  /// The same layout with one module turned on or off, in its place.
  BarLayout withEnabled(String id, bool enabled) {
    final zone = zoneOf(id);
    if (zone == null) return this;
    return _with(zone, [
      for (final e in this[zone]) e.id == id ? e.withEnabled(enabled) : e,
    ]);
  }

  /// The same layout with one choice of a module changed.
  BarLayout withOption(String id, String name, Object value) {
    final zone = zoneOf(id);
    if (zone == null) return this;
    return _with(zone, [
      for (final e in this[zone]) e.id == id ? e.withOption(name, value) : e,
    ]);
  }

  /// The same layout with the first values of a module.
  BarLayout withoutOptions(String id) {
    final zone = zoneOf(id);
    if (zone == null) return this;
    return _with(zone, [
      for (final e in this[zone]) e.id == id ? e.withoutOptions() : e,
    ]);
  }

  /// The same layout with one entry in the place of the one with its id.
  BarLayout withEntry(BarEntry entry) {
    final zone = zoneOf(entry.id);
    if (zone == null) return this;
    return _with(zone, [
      for (final e in this[zone]) e.id == entry.id ? entry : e,
    ]);
  }

  /// The same layout with a module on, at the end of the zone it starts in.
  /// For [spacerPrefix] alone it is a new spacer.
  BarLayout add(String id) {
    if (id == spacerPrefix) return addSpacer(BarZone.end);
    final zone = initial.zoneOf(id) ?? zoneOf(id);
    if (zone == null) return this;
    return moveShown(id, zone, this[zone].length, (e) => e.enabled);
  }

  /// Takes a module off the bar. A spacer goes for good.
  BarLayout remove(String id) =>
      id.startsWith(spacerPrefix) ? without(id) : withEnabled(id, false);

  /// The same layout with a module on, before the one that is number [index]
  /// of those in [zone] that somebody can see.
  BarLayout moveShown(
    String id,
    BarZone zone,
    int index,
    bool Function(BarEntry) shows,
  ) {
    if (id == spacerPrefix) {
      final more = addSpacer(zone);
      return more.moveShown(more[zone].last.id, zone, index, shows);
    }
    final rest = without(id)[zone];
    final shown = [
      for (final (i, e) in rest.indexed)
        if (shows(e)) i,
    ];
    return withEnabled(
      id,
      true,
    ).move(id, zone, index < shown.length ? shown[index] : rest.length);
  }

  /// The same layout with one more spacer at the end of [zone].
  BarLayout addSpacer(BarZone zone) {
    var n = 1;
    while (entry('$spacerPrefix$n') != null) {
      n++;
    }
    return _with(zone, [...this[zone], BarEntry('$spacerPrefix$n')]);
  }

  /// The same layout without a module. Only for spacers: other modules turn
  /// off, and keep their place.
  BarLayout without(String id) {
    final zone = zoneOf(id);
    if (zone == null) return this;
    return _with(zone, [
      for (final e in this[zone])
        if (e.id != id) e,
    ]);
  }

  /// The same layout with one module at [index] of [zone]. The index counts
  /// the modules that are there without it.
  BarLayout move(String id, BarZone zone, int index) {
    final from = zoneOf(id), moved = entry(id);
    if (from == null || moved == null) return this;
    final rest = without(id);
    final list = [...rest[zone]];
    list.insert(index.clamp(0, list.length), moved);
    return rest._with(zone, list);
  }

  @override
  bool operator ==(Object other) =>
      other is BarLayout &&
      listEquals(other.start, start) &&
      listEquals(other.center, center) &&
      listEquals(other.end, end) &&
      _same(other.extra, extra);
  @override
  int get hashCode => Object.hash(
    Object.hashAll(start),
    Object.hashAll(center),
    Object.hashAll(end),
  );
}
