// SPDX-License-Identifier: GPL-3.0-only
/// More than one bar in Customize bar. SPEC 21.5.
library;

import 'dart:ui' show Tristate;

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/customize.dart';
import 'package:licorice_flexbar/popups/customize_bars.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/state/bar_setup.dart';
import 'package:licorice_flexbar/state/bars.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/taskbar_mark.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';

/// What saves bar [number] on a side.
Map<String, Object> bar(
  int number,
  PanelEdge side, {
  BarState state = BarState.on,
  String monitors = '',
  Map<String, Object> options = const {},
}) => {
  barKey(number, barStateOption.id): state.name,
  if (number > 0) ...{
    barKey(number, 'licorice_flexbar.side'): side.name,
    barKey(number, 'licorice_flexbar.monitors'): monitors,
  },
  for (final MapEntry(:key, :value) in options.entries)
    barKey(number, key): value,
};

final four = {
  ...bar(1, PanelEdge.bottom),
  ...bar(2, PanelEdge.left),
  ...bar(3, PanelEdge.right),
};

Finder pressed(String label) =>
    find.byWidgetPredicate((w) => w is Press && w.label == label);
Finder start(BarStart start) => find.byWidgetPredicate(
  (w) => w is Press && (w.label?.startsWith('${start.label}.') ?? false),
);
Finder get addCard => find.descendant(
  of: find.byType(BarsRow),
  matching: find.widgetWithText(Press, 'Add bar'),
);
Finder get addButton => find.widgetWithText(PopupButton, 'Add bar');

Future<Desk> opened(
  WidgetTester tester, {
  Map<String, Object> options = const {},
  ShellSurfaceEnvironment? first,
  ShellSurfaceEnvironment? second,
}) async {
  final desk = Desk(
    first: first ?? environment(thickness: 40),
    second: second,
    options: options,
  );
  barPopup.edited = 0;
  await desk.show(tester);
  openSettings(desk);
  await settle(tester);
  return desk;
}

Future<void> tap(WidgetTester tester, Finder at) async {
  await tester.ensureVisible(at);
  await tester.tap(at);
  await settle(tester);
}

List<BarPlace> barsOf(Desk desk) => readBars(desk.settings.state);
ShellSettings of(Desk desk, int number) =>
    settingsOfBar(desk.settings.state, number);
Set<String> itemsOf(Desk desk, int number) => {
  for (final entry in BarLayout.decode(
    layoutOption.read(of(desk, number)),
  ).entries)
    if (entry.enabled) entry.id,
};

void main() {
  setUpAll(loadFonts);

  testWidgets('one bar: a card, no Remove, and Add bar', (tester) async {
    await opened(tester);
    expect(pressed('Top, Attached, on, 1 of 1'), findsOneWidget);
    expect(find.text('Remove'), findsNothing);
    expect(addCard, findsOneWidget);
    expect(find.text('Not on the bar'), findsOneWidget);
  });

  testWidgets('a Taskbar comes from the page, and only from its button', (
    tester,
  ) async {
    final desk = await opened(tester);
    final before = desk.settings.state;
    await tap(tester, addCard);
    expect(find.text('Where it goes'), findsOneWidget);
    expect(find.text('Top already has a bar on this monitor.'), findsOneWidget);
    expect(find.text('It goes to the bottom side.'), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
    expect(tester.widget<Press>(start(BarStart.taskbar)).selected, isTrue);
    expect(tester.widget<Press>(pressed('Top side, has a bar')).onTap, isNull);

    // Choices alone change nothing, and neither does going back.
    await tap(tester, start(BarStart.info));
    await tap(tester, pressed('Left side'));
    expect(find.text('It goes to the left side.'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(CustomizePanel), findsOneWidget);
    expect(find.text('Where it goes'), findsNothing);
    expect(identical(desk.settings.state, before), isTrue);

    await tap(tester, addCard);
    await tap(tester, addButton);
    final added = barsOf(desk).last;
    expect((added.number, added.on, added.side), (1, true, PanelEdge.bottom));
    expect(added.thickness, 36);
    expect(readStyle(of(desk, 1)), BarStyle.taskbar);
    expect(barBounds(desk.now, 1)!.height, 36);
    expect(find.text('Where it goes'), findsNothing);
    expect(
      tester.widget<Press>(pressed('Taskbar, bottom, on, 2 of 2')).selected,
      isTrue,
    );
    expect(find.text('Not on this bar'), findsOneWidget);
    // Its first bar is as it was.
    expect(readStyle(of(desk, 0)), BarStyle.attached);
    expect(desk.settings.state.layout.systemBarThickness, 40);

    await tap(tester, find.text('Undo'));
    expect(barsOf(desk), hasLength(1));
  });

  testWidgets('a Taskbar begins 4 px thinner, and is on its own then', (
    tester,
  ) async {
    for (final (main, side, size) in [
      (40.0, 'Bottom', 36.0),
      (60.0, 'Bottom', 56.0),
      (26.0, 'Bottom', 24.0),
      (60.0, 'Left', 44.0),
    ]) {
      final desk = await opened(tester, first: environment(thickness: main));
      await tap(tester, addCard);
      await tap(tester, pressed('$side side'));
      await tap(tester, addButton);
      expect(barsOf(desk).last.thickness, size, reason: '$main $side');
      desk.settings.setSystemBarThickness(80);
      await settle(tester);
      expect(barsOf(desk).last.thickness, size);
      barPopup.close();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the style Taskbar changes only a size nobody chose', (
    tester,
  ) async {
    for (final (saved, size) in [(null, 36.0), (52.0, 52.0)]) {
      final desk = await opened(
        tester,
        options: bar(1, PanelEdge.bottom, options: {wideOption.id: ?saved}),
      );
      await tap(tester, pressed('Bottom, Attached, on, 2 of 2'));
      final items = itemsOf(desk, 1);
      await tap(tester, pressed('Taskbar'));
      expect(barsOf(desk).last.thickness, size);
      expect(itemsOf(desk, 1), {...items, 'apps'});
      // The card, the title and the style.
      expect(find.byType(TaskbarMark), findsNWidgets(3));
      await tap(tester, find.text('Undo'));
      expect(barsOf(desk).last.thickness, saved ?? 40);
      expect(itemsOf(desk, 1), items);
      barPopup.close();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a Taskbar from the page in Settings is a whole one', (
    tester,
  ) async {
    // That page writes the style and nothing else.
    void choose(Desk desk, String style) =>
        desk.settings.setPluginOption(styleOption.id, style);
    for (final (side, first, size) in [
      (PanelEdge.top, 40.0, 36.0),
      (PanelEdge.left, 48.0, 44.0),
      (PanelEdge.top, 52.0, 52.0),
    ]) {
      final desk = await opened(
        tester,
        first: environment(side: side, thickness: first),
        options: {
          ...bar(1, PanelEdge.bottom),
          (side.isHorizontal ? wideOption : tallOption).id: first,
        },
      );
      final before = {...desk.settings.state.plugins.values};
      final items = itemsOf(desk, 0), other = itemsOf(desk, 1);
      choose(desk, 'taskbar');
      await settle(tester);
      expect(readStyle(of(desk, 0)), BarStyle.taskbar);
      expect(itemsOf(desk, 0), {...items, 'apps'});
      expect(barsOf(desk).first.thickness, size);
      expect(itemsOf(desk, 1), other);
      expect(barsOf(desk).last.thickness, 40);

      // One Undo takes back all of it.
      await tap(tester, find.text('Undo'));
      expect(readStyle(of(desk, 0)), BarStyle.attached);
      expect(itemsOf(desk, 0), items);
      expect(barsOf(desk).first.thickness, first);
      expect(before[styleOption.id], isNull);

      // Another style brings nothing.
      choose(desk, 'islands');
      await settle(tester);
      expect(itemsOf(desk, 0), items);
      expect(tester.takeException(), isNull);
      barPopup.close();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a Taskbar without the apps stays so', (tester) async {
    final desk = await opened(
      tester,
      options: {
        styleOption.id: 'taskbar',
        ...layoutOf(BarLayout.initial.remove('clock')),
      },
    );
    final items = itemsOf(desk, 0);
    expect(items, isNot(contains('apps')));
    // Undo brings back the style and the items that were there.
    await tap(tester, find.text('Floating'));
    await tap(tester, find.text('Undo'));
    expect(readStyle(of(desk, 0)), BarStyle.taskbar);
    expect(itemsOf(desk, 0), items);
    // And so does what the shell reads when it starts.
    final status = desk.container.read(
      shellSettingsSyncStatusProvider.notifier,
    );
    desk.settings.setPluginOption(styleOption.id, 'floating');
    await settle(tester);
    status.markLoading();
    desk.settings.setPluginOption(styleOption.id, 'taskbar');
    status.markReady();
    await settle(tester);
    expect(itemsOf(desk, 0), items);
  });

  testWidgets('two Taskbars say their side', (tester) async {
    final taskbar = {styleOption.id: 'taskbar'};
    await opened(
      tester,
      options: {
        ...bar(1, PanelEdge.bottom, options: taskbar),
        ...bar(2, PanelEdge.left, options: taskbar, state: BarState.off),
      },
    );
    expect(pressed('Taskbar · Bottom, bottom, on, 2 of 3'), findsOneWidget);
    expect(pressed('Taskbar · Left, left, off, 3 of 3'), findsOneWidget);
    expect(find.text('Left · Off'), findsOneWidget);
    expect(
      find.text('Bottom and Left (off) already have a bar on this monitor.'),
      findsOneWidget,
    );
  });

  testWidgets('each start brings what it says', (tester) async {
    for (final from in [BarStart.info, BarStart.empty, BarStart.copy]) {
      final desk = await opened(
        tester,
        options: {
          styleOption.id: 'floating',
          ...layoutOf(BarLayout.initial.remove('clock')),
        },
      );
      await tap(tester, addCard);
      await tap(tester, start(from));
      await tap(tester, pressed('Right side'));
      await tap(tester, addButton);
      expect(barsOf(desk).last.side, PanelEdge.right);
      expect(itemsOf(desk, 1), switch (from) {
        BarStart.info => {'clock', 'tray', 'audio', 'network'},
        BarStart.empty => isEmpty,
        _ => itemsOf(desk, 0),
      });
      expect(
        readStyle(of(desk, 1)),
        from == BarStart.copy ? BarStyle.floating : BarStyle.attached,
      );
      expect(tester.takeException(), isNull);
      barPopup.close();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('with a Taskbar there, an Info bar is suggested', (tester) async {
    await opened(
      tester,
      options: bar(1, PanelEdge.bottom, options: {styleOption.id: 'taskbar'}),
    );
    await tap(tester, addCard);
    expect(tester.widget<Press>(start(BarStart.info)).selected, isTrue);
    expect(
      find.descendant(
        of: start(BarStart.info),
        matching: find.text('Suggested'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the choices are for the chosen bar', (tester) async {
    final desk = await opened(tester, options: bar(1, PanelEdge.bottom));
    await tap(tester, pressed('Bottom, Attached, on, 2 of 2'));
    await tap(tester, find.text('Floating'));
    expect(readStyle(of(desk, 1)), BarStyle.floating);
    expect(readStyle(of(desk, 0)), BarStyle.attached);
    expect(find.text('Top already has a bar on this monitor.'), findsOneWidget);

    await tap(tester, pressed('Left side'));
    expect(barsOf(desk).map((bar) => bar.side), [
      PanelEdge.top,
      PanelEdge.left,
    ]);
    // An item that is on the other bar says so, and comes here too.
    await tap(
      tester,
      pressed('Remove Clock').hitTestable().evaluate().isEmpty
          ? pressed('Clock menu')
          : pressed('Remove Clock'),
    );
    if (find.text('Move earlier').evaluate().isNotEmpty) {
      await tap(tester, find.widgetWithText(PopupRow, 'Remove'));
    }
    expect(itemsOf(desk, 1), isNot(contains('clock')));
    expect(itemsOf(desk, 0), contains('clock'));
    expect(pressed('Add Clock, on Top'), findsOneWidget);
    expect(find.text('on Top'), findsWidgets);
    await tap(tester, pressed('Add Clock, on Top'));
    expect(itemsOf(desk, 1), contains('clock'));
  });

  testWidgets('a bar that goes comes back as it was', (tester) async {
    final options = bar(
      1,
      PanelEdge.bottom,
      options: {styleOption.id: 'islands', opacityOption.id: 45.0},
    );
    final desk = await opened(tester, options: options);
    await tap(tester, pressed('Bottom, Islands, on, 2 of 2'));
    await tap(tester, find.text('Remove'));
    expect(barsOf(desk), hasLength(1));
    expect(barBounds(desk.now, 1), isNull);
    expect(find.text('Remove'), findsNothing);
    expect(
      find.text('Bar removed. Undo brings it back as it was.'),
      findsOneWidget,
    );
    await tap(tester, find.text('Undo'));
    expect(barsOf(desk), hasLength(2));
    expect(opacityOption.read(of(desk, 1)), 45);
    expect(
      tester.widget<Press>(pressed('Bottom, Islands, on, 2 of 2')).selected,
      isTrue,
    );
  });

  testWidgets('the first bar can go too', (tester) async {
    final desk = await opened(tester, options: bar(1, PanelEdge.bottom));
    await tap(tester, find.text('Remove'));
    expect(barsOf(desk).single.number, 1);
    expect(barBounds(desk.now), isNull);
    expect(find.byType(CustomizePanel), findsOneWidget);
    // Its place is free for the next one.
    await tap(tester, addCard);
    expect(find.text('It goes to the top side.'), findsOneWidget);
    await tap(tester, addButton);
    expect(barsOf(desk).map((bar) => bar.side), [
      PanelEdge.top,
      PanelEdge.bottom,
    ]);
    expect(desk.settings.state.layout.systemBarThickness, 36);
  });

  testWidgets('all of them off, and the panel says how to come back', (
    tester,
  ) async {
    final desk = await opened(tester, options: bar(1, PanelEdge.bottom));
    for (final name in ['Top bar', 'Bottom bar']) {
      await tap(tester, pressed(name));
    }
    expect(barsOf(desk).where((bar) => bar.on), isEmpty);
    expect(find.byType(CustomizePanel), findsOneWidget);
    expect(
      find.textContaining('No bar is on the screen. Turn one on above'),
      findsOneWidget,
    );
    expect(find.text('Attached · Off'), findsNWidgets(2));
    expect(
      find.text('Bottom (off) already has a bar on this monitor.'),
      findsOneWidget,
    );
    barPopup.close();
    await settle(tester);
    openSettings(desk);
    await settle(tester);
    expect(find.byType(CustomizePanel), findsOneWidget);
    await tap(tester, pressed('Top bar'));
    expect(barBounds(desk.now), isNotNull);
    expect(find.textContaining('No bar is on the screen'), findsNothing);
  });

  testWidgets('four bars have no place for another', (tester) async {
    await opened(tester, options: four);
    expect(
      find.text('Every side has a bar. Remove one to add another.'),
      findsOneWidget,
    );
    expect(addCard, findsNothing);
    expect(
      find.text('Bottom, Left and Right already have a bar on this monitor.'),
      findsOneWidget,
    );
    for (final side in ['Bottom', 'Left', 'Right']) {
      expect(
        tester.widget<Press>(pressed('$side side, has a bar')).onTap,
        isNull,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the arrows choose, Space turns and Enter opens the page', (
    tester,
  ) async {
    final desk = await opened(tester, options: bar(1, PanelEdge.bottom));
    Future<void> key(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    FocusNode at() => FocusManager.instance.primaryFocus!;
    for (var i = 0; i < 4 && at().debugLabel != 'Bar 1'; i++) {
      await key(LogicalKeyboardKey.tab);
    }
    expect(at().debugLabel, 'Bar 1');
    await key(LogicalKeyboardKey.arrowRight);
    expect(at().debugLabel, 'Bar 2');
    expect(barPopup.edited, 1);
    await key(LogicalKeyboardKey.space);
    expect(barsOf(desk).last.on, isFalse);
    expect(pressed('Bottom, Attached, off, 2 of 2'), findsOneWidget);
    await key(LogicalKeyboardKey.space);
    expect(barsOf(desk).last.on, isTrue);
    await key(LogicalKeyboardKey.tab);
    await key(LogicalKeyboardKey.enter);
    expect(find.text('Where it goes'), findsOneWidget);
    expect(at().debugLabel, 'Start with');
  });

  testWidgets('two monitors: the names say which, and no side meets another', (
    tester,
  ) async {
    final desk = await opened(
      tester,
      first: environment(thickness: 40, outputs: const ['TEST-1']),
      second: environment(
        thickness: 40,
        outputs: const ['TEST-1'],
        monitorId: 2,
        origin: const Offset(1920, 0),
      ),
      options: bar(1, PanelEdge.top, monitors: '["TEST-2"]'),
    );
    expect(barBounds(desk.now)!.height, 40);
    expect(barBounds(desk.second!, 1)!.height, 40);
    expect(find.text('Top · Monitor 1'), findsWidgets);
    expect(find.text('Top · Monitor 2'), findsOneWidget);
    // Nothing is in the way on its own monitor.
    expect(pressed('Bottom side'), findsOneWidget);
    expect(find.textContaining('already ha'), findsNothing);
    await tap(tester, find.widgetWithText(PopupLink, 'TEST-1'));
    final other = tester.widget<PopupRow>(
      find.widgetWithText(PopupRow, 'TEST-2'),
    );
    expect((other.onTap, other.value), (null, 'Has a bar on Top'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(CustomizePanel), findsOneWidget);
  });

  testWidgets('a screen reader hears each bar and its switch', (tester) async {
    final handle = tester.ensureSemantics();
    await opened(
      tester,
      options: bar(1, PanelEdge.bottom, options: {styleOption.id: 'taskbar'}),
    );
    expect(
      find.semantics.byLabel('Taskbar, bottom, on, 2 of 2'),
      findsOneWidget,
    );
    expect(
      find.semantics.byPredicate(
        (node) =>
            node.label == 'Taskbar' &&
            node.getSemanticsData().flagsCollection.isToggled !=
                Tristate.none &&
            node.getSemanticsData().flagsCollection.isToggled ==
                Tristate.isTrue,
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a small monitor: 676 high, and the two sides roll', (
    tester,
  ) async {
    final desk = await opened(
      tester,
      first: environment(thickness: 40, size: const Size(1366, 768)),
      options: bar(1, PanelEdge.bottom, options: {wideOption.id: 36.0}),
    );
    final at = tester.getRect(find.byType(CustomizePanel));
    expect(at.height, closeTo(676, 1));
    expect(at.inflate(7).overlaps(barBounds(desk.now)!), isFalse);
    expect(at.inflate(7).overlaps(barBounds(desk.now, 1)!), isFalse);
    final sides = find.byWidgetPredicate((w) => w is RawScrollbar);
    expect(sides, findsNWidgets(2));
    for (final side in tester.widgetList<RawScrollbar>(sides)) {
      expect(side.controller!.position.maxScrollExtent, greaterThan(0));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('it fits on every size', (tester) async {
    for (final size in const [
      Size(800, 480),
      Size(1024, 600),
      Size(1366, 768),
      Size(1920, 1080),
      Size(600, 900),
    ]) {
      for (final options in [bar(1, PanelEdge.left), four]) {
        await opened(
          tester,
          first: environment(thickness: 40, size: size),
          options: options,
        );
        expect(tester.takeException(), isNull, reason: '$size');
        if (addCard.evaluate().isNotEmpty) {
          await tap(tester, addCard);
          expect(tester.takeException(), isNull, reason: '$size page');
        }
        barPopup.close();
        await settle(tester);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });
}
