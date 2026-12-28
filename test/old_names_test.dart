// SPDX-License-Identifier: GPL-3.0-only
/// What was saved as `denial_flexbar` is kept under the new name.
library;

import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/panels.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/state/old_names.dart';
import 'package:licorice_flexbar/state/shell_action.dart';

import 'bars_panel_test.dart' show bar, barsOf;
import 'fakes.dart';
import 'hands.dart';

Map<String, Object> old(Map<String, Object> options) => {
  for (final MapEntry(:key, :value) in options.entries)
    key.replaceFirst('licorice_flexbar', 'denial_flexbar'): value,
};

class _Toggle implements ShellAction {
  const _Toggle(this.id);
  @override
  final String id;
  @override
  String get provider => 'Sidebar';
  @override
  String label(BuildContext context) => id;
  @override
  String description(BuildContext context) => 'Opens or closes it';
  @override
  void invoke(ShellActionContext context) {}
}

void main() {
  test('only names of the old package that have no new value', () {
    expect(
      optionsToCarryOver(const {
        'denial_flexbar.a': 1,
        'denial_flexbar.b': 2,
        'licorice_flexbar.b': 3,
        'denial_flexbarx.c': 4,
      }),
      {'licorice_flexbar.a': 1},
    );
  });

  testWidgets('two bars come back as they were', (tester) async {
    final had = {
      // A Taskbar without the apps, which nobody chose just now.
      styleOption.id: 'taskbar',
      ...layoutOf(BarLayout.initial.remove('clock')),
      ...bar(1, PanelEdge.bottom, options: {styleOption.id: 'islands'}),
    };
    final desk = Desk(options: old(had));
    await desk.show(tester);
    await settle(tester);
    final values = desk.settings.state.plugins.values;
    for (final MapEntry(:key, :value) in had.entries) {
      expect(values[key], value, reason: key);
    }
    expect(
      {...values},
      {...old(had), ...had},
      reason: 'nothing else is written',
    );
    final bars = barsOf(desk);
    expect(
      [
        for (final b in bars)
          if (b.on) b.side,
      ],
      [PanelEdge.top, PanelEdge.bottom],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the clock finds the sidebar under either name', (tester) async {
    for (final (names, found) in [
      (['denial_sidebar.toggle'], 'denial_sidebar.toggle'),
      (['denial_sidebar.toggle', sidebarAction], sidebarAction),
      (['other.toggle'], null),
    ]) {
      final desk = Desk()..actions = [for (final n in names) _Toggle(n)];
      await desk.show(tester);
      await settle(tester);
      expect(shellAction(sidebarAction)?.id, found);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
