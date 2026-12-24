// SPDX-License-Identifier: GPL-3.0-only
/// What an item is to the bar: its choices, its length and how it is drawn.
library;

import 'package:denial_flutter_sdk/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../fit.dart';
import '../layout_model.dart';
import '../space.dart';
import '../state/player_hold.dart';
import '../state/popup.dart';

/// Where an item is and what it can use.
class BarScope {
  const BarScope({
    required this.services,
    required this.strings,
    required this.monitorId,
    this.bar = 0,
    required this.space,
    required this.player,
    required this.clock,
    required this.popupAt,
  });

  final ShellServices services;
  final ShellStrings strings;
  final int monitorId;

  /// The number of the bar.
  final int bar;
  final BarSpace space;
  final PlayerHold player;
  final ClockWords clock;

  /// A popup beside a box of the bar, or beside one point of that box.
  final BarPopup Function(
    BuildContext box,
    BarPopupKind kind, {
    String? item,
    Offset? at,
  })
  popupAt;

  /// The same, with the size of the content that somebody chose for an item.
  BarScope of(BarEntry entry) => BarScope(
    services: services,
    strings: strings,
    monitorId: monitorId,
    bar: bar,
    space: space.scaled(itemScale(entry) ?? space.scale),
    player: player,
    clock: clock,
    popupAt: popupAt,
  );
}

/// How Denial writes the time in the language of the user.
typedef ClockWords = ({bool hours24, String Function(DateTime day) weekday});

/// The option of every item for the size of its content.
const sizeOption = ItemChoice('size', 'Size', {
  'bar': 'Bar',
  'small': 'Small',
  'medium': 'Medium',
  'large': 'Large',
});

/// Null for the size of the whole bar.
double? itemScale(BarEntry entry) => switch (sizeOption.of(entry)) {
  'small' => 0.85,
  'medium' => 1,
  'large' => 1.2,
  _ => null,
};

/// Something that can be chosen for one item.
@immutable
sealed class ItemOption {
  const ItemOption(this.id, this.label);
  final String id, label;
}

/// A part of an item that can be turned off.
class BarPart extends ItemOption {
  const BarPart(
    super.id,
    super.label, {
    this.initial = true,
    this.content = true,
    this.note,
  });
  final bool initial;

  /// More about it, such as the name of a graphics card.
  final String? note;

  /// Whether it takes room by itself. Without any such part the item takes no
  /// room at all.
  final bool content;

  bool of(BarEntry entry) => entry.shows(id, initial: initial);
}

/// One of a few. The first one is the default.
class ItemChoice extends ItemOption {
  const ItemChoice(super.id, super.label, this.values, {this.note});
  final Map<String, String> values;

  /// Below it.
  final String? note;

  String of(BarEntry entry) => switch (entry.options[id]) {
    final String value when values.containsKey(value) => value,
    _ => values.keys.first,
  };
}

/// A number.
class ItemLevel extends ItemOption {
  const ItemLevel(
    super.id,
    super.label, {
    required this.initial,
    required this.min,
    required this.max,
    this.step = 1,
    this.unit = '',
  });
  final double initial, min, max, step;
  final String unit;

  double of(BarEntry entry) => (entry.number(id) ?? initial).clamp(min, max);
}

/// The title of the options after it.
class ItemHeading extends ItemOption {
  const ItemHeading(String label) : super('', label);
}

/// What the More popup shows for an item that has no room.
typedef BarRow = ({String? value, VoidCallback? open});

@immutable
abstract class BarModule {
  const BarModule(
    this.id,
    this.name,
    this.icon, {
    this.leave,
    this.joins = false,
    this.popup,
  });

  /// As in the saved layout.
  final String id;
  final String name;
  final IconData icon;

  /// See `FitItem`.
  final int? leave;
  final bool joins;

  /// The popup that a click opens.
  final BarPopupKind? popup;

  /// Its icon in the lists.
  Widget picture(double size, Color color) =>
      Icon(icon, size: size, color: color);

  /// What can be chosen, beside the size.
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [];

  /// The entry after somebody changed one of its [options].
  BarEntry tidy(BarEntry entry, List<ItemOption> options) => entry;

  /// Whether every part is off.
  bool isEmpty(BarEntry entry, List<ItemOption> options) {
    final parts = options.whereType<BarPart>().where((part) => part.content);
    return parts.isNotEmpty && !parts.any((part) => part.of(entry));
  }

  /// The length at each step, zero when there is nothing to show. This runs
  /// for the whole bar, so it watches only what can change a length.
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry);

  /// The parts of the item that go to More one by one: some before any item
  /// does, and some only after all of them.
  ({List<FitPiece> first, List<FitPiece> last}) pieces(
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
  ) => const (first: [], last: []);

  /// The item at one of the steps. It rebuilds alone. When [joined], it has
  /// no background of its own.
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  });

  /// The item as a row of the More popup.
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) =>
      (value: null, open: null);

  /// A click on that row, from the More popup of [monitorId].
  void openRow(
    BarRow row,
    ShellServices services,
    BarEntry? entry,
    int? monitorId,
  ) => row.open?.call();
}
