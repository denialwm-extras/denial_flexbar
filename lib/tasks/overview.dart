// SPDX-License-Identifier: GPL-3.0-only
/// The first page: the whole computer in rings, the disks, the networks, and
/// the apps below. SPEC 23.2.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/parts.dart';
import '../smooth.dart';
import 'confirm.dart';
import 'feed.dart';
import 'graphs.dart';
import 'manager.dart';
import 'model.dart';
import 'numbers.dart';
import 'page.dart';
import 'parts.dart';
import 'window.dart';

/// The chosen card, or the first one when it is gone.
int chosenCard(List<CardLoad> cards, String saved) =>
    max(0, cards.indexWhere((card) => card.id == saved));

String degrees(double celsius) => '${celsius.round()} °C';

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key, required this.window});
  final TaskWindowState window;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListenableBuilder(
        listenable: window.feed,
        builder: (context, _) => _System(window),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: TablePage(window: window, page: TaskPage.overview),
      ),
    ],
  );
}

class _System extends ConsumerWidget {
  const _System(this.window);
  final TaskWindowState window;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PopupLook.of(context).colors;
    final feed = window.feed, use = feed.system;
    final waits = feed.readings < 2;
    final cards = window.cards;
    final at = chosenCard(
      cards,
      ref.watch(shellSettingsProvider.select(cardOption.read)),
    );
    final card = cards.elementAtOrNull(at);
    final chip = use?.cards.where((it) => it.id == card?.id).firstOrNull;
    final low = window.area < 800;
    // A card that says nothing at all has no ring.
    final hasCard =
        card != null &&
        (cards.length > 1 ||
            card.load != null ||
            card.temperature != null ||
            chip?.total != null);
    Widget pair(double height, Widget a, Widget b) => SizedBox(
      height: height * max(1, MediaQuery.textScalerOf(context).scale(1)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: TaskCard(child: a)),
          const SizedBox(width: 8),
          Expanded(child: TaskCard(child: b)),
        ],
      ),
    );
    Widget rings(List<Widget> all) => Row(
      children: [
        for (final (i, ring) in all.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: ring),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pair(
          window.slim ? 124 : 132,
          rings([
            _RingOf(
              'CPU',
              share: use?.cpu,
              low: low,
              color: colors.ink,
              notes: waits
                  ? const ['Reading…']
                  : [
                      if (window.heat case final heat?) degrees(heat),
                      if (use?.hertz case final hertz?)
                        '${(hertz / 1e9).toStringAsFixed(1)} GHz',
                    ],
            ),
            if (hasCard)
              _RingOf(
                cards.length > 1 ? 'GPU ${at + 1}' : 'GPU',
                share: waits ? null : card.load,
                low: low,
                color: colors.ink,
                notes: waits
                    ? const ['Reading…']
                    : [
                        if (card.temperature case final heat?) degrees(heat),
                        if (chip case CardUse(:final used?, :final total?))
                          () {
                            final (a, b) = memoryPair(used, total);
                            return '$a / $b';
                          }(),
                      ],
                onTap: cards.length < 2
                    ? null
                    : (context) => _chooseCard(context, ref, cards, at),
              ),
          ]),
          rings([
            _RingOf(
              'Memory',
              share: use == null || use.memoryTotal == 0
                  ? null
                  : use.memoryUsed / use.memoryTotal,
              low: low,
              color: colors.ink,
              notes: [
                if (use != null && use.memoryTotal > 0) ...[
                  memorySize(use.memoryUsed),
                  'of ${memorySize(use.memoryTotal)}',
                ],
              ],
            ),
            if (use != null && use.swapTotal > 0)
              _RingOf(
                'Swap',
                share: use.swapUsed / use.swapTotal,
                low: low,
                color: colors.dim,
                notes: [
                  memorySize(use.swapUsed),
                  'of ${memorySize(use.swapTotal)}',
                ],
              ),
          ]),
        ),
        if (!window.slim) ...[
          const SizedBox(height: 8),
          pair(
            116,
            _Disks(window, use?.disks ?? const []),
            _Networks(window, use?.nets ?? const []),
          ),
        ],
      ],
    );
  }

  void _chooseCard(
    BuildContext context,
    WidgetRef ref,
    List<CardLoad> cards,
    int at,
  ) {
    final chips = window.feed.system?.cards ?? const <CardUse>[];
    window.openMenu(
      context,
      width: 230,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, card) in cards.indexed)
            MenuItem(
              'GPU ${i + 1}',
              note:
                  chips.where((it) => it.id == card.id).firstOrNull?.model ??
                  card.label,
              on: i == at,
              autofocus: i == at,
              onTap: () {
                cardOption.save(ref, card.id);
                window.closeMenu();
              },
            ),
        ],
      ),
    );
  }
}

/// A ring with its number inside, and its name beside it or below.
class _RingOf extends StatelessWidget {
  const _RingOf(
    this.name, {
    required this.share,
    required this.notes,
    required this.low,
    required this.color,
    this.onTap,
  });
  final String name;
  final double? share;
  final List<String> notes;

  /// Small, with the name below. What does not fit is in the tooltip.
  final bool low;
  final Color color;
  final ValueChanged<BuildContext>? onTap;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final said = spoken(
      '$name, ${share == null ? 'not known' : percent(share)}'
      '${notes.isEmpty ? '' : ', ${notes.join(', ')}'}',
    );
    final title = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: look.body.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: low ? 12 : 13,
      ),
    );
    final head = onTap == null
        ? title
        : Builder(
            builder: (context) => Press(
              onTap: () => onTap!(context),
              label: '$name, choose the card',
              radius: 6,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: title),
                  Icon(Icons.expand_more_rounded, size: 18, color: colors.dim),
                ],
              ),
            ),
          );
    final ring = Semantics(
      label: said,
      child: ExcludeSemantics(
        child: Gauge(
          share,
          size: low ? 72 : 104,
          color: color,
          track: colors.text.withValues(alpha: 0.14),
          child: Text(
            percent(share),
            style: look.title.copyWith(fontSize: low ? 15 : 20, height: 1),
          ),
        ),
      ),
    );
    if (low) {
      return Tooltip(
        message: notes.join('\n'),
        excludeFromSemantics: true,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [ring, const SizedBox(height: 4), head],
          ),
        ),
      );
    }
    return Row(
      children: [
        ring,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              head,
              for (final note in notes)
                ExcludeSemantics(
                  // A number is never cut.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(note, maxLines: 1, style: look.note),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The name of a card, and a way to all of its entries when some do not fit.
class _Cap extends StatelessWidget {
  const _Cap(this.name, {required this.all, required this.fits, this.onAll});
  final String name;
  final int all, fits;
  final ValueChanged<BuildContext>? onAll;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            name,
            style: look.body.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (all > fits)
          Builder(
            builder: (context) => Press(
              onTap: () => onAll!(context),
              label: 'All $all, $name',
              radius: 6,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'All $all',
                    style: look.note.copyWith(
                      color: look.colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 16,
                    color: look.colors.ink,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Disks extends StatelessWidget {
  const _Disks(this.window, this.all);
  final TaskWindowState window;
  final List<DiskUse> all;

  @override
  Widget build(BuildContext context) {
    final some = all.take(4).toList();
    return ClipRect(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Cap(
            'Disks',
            all: all.length,
            fits: 4,
            onAll: (context) => window.openMenu(
              context,
              width: 380,
              builder: (context) => _Live(
                window,
                (use) => [for (final disk in use.disks) _Disk(disk)],
              ),
            ),
          ),
          if (some.length < 3)
            for (final disk in some) _Disk(disk)
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final side in const [0, 1]) ...[
                  if (side > 0) const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      children: [
                        for (final (i, disk) in some.indexed)
                          if (i % 2 == side) _Disk(disk),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// A list in a menu that still follows the readings.
class _Live extends StatelessWidget {
  const _Live(this.window, this.rows);
  final TaskWindowState window;
  final List<Widget> Function(SystemUse) rows;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: window.feed,
    builder: (context, _) => Focus(
      autofocus: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: switch (window.feed.system) {
            final use? => rows(use),
            null => const [],
          },
        ),
      ),
    ),
  );
}

class _Disk extends StatelessWidget {
  const _Disk(this.disk);
  final DiskUse disk;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final said = diskPair(disk.used, disk.total);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Semantics(
        label: spoken('${disk.name}, $said'),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Tooltip(
                      message: disk.name,
                      child: Text(
                        disk.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: look.note.copyWith(color: colors.text),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(said, style: look.note),
                ],
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 6,
                child: DecoratedBox(
                  decoration: SmoothBox(
                    borderRadius: BorderRadius.circular(3),
                    color: colors.text.withValues(alpha: 0.14),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: disk.share.clamp(0.0, 1.0),
                    child: DecoratedBox(
                      decoration: SmoothBox(
                        borderRadius: BorderRadius.circular(3),
                        color: disk.share >= 0.9 ? colors.error : colors.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Networks extends StatelessWidget {
  const _Networks(this.window, this.all);
  final TaskWindowState window;
  final List<NetUse> all;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Cap(
          'Networks',
          all: all.length,
          fits: 3,
          onAll: (context) => window.openMenu(
            context,
            width: 380,
            builder: (context) =>
                _Live(window, (use) => [for (final net in use.nets) _Net(net)]),
          ),
        ),
        for (final net in all.take(3)) _Net(net),
        if (all.isEmpty && window.feed.system != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Not connected', style: PopupLook.of(context).note),
          ),
      ],
    ),
  );
}

class _Net extends StatelessWidget {
  const _Net(this.net);
  final NetUse net;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final number = look.note.copyWith(
      color: colors.text,
      fontWeight: FontWeight.w600,
    );
    List<Widget> way(IconData icon, Color color, double? value) => [
      Icon(icon, size: 13, color: color),
      const SizedBox(width: 3),
      SizedBox(
        width: 64,
        child: Text(speed(value), maxLines: 1, style: number),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Semantics(
        label: spoken(
          '${net.name}, download ${speed(net.down)}, '
          'upload ${speed(net.up)}',
        ),
        child: ExcludeSemantics(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  net.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: look.note.copyWith(color: colors.text),
                ),
              ),
              ...way(Icons.south_rounded, colors.ink, net.down),
              const SizedBox(width: 4),
              ...way(Icons.north_rounded, colors.dim, net.up),
            ],
          ),
        ),
      ),
    );
  }
}
