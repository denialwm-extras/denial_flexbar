// SPDX-License-Identifier: GPL-3.0-only
/// Finds a place for every item along the bar.
///
/// When the items need more room than there is, all of them shrink one step at
/// a time, and then they leave one by one for the More button. Nothing ever
/// overlaps.
library;

import 'dart:math';

import 'layout_model.dart';

/// From this number on, an item leaves only when nothing else can.
const lastToLeave = 12;

/// How many steps an item can shrink.
const fitStages = 5;

class FitItem {
  const FitItem({
    required this.id,
    required this.zone,
    required this.sizes,
    this.leave,
    this.joins = false,
    this.first = const [],
    this.last = const [],
  });

  final String id;
  final BarZone zone;

  /// The length at each step. Zero is out of the bar.
  final List<double> sizes;

  /// The lowest number leaves first. Without one it always stays.
  final int? leave;

  /// Whether it is one of the few that leave after all others.
  bool get stays => leave == null || leave! >= lastToLeave;

  /// Shares one background with a neighbor that does it too.
  final bool joins;

  /// What can leave one by one: [first] before any item does, and [last]
  /// after all of them.
  final List<FitPiece> first, last;

  double at(int stage) => sizes[min(stage, sizes.length - 1)];
}

/// A piece of an item, and the length of the item without it and without the
/// pieces before it.
typedef FitPiece = ({String id, double size});

/// A length along the bar.
typedef FitPlace = ({double offset, double size});

class FitPlan {
  FitPlan({required this.level});

  /// The step, and after the last one also how many items left.
  final int level;

  /// The length of everything that shows.
  double needed = 0;
  int get stage => min(level, fitStages - 1);
  final places = <String, FitPlace>{};

  /// The backgrounds that more than one item shares.
  final groups = <FitPlace>[];
  final zones = <BarZone, FitPlace>{};

  /// The middle of the space between two items or groups.
  final separators = <double>[];

  /// The items and the pieces that left, in the order of the bar.
  final hidden = <String>[];
}

class FitSpace {
  const FitSpace({
    required this.length,
    required this.gap,
    this.groupPad = 0,
    this.zonePad = 0,
    this.zoneGap,
    this.pixel = 1,
    this.moreSize = 0,
  });

  final double length;

  /// Between two items, and at the ends of a shared background.
  final double gap, groupPad;

  /// At the ends of a zone, and between two of them.
  final double zonePad;
  final double? zoneGap;

  /// One device pixel. Every edge is on one.
  final double pixel;

  /// The length of the More button.
  final double moreSize;
}

/// The id of the More button in a plan.
const moreId = 'more';

/// A step with more room is taken only with this much to spare, so that a text
/// that changes does not move the bar back and forth.
const fitSpare = 24.0;

FitPlan fit(List<FitItem> items, FitSpace space, {int previous = 0}) {
  final pixel = space.pixel;
  double down(double v) => (v / pixel + 1e-6).floorToDouble() * pixel;
  double up(double v) => (v / pixel - 1e-6).ceilToDouble() * pixel;
  final room = down(space.length), gap = up(space.gap);
  final groupPad = up(space.groupPad), zonePad = up(space.zonePad);
  final zoneGap = up(space.zoneGap ?? space.gap);

  final leaving = [
    for (final item in items)
      if (item.leave != null && item.sizes.first > 0) item,
  ]..sort((a, b) => a.leave!.compareTo(b.leave!));
  // What leaves, one after the other, and the size of what stays of it.
  final steps = <({String item, String id, double size})>[
    for (final item in items)
      for (final piece in item.first)
        (item: item.id, id: piece.id, size: piece.size),
    for (final item in leaving) (item: item.id, id: item.id, size: 0),
    for (final item in items)
      for (final piece in item.last)
        (item: item.id, id: piece.id, size: piece.size),
  ];

  FitPlan plan(int level) {
    final plan = FitPlan(level: level), stage = plan.stage;
    final done = steps.take(max(0, level - fitStages + 1));
    final left = {for (final step in done) step.id};
    final sizes = {for (final step in done) step.item: step.size};
    double sizeOf(FitItem item) => sizes[item.id] ?? item.at(stage);
    final shown = [
      for (final item in items)
        if (sizeOf(item) > 0) item,
    ];
    final visible = {for (final item in shown) item.id};
    plan.hidden.addAll([
      for (final item in items) ...[
        for (final piece in item.first.followedBy(item.last))
          if (left.contains(piece.id)) piece.id,
        if (stage == fitStages - 1 &&
            item.leave != null &&
            item.sizes.first > 0 &&
            !visible.contains(item.id))
          item.id,
      ],
    ]);
    if (plan.hidden.isNotEmpty && space.moreSize > 0) {
      // Before the items at the end that leave last, such as Power.
      var at = shown.length;
      while (at > 0 &&
          shown[at - 1].zone == BarZone.end &&
          shown[at - 1].stays) {
        at--;
      }
      shown.insert(
        at,
        FitItem(id: moreId, zone: BarZone.end, sizes: [space.moreSize]),
      );
    }

    // One zone from its own start.
    double lay(BarZone zone, void Function(void Function(double by))? place) {
      final list = [
        for (final item in shown)
          if (item.zone == zone) item,
      ];
      if (list.isEmpty) return 0;
      var at = zonePad;
      final moves = <void Function(double)>[];
      for (var i = 0; i < list.length;) {
        var last = i;
        while (list[i].joins &&
            last + 1 < list.length &&
            list[last + 1].joins) {
          last++;
        }
        if (i > 0) {
          final middle = at + gap / 2;
          moves.add((by) => plan.separators.add(by + middle));
          at += gap;
        }
        final from = at, joined = last > i;
        if (joined) at += groupPad;
        for (final item in list.sublist(i, last + 1)) {
          final offset = at, size = up(sizeOf(item));
          moves.add(
            (by) => plan.places[item.id] = (
              offset: by + offset,
              size: max(0, min(size, room - by - offset)),
            ),
          );
          at += size;
        }
        if (joined) {
          at += groupPad;
          final size = at - from;
          moves.add(
            (by) => plan.groups.add((
              offset: by + from,
              size: max(0, min(size, room - by - from)),
            )),
          );
        }
        i = last + 1;
      }
      place?.call((by) {
        for (final move in moves) {
          move(by);
        }
      });
      return at + zonePad;
    }

    final lengths = {for (final z in BarZone.values) z: lay(z, null)};
    void put(BarZone zone, double at) {
      if (lengths[zone] == 0) return;
      lay(zone, (move) => move(at));
      plan.zones[zone] = (offset: at, size: min(lengths[zone]!, room - at));
    }

    final [start, center, end] = [for (final z in BarZone.values) lengths[z]!];
    put(BarZone.start, 0);
    final endAt = max(0.0, room - end);
    // In the middle of the bar, or beside a zone that reaches into it.
    final first = start == 0 ? 0.0 : start + zoneGap;
    final latest = (end == 0 ? room : endAt - zoneGap) - center;
    put(BarZone.center, max(first, min(latest, down((room - center) / 2))));
    put(BarZone.end, endAt);
    plan.needed =
        lengths.values.fold(0.0, (sum, l) => sum + l) +
        max(0, lengths.values.where((l) => l > 0).length - 1) * zoneGap;
    return plan;
  }

  final last = fitStages - 1 + steps.length;
  for (var level = 0; level < last; level++) {
    final now = plan(level);
    final spare = level < previous ? fitSpare : 0;
    if (now.needed + spare <= room + 1e-6) return now;
  }
  return plan(last);
}
