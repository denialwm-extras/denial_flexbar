// SPDX-License-Identifier: GPL-3.0-only
import 'dart:math';

import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../look.dart';
import '../space.dart';
import '../state/popup.dart';
import 'button.dart';
import 'module.dart';

/// The size that Denial gives an icon, and the space between two.
const trayIcon = 22.0, trayGap = 4.0;

/// The tray icons with their menus, all drawn by Denial. The ones without
/// room are behind an arrow.
class TrayModule extends BarModule {
  const TrayModule()
    : super(
        'tray',
        'System tray',
        Icons.apps_outage_rounded,
        leave: 10,
        popup: BarPopupKind.tray,
      );

  static const _more = BarPart('arrow', 'Arrow for more icons', content: false),
      _icons = ItemLevel('icons', 'Icons', initial: 3, min: 0, max: 12);
  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_more, _icons];

  static double _pad(BarSpace space) =>
      space.itemEnd(space.small ? 3 : 6, 18, 4);
  static double _arrow(BarSpace space) => max(22, space.icon);

  /// How many icons show, of [count]. One more takes no more room than the
  /// arrow, so the arrow never hides a single icon.
  int _shown(BarSpace space, BarEntry entry, int count, int stage) {
    final chosen = _icons.of(entry).round();
    final most = stage > 3 ? 0 : min(chosen, stage > 0 ? 2 : chosen);
    if (!_more.of(entry)) return min(count, most);
    return count <= most + (most == 0 ? 0 : 1) ? count : most;
  }

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) {
    if (!ref.watch(scope.services.trayVisible)) return const [0];
    final count = ref.watch(
      scope.services.trayItemIds.select((ids) => ids.length),
    );
    if (count == 0) return const [0];
    final space = scope.space;
    final arrow = _more.of(entry);
    return [
      for (var stage = 0; stage < 5; stage++)
        switch (_shown(space, entry, count, stage)) {
          0 when !arrow => 0,
          final shown => space.up(
            2 * _pad(space) +
                shown * trayIcon +
                max(0, shown - 1) * trayGap +
                (arrow && shown < count ? _arrow(space) : 0),
          ),
        },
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
    final space = scope.space, horizontal = space.horizontal;
    final ids = ref.watch(scope.services.trayItemIds).toList();
    final shown = _shown(space, entry, ids.length, stage);
    final axis = horizontal ? Axis.horizontal : Axis.vertical;
    return Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: space.around,
            child: ItemFrame(
              space: space,
              group: !joined,
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Padding(
          padding: horizontal
              ? EdgeInsets.symmetric(horizontal: _pad(space))
              : EdgeInsets.symmetric(vertical: _pad(space)),
          child: Flex(
            direction: axis,
            children: [
              if (shown > 0)
                // An app menu opens with the right button on its icon.
                ShellInputRegion(
                  debugLabel: 'Flex bar tray',
                  child: Padding(
                    padding: space.around,
                    child: Center(
                      child: scope.services.buildSystemTray(
                        context,
                        horizontal: horizontal,
                        itemIds: ids.take(shown).toList(),
                      ),
                    ),
                  ),
                ),
              if (_more.of(entry) && shown < ids.length)
                Expanded(
                  child: Builder(
                    builder: (context) => ModuleButton(
                      scope: scope,
                      item: id,
                      label: 'All tray icons',
                      group: false,
                      popup: popup,
                      child: BarIcon(
                        horizontal
                            ? Icons.chevron_right_rounded
                            : Icons.expand_more_rounded,
                        space,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
