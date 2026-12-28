// SPDX-License-Identifier: GPL-3.0-only
/// Nothing on the bar has to be there, and there is always a way back.
library;

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/modules/workspaces.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/apps_cards.dart';
import 'package:licorice_flexbar/popups/customize.dart';
import 'package:licorice_flexbar/popups/options_card.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/state/history.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/state/updates.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bar_checks.dart';
import 'fakes.dart';
import 'hands.dart';

/// No item, no background, no groups and no separators.
Map<String, Object> get nothing => {
  ...layoutOf(emptyLayout),
  backgroundOption.id: 'none',
  groupsOption.id: false,
  separatorsOption.id: false,
};

/// The same computer after a restart: only what was saved is there.
Future<Desk> restart(WidgetTester tester, Desk desk) async {
  await tester.pumpWidget(const SizedBox());
  barPopup.close();
  barHistory.forget();
  final next = Desk(first: desk.now, options: saved(desk));
  await next.show(tester);
  return next;
}

Map<String, Object> saved(Desk desk) => {...desk.settings.state.plugins.values};

Future<void> rightClick(WidgetTester tester, Offset at) async {
  await tester.tapAt(
    at,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await settle(tester);
}

/// The middle of the widest place of the bar without an item.
Offset between(WidgetTester tester, Desk desk) {
  final bar = barBounds(desk.now)!, flat = bar.width > bar.height;
  final items = [
    for (final id in shownModules())
      switch (tester.getRect(module(id))) {
        final r when flat => (r.left, r.right),
        final r => (r.top, r.bottom),
      },
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var from = 0.0, to = 0.0;
  for (var i = 1; i < items.length; i++) {
    if (items[i].$1 - items[i - 1].$2 > to - from) {
      (from, to) = (items[i - 1].$2, items[i].$1);
    }
  }
  final middle = (from + to) / 2;
  return flat ? Offset(middle, bar.center.dy) : Offset(bar.center.dx, middle);
}

/// The items made of parts that can all be off.
const hasParts = {
  'usage',
  'clock',
  'title',
  'player',
  'volume',
  'audio',
  'position',
  'network',
  'battery',
  'notifications',
};

Future<void> choose(WidgetTester tester, String label) async {
  final what = find.text(label);
  await tester.ensureVisible(what.first);
  await tester.pump();
  await tester.tap(what.first);
  await settle(tester);
}

/// Runs with the ref of a widget, as the panels do.
Future<void> withRef(
  WidgetTester tester,
  Desk desk,
  void Function(WidgetRef ref) run,
) async {
  final card = tester.element(find.byType(CustomizePanel));
  run(card as WidgetRef);
  await tester.pump();
}

Future<void> closeAll(WidgetTester tester) async {
  barPopup.close();
  await settle(tester);
  await tester.pumpWidget(const SizedBox());
}

/// Opens one of the shapes in Customize bar.
Future<void> openPart(WidgetTester tester, String name) async {
  final row = find.text(name);
  await tester.ensureVisible(row);
  await tester.pump();
  await tester.tap(row);
  await settle(tester);
}

void main() {
  setUpAll(loadFonts);

  group('with nothing on it', () {
    testWidgets('the right button works at each place, also after a restart', (
      tester,
    ) async {
      for (final side in sides) {
        var desk = Desk(
          first: environment(side: side, thickness: 24),
          options: nothing,
        );
        await desk.show(tester);
        for (final again in [false, true]) {
          if (again) desk = await restart(tester, desk);
          expect(shownModules(), isEmpty);
          expect(find.byKey(const ValueKey('body 0')), findsNothing);
          final bar = barBounds(desk.now)!;
          for (final at in [
            bar.topLeft + const Offset(1, 1),
            bar.center,
            bar.bottomRight - const Offset(1, 1),
          ]) {
            await rightClick(tester, at);
            expect(
              find.text('The bar is here, but nothing is on it.'),
              findsOneWidget,
              reason: '${side.name} $at',
            );
            barPopup.close();
            await settle(tester);
          }
          await rightClick(tester, bar.center);
          await choose(tester, 'Customize bar');
          expect(find.byType(CustomizePanel), findsOneWidget);
          expect(find.textContaining('Nothing is on the bar.'), findsOneWidget);
          barPopup.close();
          await settle(tester);
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the shortcut opens Customize in the middle', (tester) async {
      var desk = Desk(options: nothing);
      await desk.show(tester);
      for (final again in [false, true]) {
        if (again) desk = await restart(tester, desk);
        openSettings(desk);
        await settle(tester);
        final panel = tester.getCenter(find.byType(CustomizePanel));
        expect(panel.dx, closeTo(monitor.width / 2, 1));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester);
        expect(find.byType(CustomizePanel), findsNothing);
      }
      // Also over a hidden bar.
      await desk.change(tester, environment(side: PanelEdge.hidden));
      openSettings(desk);
      await settle(tester);
      expect(find.byType(CustomizePanel), findsOneWidget);
    });

    testWidgets('the page in Settings has the items and the background', (
      tester,
    ) async {
      final desk = Desk(options: nothing);
      await desk.show(tester);
      final rows = const FlexBarSettings().rows(
        tester.element(find.byType(Material).first),
      );
      expect([
        for (final row in rows) row.option.id,
      ], containsAll([layoutOption.id, backgroundOption.id, groupsOption.id]));
      // Empty text there is the bar with its first items.
      desk.settings.setPluginOption(layoutOption.id, '');
      await tester.pump();
      expect(shownModules(), contains('clock'));
    });

    testWidgets('Add item puts one there', (tester) async {
      final desk = Desk(options: nothing);
      await desk.show(tester);
      await rightClick(tester, barBounds(desk.now)!.center);
      await choose(tester, 'Add item');
      await choose(tester, 'Clock');
      expect(shownModules(), {'clock'});
      final after = await restart(tester, desk);
      expect(shownModules(), {'clock'});
      expect(after.layout.entry('clock')!.enabled, isTrue);
    });
  });

  testWidgets('the place between items opens the menu of the bar', (
    tester,
  ) async {
    for (final side in sides) {
      for (final style in ['attached', 'floating', 'islands']) {
        for (final background in ['system', 'own', 'none']) {
          final desk = Desk(
            first: environment(side: side, thickness: 48),
            options: {styleOption.id: style, backgroundOption.id: background},
          );
          await desk.show(tester);
          await rightClick(tester, between(tester, desk));
          final reason = '${side.name} $style $background';
          expect(barPopup.popup?.kind, BarPopupKind.menu, reason: reason);
          expect(barPopup.popup?.item, isNull, reason: reason);
          await tester.pumpWidget(const SizedBox());
          barPopup.close();
        }
      }
    }
  });

  testWidgets('each item goes away from its own menu, and stays away', (
    tester,
  ) async {
    var desk = Desk(
      first: environment(size: const Size(2560, 1440), thickness: 40),
      options: layoutOf(fullLayout),
    );
    desk.tools = const UpdateTools(pacman: true);
    await desk.show(tester);
    desk.container.read(desk.computer.windowCell.notifier).set([window()]);
    await tester.pump();
    final all = shownModules();
    expect(all, {for (final e in BarLayout.initial.entries) e.id});
    for (final id in all) {
      await rightClick(tester, tester.getCenter(module(id)));
      if (id == 'apps') {
        // There the menu is the one of an app, and the item has its own in
        // Customize bar.
        expect(find.byType(AppMenuCard), findsOneWidget);
        barPopup.close();
        await settle(tester);
        openSettings(desk);
        await settle(tester);
        final menu = find.byWidgetPredicate(
          (w) => w is Press && w.label == 'Apps menu',
        );
        await tester.ensureVisible(menu);
        await tester.tap(menu);
        await settle(tester);
      }
      await choose(tester, id == 'apps' ? 'Remove' : 'Remove from bar');
      barPopup.close();
      await settle(tester);
      expect(module(id), findsNothing, reason: id);
    }
    expect(shownModules(), isEmpty);
    desk = await restart(tester, desk);
    expect(shownModules(), isEmpty);
  });

  testWidgets('an item without parts takes no room, and says so', (
    tester,
  ) async {
    for (final id in [
      for (final entry in BarLayout.initial.entries) entry.id,
    ]) {
      final desk = Desk(
        first: environment(size: const Size(2560, 1440), thickness: 40),
        options: layoutOf(fullLayout),
      );
      await desk.show(tester);
      barPopup.open(
        BarPopup(kind: BarPopupKind.options, monitorId: 1, item: id),
      );
      await settle(tester);
      // Turn off every switch that is on, also those that come from another.
      for (var left = 20; left > 0; left--) {
        final on = find.descendant(
          of: find.byType(OptionsCard),
          matching: find.byWidgetPredicate(
            (w) => w is PopupSetting && w.value && w.onChanged != null,
          ),
        );
        if (on.evaluate().isEmpty) break;
        await tester.ensureVisible(on.first);
        await tester.pump();
        await tester.tap(on.first);
        await settle(tester);
        expect(left, greaterThan(1), reason: '$id keeps a switch on');
      }
      if (hasParts.contains(id)) {
        expect(module(id), findsNothing, reason: id);
        expect(
          find.textContaining('Everything is off, so'),
          findsOneWidget,
          reason: id,
        );
      }
      expect(tester.takeException(), isNull, reason: id);
      await tester.pumpWidget(const SizedBox());
      barPopup.close();
    }
  });

  group('Restore defaults', () {
    final changed = {
      ...layoutOf(BarLayout.initial.withEnabled('clock', false)),
      styleOption.id: 'islands',
      itemShapeOption.id: 'square',
      barShapeOption.id: 'pill',
      contentSizeOption.id: 120.0,
    };

    testWidgets('asks first, and Undo brings all of it back', (tester) async {
      final desk = Desk(options: changed);
      await desk.show(tester);
      final before = BarSnapshot.of(desk.settings.state).encode(0);
      final free = between(tester, desk);
      await rightClick(tester, free);
      await choose(tester, 'Restore defaults');
      expect(find.text('Restore defaults?'), findsOneWidget);
      // Enter alone is Cancel.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text('Restore defaults?'), findsNothing);
      expect(BarSnapshot.of(desk.settings.state).encode(0), before);

      await choose(tester, 'Restore defaults');
      await choose(tester, 'Restore');
      expect(shownModules(), contains('clock'));
      for (final option in barOptions) {
        expect(option.read(desk.settings.state), option.initial);
      }
      openSettings(desk);
      await settle(tester);
      await choose(tester, 'Undo');
      expect(BarSnapshot.of(desk.settings.state).encode(0), before);
      expect(shownModules(), isNot(contains('clock')));
    });

    testWidgets('Undo is there after a restart', (tester) async {
      var desk = Desk(options: changed);
      await desk.show(tester);
      final before = BarSnapshot.of(desk.settings.state).encode(0);
      openSettings(desk);
      await settle(tester);
      await choose(tester, 'Restore defaults');
      desk = await restart(tester, desk);
      expect(shownModules(), contains('clock'));
      openSettings(desk);
      await settle(tester);
      await choose(tester, 'Undo');
      expect(BarSnapshot.of(desk.settings.state).encode(0), before);
      expect(beforeDefaultsOption.read(desk.settings.state), isEmpty);
    });
  });

  testWidgets('Show background brings the last one back', (tester) async {
    for (final last in ['own', 'system']) {
      var desk = Desk(options: {backgroundOption.id: last});
      await desk.show(tester);
      final free = between(tester, desk);
      openSettings(desk);
      await settle(tester);
      await withRef(
        tester,
        desk,
        (ref) => setBackground(ref, BarBackground.values.byName(last)),
      );
      barPopup.close();
      await settle(tester);
      await rightClick(tester, free);
      await choose(tester, 'Show background');
      expect(readBackground(desk.settings.state), BarBackground.none);
      desk = await restart(tester, desk);
      await rightClick(tester, free);
      await choose(tester, 'Show background');
      expect(readBackground(desk.settings.state).name, last);
      await tester.pumpWidget(const SizedBox());
      barPopup.close();
    }
  });

  testWidgets('items of another version stay until they are written over', (
    tester,
  ) async {
    for (final text in ['{"version": 9, "rows": []}', 'not a layout']) {
      final desk = Desk(options: {layoutOption.id: text});
      await desk.show(tester);
      expect(shownModules(), contains('clock'));
      expect(layoutOption.read(desk.settings.state), text);
      openSettings(desk);
      await settle(tester);
      expect(
        find.textContaining('Your saved items are from another version'),
        findsOneWidget,
      );
      barPopup.close();
      await settle(tester);
      expect(layoutOption.read(desk.settings.state), text, reason: 'only seen');
      await rightClick(tester, tester.getCenter(module('clock')));
      await choose(tester, 'Remove from bar');
      expect(layoutBackup.read(desk.settings.state), text);
      expect(shownModules(), isNot(contains('clock')));
      // A second change does not write over the copy.
      await rightClick(tester, tester.getCenter(module('power')));
      await choose(tester, 'Remove from bar');
      expect(layoutBackup.read(desk.settings.state), text);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('the three shapes', () {
    (CornerShape, CornerShape, CornerShape) shapes(Desk desk) => (
      desktopCorners(desk.layout.entry('workspaces')!).shape,
      readItemCorners(desk.settings.state).shape,
      readBarCorners(desk.settings.state).shape,
    );

    testWidgets('each changes alone, and Undo takes it back', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      openSettings(desk);
      await settle(tester);
      const system = CornerShape.system;
      expect(shapes(desk), (system, system, system));
      Future<void> tap(String label) async {
        final what = find
            .descendant(
              of: find.byType(CustomizePanel),
              matching: find.text(label),
            )
            .last;
        await tester.ensureVisible(what);
        await tester.pump();
        await tester.tap(what);
        await settle(tester);
      }

      await tap('Bar shape');
      await tap('Pill');
      expect(shapes(desk), (system, system, CornerShape.pill));
      await tap('Item shape');
      await tap('Square');
      expect(shapes(desk), (system, CornerShape.square, CornerShape.pill));
      await withRef(
        tester,
        desk,
        (ref) => changeLayout(
          ref,
          (layout) => layout.withOption('workspaces', 'shape', 'circle'),
        ),
      );
      expect(shapes(desk), (
        CornerShape.circle,
        CornerShape.square,
        CornerShape.pill,
      ));
      await tap('Undo');
      expect(shapes(desk), (system, CornerShape.square, CornerShape.pill));
      await tap('Undo');
      expect(shapes(desk), (system, system, CornerShape.pill));
      await tap('Undo');
      expect(shapes(desk), (system, system, system));
    });

    testWidgets('a radius of one does not touch the others', (tester) async {
      final desk = Desk(
        options: {
          itemShapeOption.id: 'rounded',
          barShapeOption.id: 'rounded',
          itemRadiusOption.id: 3.0,
          barRadiusOption.id: 30.0,
          ...layoutOf(
            BarLayout.initial
                .withOption('workspaces', 'shape', 'rounded')
                .withOption('workspaces', 'radius', 5),
          ),
        },
      );
      await desk.show(tester);
      final now = desk.settings.state;
      expect(readItemCorners(now).radius, 3);
      expect(readBarCorners(now).radius, 30);
      expect(desktopCorners(desk.layout.entry('workspaces')!).radius, 5);
      // A thin bar shows less, and keeps the number.
      await desk.change(tester, environment(thickness: 24));
      expect(readBarCorners(desk.settings.state).radius, 30);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a saved value that is not one is System', (tester) async {
      final desk = Desk(
        options: {
          itemShapeOption.id: 'star',
          barShapeOption.id: 7,
          itemRadiusOption.id: 'wide',
          styleOption.id: 'round',
          backgroundOption.id: '',
          ...layoutOf(
            BarLayout.initial.withOption('workspaces', 'shape', 'star'),
          ),
        },
      );
      await desk.show(tester);
      expect(shapes(desk), (
        CornerShape.system,
        CornerShape.system,
        CornerShape.system,
      ));
      expect(readStyle(desk.settings.state), BarStyle.attached);
      expect(readBackground(desk.settings.state), BarBackground.system);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one is open at a time, with the mouse and the keyboard', (
      tester,
    ) async {
      final desk = Desk();
      await desk.show(tester);
      openSettings(desk);
      await settle(tester);
      expect(find.text('Shapes'), findsOneWidget);
      expect(find.text('Rounded square'), findsNothing);
      for (final part in ['Bar shape', 'Item shape', 'Desktop shape']) {
        await openPart(tester, part);
        expect(find.text('Rounded square'), findsOneWidget);
      }
      Focus.of(tester.element(find.text('Desktop shape'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text('Rounded square'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text('Rounded square'), findsOneWidget);
    });

    testWidgets('says what a shape does here', (tester) async {
      const bar = 'Bar shape', item = 'Item shape', desktop = 'Desktop shape';
      for (final (part, options, text) in [
        (bar, <String, Object>{}, 'The ends touch the screen, so this changes'),
        (
          bar,
          {styleOption.id: 'floating'},
          'Changes the four corners of the bar.',
        ),
        (
          bar,
          {styleOption.id: 'islands'},
          'Changes the corners of each island.',
        ),
        (bar, {backgroundOption.id: 'none'}, 'The bar has no background now.'),
        (item, {backgroundOption.id: 'none'}, 'Items have no background now.'),
        (item, {groupsOption.id: false}, 'Items have no background now.'),
        (
          desktop,
          {backgroundOption.id: 'none'},
          'Without a background, the shape shows when',
        ),
      ]) {
        final desk = Desk(options: options);
        await desk.show(tester);
        openSettings(desk);
        await settle(tester);
        await openPart(tester, part);
        expect(find.textContaining(text), findsOneWidget, reason: '$options');
        expect(tester.takeException(), isNull);
        await closeAll(tester);
      }
    });

    testWidgets('a radius over the limit of this bar says so and stays', (
      tester,
    ) async {
      final desk = Desk(
        options: {
          styleOption.id: 'floating',
          barShapeOption.id: 'rounded',
          barRadiusOption.id: 28.0,
        },
      );
      await desk.show(tester);
      openSettings(desk);
      await settle(tester);
      await openPart(tester, 'Bar shape');
      expect(find.text('Roundness'), findsOneWidget);
      expect(
        find.text(
          'This is the most for this bar size. A thicker bar uses your 28 px.',
        ),
        findsOneWidget,
      );
      expect(readBarCorners(desk.settings.state).radius, 28);
    });

    testWidgets('no part of it is cut on a thin, a thick or a scaled bar', (
      tester,
    ) async {
      for (final style in BarStyle.values) {
        for (final thickness in [24.0, 40.0, 112.0]) {
          for (final size in [80.0, 130.0]) {
            for (final look in DesktopLook.values) {
              final desk = Desk(
                first: environment(thickness: thickness),
                options: {
                  styleOption.id: style.name,
                  barShapeOption.id: 'pill',
                  itemShapeOption.id: 'square',
                  contentSizeOption.id: size,
                  ...layoutOf(
                    BarLayout.initial.withOption(
                      'workspaces',
                      'look',
                      look.name,
                    ),
                  ),
                },
              );
              await desk.show(tester);
              openSettings(desk);
              await settle(tester);
              for (final part in ['Bar shape', 'Desktop shape']) {
                await openPart(tester, part);
                expect(
                  tester.takeException(),
                  isNull,
                  reason: '$style $thickness $size $look',
                );
              }
              await closeAll(tester);
            }
          }
        }
      }
    });

    testWidgets('Circle is not there for the bar and the items', (
      tester,
    ) async {
      final desk = Desk();
      await desk.show(tester);
      openSettings(desk);
      await settle(tester);
      for (final (part, circles) in [
        ('Bar shape', findsNothing),
        ('Item shape', findsNothing),
        ('Desktop shape', findsOneWidget),
      ]) {
        await openPart(tester, part);
        expect(find.text('Circle'), circles);
      }
      // Saved by a later version, it is System here.
      desk.settings.setPluginOption(itemShapeOption.id, 'circle');
      await tester.pump();
      expect(readItemCorners(desk.settings.state).shape, CornerShape.system);
    });
  });

  testWidgets('fewer desktops with windows on them asks first, with the '
      'keyboard on Cancel', (tester) async {
    final desk = Desk(
      shell: ShellState(
        windows: [
          appWindow(1, desktop: 1),
          appWindow(3, desktop: 3),
          appWindow(4, desktop: 4),
        ],
        windowSnapshotSequence: 1,
        locked: false,
      ),
    );
    await desk.show(tester);
    openSettings(desk);
    await settle(tester);
    final level = find.byWidgetPredicate(
      (w) => w is PopupLevel && w.label == 'Desktops',
    );
    await tester.ensureVisible(level);
    const question = 'Windows on desktops 3 and 4 will move to desktop 2.';
    for (final use in [false, true]) {
      tester.widget<PopupLevel>(level).onDone!(2);
      await settle(tester);
      expect(find.text(question), findsOneWidget);
      expect(desk.settings.state.layout.workspaceCount, 4);
      if (use) await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
      expect(find.text(question), findsNothing);
      expect(desk.settings.state.layout.workspaceCount, use ? 2 : 4);
    }
    // Escape still closes the panel.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(CustomizePanel), findsNothing);
  });
}
