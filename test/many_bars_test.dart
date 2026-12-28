// SPDX-License-Identifier: GPL-3.0-only
/// The same items on more than one bar, a popup between two bars, and what
/// bars cost that nobody uses. SPEC 21.4 and 21.8.
library;

import 'package:licorice_flexbar/bar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/modules/apps.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/menu_cards.dart';
import 'package:licorice_flexbar/popups/options_card.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/state/bars.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';

Map<String, Object> bar(
  int number,
  PanelEdge side, [
  Map<String, Object> options = const {},
]) => {
  barKey(number, barStateOption.id): BarState.on.name,
  if (number > 0) barKey(number, 'licorice_flexbar.side'): side.name,
  for (final MapEntry(:key, :value) in options.entries)
    barKey(number, key): value,
};

BarLayout only(List<String> ids) =>
    ids.fold(emptyLayout, (layout, id) => layout.withEnabled(id, true));

/// The bar on one side of the screen.
Finder on(PanelEdge side) =>
    find.byWidgetPredicate((w) => w is FlexBar && w.side == side);
Finder inside(PanelEdge side, Finder what) =>
    find.descendant(of: on(side), matching: what);

/// The popup that is open, with its background.
Rect popupRect(WidgetTester tester, Finder card) => tester.getRect(
  find.ancestor(of: card, matching: find.byType(SingleChildScrollView)).first,
);

void main() {
  setUpAll(loadFonts);

  testWidgets('the tray is whole on two bars', (tester) async {
    final tray = layoutOf(only(['tray']));
    final desk = Desk(
      first: environment(thickness: 40),
      options: {...tray, ...bar(1, PanelEdge.bottom, tray)},
    );
    desk.container.read(desk.computer.trayCell.notifier).set([
      for (var i = 0; i < 6; i++) '$i',
    ]);
    await desk.show(tester);
    for (final side in [PanelEdge.top, PanelEdge.bottom]) {
      expect(inside(side, find.byKey(const ValueKey('tray 0'))), findsOne);
      // The popup is for the bar that it was opened from.
      await tester.tap(inside(side, find.byIcon(Icons.chevron_right_rounded)));
      await settle(tester);
      expect(barPopup.popup!.kind, BarPopupKind.tray);
      expect(barPopup.popup!.bar, side == PanelEdge.top ? 0 : 1);
      barPopup.close();
      await settle(tester);
    }
    // One icon less, on both.
    desk.container.read(desk.computer.trayCell.notifier).set(['1', '2']);
    await tester.pump();
    expect(find.byKey(const ValueKey('tray 0')), findsNothing);
    expect(find.byKey(const ValueKey('tray 1')), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a popup is clear of the bar next to it, and gets the clicks', (
    tester,
  ) async {
    final desk = Desk(
      first: environment(thickness: 40),
      options: {
        ...layoutOf(emptyLayout),
        for (final (number, side) in [
          (1, PanelEdge.bottom),
          (2, PanelEdge.left),
          (3, PanelEdge.right),
        ])
          ...bar(number, side, layoutOf(emptyLayout)),
      },
    );
    await desk.show(tester);
    final bars = [for (final side in barEdges) tester.getRect(on(side))];
    // Where two bars meet, from each of them.
    for (final (at, number) in [
      (const Offset(4, 20), 0),
      (const Offset(1916, 20), 0),
      (const Offset(4, 1060), 1),
      (const Offset(1916, 1060), 1),
      (const Offset(20, 50), 2),
      (const Offset(20, 1030), 2),
      (const Offset(1900, 50), 3),
      (const Offset(1900, 1030), 3),
    ]) {
      await tester.tapAt(at, buttons: 2);
      await settle(tester);
      expect(barPopup.popup!.bar, number, reason: '$at');
      final popup = popupRect(tester, find.byType(MenuCard));
      for (final bar in bars) {
        final both = popup.intersect(bar);
        expect(
          both.width <= 0.01 || both.height <= 0.01,
          isTrue,
          reason: '$at: $popup and $bar',
        );
      }
      final before = desk.windowClicks;
      await tester.tap(find.text('Add item'));
      await settle(tester);
      expect(desk.windowClicks, before);
      expect(barPopup.popup, isNotNull);
      barPopup.close();
      await settle(tester);
    }
  });

  testWidgets('the options of an item are the ones of its bar', (tester) async {
    for (final id in ['workspaces', 'usage']) {
      final items = layoutOf(only([id]));
      final desk = Desk(
        first: environment(thickness: 40),
        options: {...items, ...bar(1, PanelEdge.bottom, items)},
      );
      await desk.show(tester);
      final first = layoutOption.read(desk.settings.state);
      await tester.tap(inside(PanelEdge.bottom, module(id)), buttons: 2);
      await settle(tester);
      await tester.tap(find.byType(PopupRow).first);
      await settle(tester);
      expect(find.byType(OptionsCard), findsOneWidget);
      final choice = find
          .descendant(
            of: find.byType(OptionsCard),
            matching: find.byType(PopupSetting),
          )
          .first;
      await tester.ensureVisible(choice);
      await tester.tap(choice);
      await settle(tester);
      expect(layoutOption.read(desk.settings.state), first, reason: id);
      expect(
        layoutOption.read(settingsOfBar(desk.settings.state, 1)),
        isNot(first),
        reason: id,
      );
      barPopup.close();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Restore defaults is for one bar, and says so', (tester) async {
    final items = layoutOf(only(['clock']));
    final desk = Desk(
      first: environment(thickness: 40),
      options: {...items, ...bar(1, PanelEdge.bottom, items)},
    );
    await desk.show(tester);
    await tester.tapAt(const Offset(300, 1060), buttons: 2);
    await settle(tester);
    await tester.tap(find.text('Restore defaults'));
    await settle(tester);
    expect(find.textContaining('of this bar go back'), findsOneWidget);
    expect(find.textContaining('the other bars'), findsOneWidget);
    await tester.tap(find.text('Restore'));
    await settle(tester);
    expect(layoutOption.read(settingsOfBar(desk.settings.state, 1)), isEmpty);
    expect(layoutOption.read(desk.settings.state), items[layoutOption.id]);
    expect(readBars(desk.settings.state), hasLength(2));
  });

  testWidgets('the open apps are on two bars and act on both', (tester) async {
    final apps = layoutOf(only(['apps']));
    final desk = Desk(
      first: environment(thickness: 40),
      options: {
        ...apps,
        ...bar(1, PanelEdge.bottom, {
          ...apps,
          styleOption.id: BarStyle.taskbar.name,
          wideOption.id: 36.0,
        }),
      },
      shell: ShellState(
        windows: const [],
        windowSnapshotSequence: 1,
        locked: false,
      ),
    );
    desk.container.read(desk.computer.appCell.notifier).set(const [
      LaunchableApplication(
        id: 'web.desktop',
        appId: 'web',
        name: 'Web browser',
        windowAppIds: [],
      ),
    ]);
    desk.container.read(desk.computer.windowCell.notifier).set([
      window(id: 5, app: 'web', active: false),
    ]);
    await desk.show(tester);
    for (final side in [PanelEdge.top, PanelEdge.bottom]) {
      desk.computer.calls.clear();
      await tester.tap(inside(side, find.byType(AppMark)));
      await settle(tester);
      expect(desk.computer.calls, ['activate 5'], reason: '$side');
    }
    // The menu is for the bar where it was asked.
    await tester.tap(
      inside(PanelEdge.bottom, find.byType(AppMark)),
      buttons: 2,
    );
    await settle(tester);
    expect(barPopup.popup!.bar, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('four idle bars read and draw as often as one', (tester) async {
    Future<(int, int, int, int)> cost(Map<String, Object> options) async {
      final desk = Desk(
        first: environment(thickness: 40),
        options: {...layoutOf(fullLayout), ...options},
      );
      await desk.show(tester);
      await settle(tester);
      final start = (desk.memoryReads, desk.netReads, desk.batteryReads);
      var frames = 0;
      for (var i = 0; i < 200; i++) {
        if (tester.binding.hasScheduledFrame) frames++;
        await tester.pump(const Duration(milliseconds: 50));
      }
      final reads = (
        desk.memoryReads - start.$1,
        desk.netReads - start.$2,
        desk.batteryReads - start.$3,
      );
      await tester.pumpWidget(const SizedBox());
      return (reads.$1, reads.$2, reads.$3, frames);
    }

    final one = await cost(const {});
    final four = await cost({
      for (final (number, side) in [
        (1, PanelEdge.bottom),
        (2, PanelEdge.left),
        (3, PanelEdge.right),
      ])
        ...bar(number, side, layoutOf(fullLayout)),
    });
    expect(four, one);
  });
}

const barEdges = [
  PanelEdge.top,
  PanelEdge.bottom,
  PanelEdge.left,
  PanelEdge.right,
];
