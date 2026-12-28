// SPDX-License-Identifier: GPL-3.0-only
/// The window of the Task Manager and the ways to it, with invented processes.
library;

import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/tasks/columns.dart';
import 'package:licorice_flexbar/tasks/manager.dart';
import 'package:licorice_flexbar/tasks/model.dart';
import 'package:licorice_flexbar/tasks/place.dart';
import 'package:licorice_flexbar/tasks/rows.dart';
import 'package:licorice_flexbar/tasks/table.dart';
import 'package:licorice_flexbar/tasks/window.dart';
import 'package:licorice_flexbar/tasks/worker.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';

Future<Desk> _open(
  WidgetTester tester, {
  TaskPage page = TaskPage.apps,
  Size size = const Size(1920, 1080),
  Map<String, Object> options = const {},
  void Function(Desk desk)? before,
}) async {
  final desk = Desk(
    first: environment(size: size),
    options: options,
  );
  desk.container.read(desk.computer.appCell.notifier).set(const [
    LaunchableApplication(
      id: 'org.example.Browser.desktop',
      appId: 'org.example.Browser',
      name: 'Example Browser',
      windowAppIds: [],
    ),
  ]);
  before?.call(desk);
  await desk.show(tester);
  taskManager.open(1, page: page);
  await settle(tester);
  await tester.pump(const Duration(seconds: 1));
  return desk;
}

final _window = find.byType(TaskWindow);
Finder _in(Finder what) => find.descendant(of: _window, matching: what);
Finder _text(String text) => _in(find.text(text));
Finder _press(String label) =>
    _in(find.byWidgetPredicate((w) => w is Press && w.label == label));
Finder _row(String name) =>
    _in(find.byWidgetPredicate((w) => w is TableRowOf && w.row.name == name));
List<String> _names(WidgetTester tester) => [
  for (final row in tester.widgetList<TableRowOf>(_in(find.byType(TableRowOf))))
    row.row.name,
];
TaskWindowState _state(WidgetTester tester) => tester.state(_window);

Future<void> _keys(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  List<LogicalKeyboardKey> hold = const [],
}) async {
  for (final it in hold) {
    await tester.sendKeyDownEvent(it);
  }
  await tester.sendKeyEvent(key);
  for (final it in hold) {
    await tester.sendKeyUpEvent(it);
  }
  await tester.pump();
}

bool _captures(WidgetTester tester) => tester
    .widgetList<ShellOutsidePressScope>(find.byType(ShellOutsidePressScope))
    .any(
      (w) =>
          w.active &&
          w.debugLabel == 'Task Manager' &&
          w.keyboardPolicy == ShellKeyboardPolicy.capture,
    );

void main() {
  setUpAll(loadFonts);

  testWidgets('columns grow with the letters', (tester) async {
    Future<double> width(double letters) async {
      final desk = await _open(tester, before: (d) => d.textScale = letters);
      expect(tester.takeException(), null);
      final row = tester.widget<TableRowOf>(_row('Example Browser'));
      expect(_text('12 processes'), letters > 1 ? findsNothing : findsWidgets);
      final memory = row.fitted.firstWhere(
        (it) => it.column == TaskColumn.memory,
      );
      taskManager.close();
      await settle(tester);
      expect(desk.processes.closed, 1);
      await tester.pumpWidget(const SizedBox());
      return memory.width;
    }

    final usual = await width(1);
    expect(usual, TaskColumn.memory.width);
    expect(await width(1.5), usual * 1.5);
  });

  group('Reading', () {
    testWidgets('only while it is open', (tester) async {
      final desk = await _open(tester);
      final source = desk.processes;
      expect(source.opened, 1);
      final reads = source.reads;
      expect(reads, 2, reason: 'the second comes soon');
      await tester.pump(const Duration(seconds: 2));
      expect(source.reads, reads + 1);
      taskManager.close();
      await settle(tester);
      expect(_window, findsNothing);
      expect(source.closed, 1);
      final last = source.reads;
      await tester.pump(const Duration(seconds: 20));
      expect(source.reads, last);
      expect(tester.binding.hasScheduledFrame, false);
    });

    testWidgets('no more than the page shows', (tester) async {
      final desk = await _open(tester, page: TaskPage.history);
      expect(desk.processes.wanted, Wanted.none);
      await tester.tap(_press('Processes'));
      await tester.pump();
      expect(desk.processes.wanted, Wanted.own);
      expect(desk.processes.overview, false);
      await tester.tap(_press('Show: Own processes'));
      await tester.pump();
      await tester.tap(_text('All processes'));
      await tester.pump();
      await tester.pump();
      expect(desk.processes.wanted, Wanted.all);
      // It uses little, so it is one of the last.
      await tester.drag(_row('browser'), const Offset(0, -900));
      await settle(tester);
      expect(_row('init'), findsOneWidget);
    });

    testWidgets('nothing while the screen is locked', (tester) async {
      final desk = await _open(tester);
      await desk.change(tester, environment(locked: true));
      final reads = desk.processes.reads;
      await tester.pump(const Duration(seconds: 10));
      expect(desk.processes.reads, reads);
      await desk.change(tester, environment());
      await tester.pump();
      expect(desk.processes.reads, greaterThan(reads));
    });

    testWidgets('says when it could not', (tester) async {
      final desk = await _open(
        tester,
        before: (d) => d.processes.broken = true,
      );
      expect(_text('Could not read the processes'), findsOneWidget);
      desk.processes.broken = false;
      await tester.tap(_text('Try again'));
      await tester.pump();
      await tester.pump();
      expect(_row('Example Browser'), findsOneWidget);
    });
  });

  group('Pages', () {
    for (final page in TaskPage.values) {
      for (final size in const [
        Size(1920, 1080),
        Size(1280, 720),
        Size(900, 700),
        Size(700, 600),
        Size(520, 420),
      ]) {
        testWidgets('${page.label} at ${size.width}', (tester) async {
          await _open(tester, page: page, size: size);
          expect(tester.takeException(), null);
          expect(_state(tester).page, page);
          final screen = Offset.zero & size;
          final box = tester.getRect(_press('Close'));
          expect(screen.expandToInclude(box), screen);
        });
      }
      testWidgets('${page.label} with large text', (tester) async {
        final desk = Desk();
        desk.textScale = 1.3;
        await desk.show(tester);
        taskManager.open(1, page: page);
        await settle(tester);
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), null);
      });
    }

    testWidgets('History becomes narrower and is never cut', (tester) async {
      const size = Size(520, 700);
      await _open(tester, page: TaskPage.history, size: size);
      final sideways = tester
          .stateList<ScrollableState>(
            find.descendant(
              of: find.byType(TaskWindow),
              matching: find.byType(Scrollable),
            ),
          )
          .where((one) => one.position.axis == Axis.horizontal)
          .where((one) => one.position.maxScrollExtent > 0);
      expect(sideways, isEmpty);
      expect(tester.takeException(), null);
    });

    testWidgets('the last one comes back', (tester) async {
      final desk = await _open(tester);
      await tester.tap(_press('History'));
      await settle(tester);
      expect(pageOption.read(desk.settings.state), 'history');
      taskManager.close();
      await settle(tester);
      taskManager.open(1);
      await settle(tester);
      expect(_state(tester).page, TaskPage.history);
    });
  });

  group('The table', () {
    testWidgets('sorts, and holds still under the mouse', (tester) async {
      final desk = await _open(tester);
      expect(_names(tester).take(3), [
        'Example Browser',
        'Editor',
        'Background Services',
      ]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(_row('Editor')));
      addTearDown(mouse.removePointer);
      await tester.pump();
      desk.processes.all = [
        for (final proc in desk.processes.all)
          proc.pid == 520
              ? Processes.one(520, 'files', app: proc.app, megabytes: 9000)
              : proc,
      ];
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(_names(tester).first, 'Example Browser');
      await mouse.moveTo(const Offset(5, 1000));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(_names(tester).first, 'Files');
    });

    testWidgets('a click on a head sorts and is saved', (tester) async {
      final desk = await _open(tester);
      await tester.tap(_text('Name'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_names(tester).first, 'Background Services');
      expect(
        TaskColumns.of(appColumnsOption.read(desk.settings.state)).sort,
        null,
      );
    });

    testWidgets('a head goes elsewhere, and its side changes the width', (
      tester,
    ) async {
      final desk = await _open(tester);
      TaskColumns saved() =>
          TaskColumns.of(appColumnsOption.read(desk.settings.state));
      final cpu = tester.getCenter(_text('CPU').first);
      final read = tester.getCenter(_text('Read').first);
      final hand = await tester.startGesture(
        cpu,
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 1; i <= 10; i++) {
        await hand.moveTo(
          Offset.lerp(cpu, read + const Offset(20, 0), i / 10)!,
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await hand.up();
      await settle(tester);
      expect(saved().order.first, TaskColumn.memory);
      expect(saved().order.indexOf(TaskColumn.cpu), greaterThan(0));
    });

    testWidgets('columns from the menu', (tester) async {
      final desk = await _open(tester);
      await tester.tap(_press('More'));
      await tester.pump();
      await tester.tap(_text('Configure columns…'));
      await settle(tester);
      expect(_text('Configure columns'), findsOneWidget);
      await tester.tap(
        _in(
          find.byWidgetPredicate(
            (w) => w is PopupSwitch && w.label == 'Show PID',
          ),
        ),
      );
      await tester.pump();
      expect(
        TaskColumns.of(appColumnsOption.read(desk.settings.state)).shown,
        contains(TaskColumn.pid),
      );
      await tester.tap(_text('Done'));
      await settle(tester);
      expect(_text('Configure columns'), findsNothing);
      expect(_text('PID'), findsOneWidget);
    });

    testWidgets('search, as a tree', (tester) async {
      await _open(
        tester,
        page: TaskPage.processes,
        options: {treeOption.id: true},
      );
      await tester.enterText(_in(find.byType(TextField)), 'helper');
      await tester.pump();
      expect(_names(tester), ['denial', 'helper']);
      await tester.enterText(_in(find.byType(TextField)), 'zzz');
      await tester.pump();
      expect(find.textContaining('Nothing matches'), findsOneWidget);
    });

    testWidgets('a thousand processes make only the rows one sees', (
      tester,
    ) async {
      await _open(
        tester,
        page: TaskPage.processes,
        before: (desk) => desk.processes.all = [
          for (var i = 2; i < 1002; i++) Processes.one(i, 'p$i'),
        ],
      );
      expect(_in(find.byType(TableRowOf)).evaluate().length, lessThan(40));
    });
  });

  group('Ending', () {
    testWidgets('asks first, and Cancel ends nothing', (tester) async {
      final desk = await _open(tester);
      await tester.tap(_row('Editor'));
      await tester.pump();
      await tester.tap(_press('Quit app'));
      await settle(tester);
      expect(_text('Quit Editor?'), findsOneWidget);
      await tester.tap(_text('Cancel'));
      await settle(tester);
      expect(desk.processes.sent, isEmpty);
      await tester.tap(_press('Quit app'));
      await settle(tester);
      await tester.tap(_text('Quit'));
      await tester.pump();
      await tester.pump();
      expect(desk.processes.sent, [(500, Signal.end)]);
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(find.text('Editor closed'), findsOneWidget);
      expect(_row('Editor'), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
      expect(find.text('Editor closed'), findsNothing);
    });

    testWidgets('one that stays open can be forced', (tester) async {
      final desk = await _open(tester, options: {askOption.id: false});
      desk.processes.ignores = true;
      await tester.tap(_row('Player'));
      await tester.pump();
      await _keys(tester, LogicalKeyboardKey.delete);
      await tester.pump();
      expect(desk.processes.sent, [(510, Signal.end)]);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(find.text('Player is still open'), findsOneWidget);
      await tester.tap(_text('Force quit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();
      expect(desk.processes.sent.last, (510, Signal.force));
      expect(find.text('Player closed'), findsOneWidget);
    });

    /// Ends the player, with no question before it.
    Future<Desk> endPlayer(
      WidgetTester tester,
      void Function(Processes) how,
    ) async {
      final desk = await _open(tester, options: {askOption.id: false});
      how(desk.processes);
      await tester.tap(_row('Player'));
      await tester.pump();
      await _keys(tester, LogicalKeyboardKey.delete);
      await tester.pump();
      expect(desk.processes.sent, [(510, Signal.end)]);
      expect(_text('Closing Player…'), findsOneWidget);
      return desk;
    }

    Future<void> wait(WidgetTester tester, int seconds) async {
      for (var i = 0; i < seconds * 2; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    testWidgets('a request without an answer never holds the window', (
      tester,
    ) async {
      final desk = await endPlayer(tester, (p) => p.sendHangs = true);
      // The message can go at any time, and another process can be ended.
      await tester.tap(_press('Close the message'));
      await settle(tester);
      expect(_text('Closing Player…'), findsNothing);
      desk.processes.sendHangs = false;
      await tester.tap(_row('Editor'));
      await tester.pump();
      await _keys(tester, LogicalKeyboardKey.delete);
      await wait(tester, 1);
      expect(_text('Editor closed'), findsOneWidget);
      await tester.tap(_press('Close'));
      await settle(tester);
      expect(_window, findsNothing);
      await wait(tester, 6);
      expect(tester.takeException(), null);
    });

    testWidgets('a request without an answer can be forced', (tester) async {
      final desk = await endPlayer(tester, (p) => p.sendHangs = true);
      await wait(tester, 6);
      expect(_text('Player has not closed yet'), findsOneWidget);
      desk.processes.sendHangs = false;
      await tester.tap(_text('Force quit'));
      await wait(tester, 1);
      expect(desk.processes.sent.last, (510, Signal.force));
      expect(_text('Player closed'), findsOneWidget);
    });

    testWidgets('Escape closes the window while a process does not', (
      tester,
    ) async {
      final desk = await endPlayer(tester, (p) => p.aliveHangs = true);
      await _keys(tester, LogicalKeyboardKey.escape);
      await settle(tester);
      expect(_window, findsNothing);
      await wait(tester, 6);
      expect(desk.processes.closed, desk.processes.opened);
    });

    testWidgets('a look that hangs is not tried for ever', (tester) async {
      final desk = await endPlayer(tester, (p) => p.aliveHangs = true);
      await wait(tester, 60);
      expect(_text('Player is still open'), findsOneWidget);
      expect(_text('Force quit'), findsOneWidget);
      final opened = desk.processes.opened;
      expect(opened, lessThan(6));
      await wait(tester, 60);
      expect(desk.processes.opened, opened);
    });

    testWidgets('a reading that hangs does not hold up an ending', (
      tester,
    ) async {
      final desk = await _open(tester, options: {askOption.id: false});
      desk.processes.readHangs = true;
      await wait(tester, 3);
      final opened = desk.processes.opened;
      await tester.tap(_row('Player'));
      await tester.pump();
      await _keys(tester, LogicalKeyboardKey.delete);
      await tester.pump();
      expect(
        desk.processes.opened,
        opened + 1,
        reason: 'not behind the reading, in the same isolate',
      );
      await wait(tester, 1);
      expect(_text('Player closed'), findsOneWidget);
      // The list says so, and comes back.
      await wait(tester, 10);
      expect(_text('Could not read the processes'), findsOneWidget);
      desk.processes.readHangs = false;
      await wait(tester, 12);
      expect(_row('Editor'), findsOneWidget);
      expect(_row('Player'), findsNothing);
    });

    testWidgets('a reading that always hangs is not tried for ever', (
      tester,
    ) async {
      final desk = await _open(tester);
      desk.processes.readHangs = true;
      await wait(tester, 60);
      final reads = desk.processes.reads;
      await wait(tester, 60);
      expect(desk.processes.reads, reads);
      desk.processes.readHangs = false;
      await tester.tap(_text('Try again'));
      await wait(tester, 3);
      expect(_row('Editor'), findsOneWidget);
      expect(desk.processes.reads, greaterThan(reads + 1));
    });

    testWidgets('the desktop always asks, with Cancel ready', (tester) async {
      final desk = await _open(
        tester,
        page: TaskPage.processes,
        options: {askOption.id: false},
      );
      await tester.tap(_row('denial'));
      await tester.pump();
      await _keys(tester, LogicalKeyboardKey.delete);
      await settle(tester);
      expect(_text('End your session?'), findsOneWidget);
      await _keys(tester, LogicalKeyboardKey.enter);
      await settle(tester);
      expect(_text('End your session?'), findsNothing);
      expect(desk.processes.sent, isEmpty);
    });

    testWidgets('Background Services stay', (tester) async {
      final desk = await _open(tester, options: {askOption.id: false});
      await tester.tap(_row('Background Services'));
      await tester.pump();
      expect(find.textContaining('cannot be quit as a whole'), findsOneWidget);
      await _keys(tester, LogicalKeyboardKey.delete);
      await tester.pump();
      expect(desk.processes.sent, isEmpty);
    });

    testWidgets('says when Linux does not allow it', (tester) async {
      final desk = await _open(tester, options: {askOption.id: false});
      desk.processes.result = SignalResult.denied;
      await tester.tap(_row('Files'));
      await tester.pump();
      await _keys(tester, LogicalKeyboardKey.delete);
      await tester.pump();
      expect(find.textContaining('could not be ended'), findsOneWidget);
    });

    testWidgets('from the menu of a row, with a signal', (tester) async {
      final desk = await _open(tester, page: TaskPage.processes);
      await tester.tap(_row('editor'), buttons: kSecondaryButton);
      await settle(tester);
      await tester.tap(_text('Send signal'));
      await settle(tester);
      await tester.tap(_text('Pause'));
      await settle(tester);
      expect(desk.processes.sent, [(500, Signal.pause)]);
    });
  });

  group('The keyboard', () {
    testWidgets('starts in Search, goes down the list, and types back', (
      tester,
    ) async {
      await _open(tester);
      final state = _state(tester);
      expect(state.searchFocus.hasFocus, true);
      await tester.tap(_row('Editor'));
      await tester.pump();
      expect(state.listFocus.hasFocus, true);
      await _keys(tester, LogicalKeyboardKey.arrowDown);
      expect(state.appPicks.cursor, background);
      await _keys(
        tester,
        LogicalKeyboardKey.arrowUp,
        hold: [LogicalKeyboardKey.shiftLeft],
      );
      expect(state.appPicks.keys.length, 2);
      await _keys(tester, LogicalKeyboardKey.keyE);
      expect(state.search.text, 'e');
      expect(state.searchFocus.hasFocus, true);
    });

    testWidgets('Escape goes from the inside to the outside', (tester) async {
      await _open(tester);
      final state = _state(tester);
      await tester.enterText(_in(find.byType(TextField)), 'e');
      await tester.pump();
      await tester.tap(_row('Editor'), buttons: kSecondaryButton);
      await settle(tester);
      expect(_text('Force quit'), findsOneWidget);
      await _keys(tester, LogicalKeyboardKey.escape);
      expect(_text('Force quit'), findsNothing);
      expect(state.search.text, 'e');
      await _keys(tester, LogicalKeyboardKey.escape);
      expect(state.search.text, '');
      await _keys(tester, LogicalKeyboardKey.escape);
      expect(taskManager.isOpen, false);
    });

    testWidgets('is only taken while it has the focus', (tester) async {
      await _open(tester);
      expect(_captures(tester), true);
      await tester.tapAt(const Offset(40, 1000));
      await tester.pump();
      expect(taskManager.isOpen, true);
      expect(taskManager.focused, false);
      expect(_captures(tester), false);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(
        taskManager.isOpen,
        true,
        reason: 'the key was for another window',
      );
      await tester.tap(_row('Editor'));
      await tester.pump();
      expect(_captures(tester), true);
      expect(_state(tester).listFocus.hasFocus, true);
    });
  });

  group('The window', () {
    testWidgets('moves, stays in the room, and is saved', (tester) async {
      final desk = await _open(tester);
      final before = tester.getRect(_press('Close'));
      await tester.dragFrom(
        before.centerLeft - const Offset(200, 0),
        const Offset(-3000, 100),
        kind: PointerDeviceKind.mouse,
      );
      await settle(tester);
      final place = readPlaces(placeOption.read(desk.settings.state))
          .values
          .single;
      expect(place.left, closeTo(windowGap / 2, 1));
      expect(place.size, windowSize);
      expect(tester.getRect(_press('Close')).left, lessThan(before.left));
    });

    testWidgets('gives way to a bar and comes back', (tester) async {
      final desk = await _open(
        tester,
        options: {
          placeOption.id: writePlaces({
            environment().output.name: const Rect.fromLTWH(11, 60, 900, 600),
          }),
        },
      );
      final at = tester.getTopLeft(_text('Task Manager'));
      await desk.change(tester, environment(side: PanelEdge.left));
      await settle(tester);
      expect(tester.getTopLeft(_text('Task Manager')).dx, greaterThan(at.dx));
      await desk.change(tester, environment());
      await settle(tester);
      expect(tester.getTopLeft(_text('Task Manager')), at);
    });
  });

  group('The ways to it', () {
    testWidgets('the item starts outside of the bar', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      expect(desk.layout.entry('tasks')!.enabled, false);
      expect(module('tasks'), findsNothing);
    });

    testWidgets('a click opens, brings the keyboard, and closes', (
      tester,
    ) async {
      final desk = Desk(
        first: environment(),
        options: layoutOf(emptyLayout.withEnabled('tasks', true)),
      );
      await desk.show(tester);
      await tester.tap(module('tasks'));
      await settle(tester);
      expect(taskManager.isOpen && taskManager.focused, true);
      await tester.tapAt(const Offset(40, 1000));
      await tester.pump();
      expect(taskManager.focused, false);
      await tester.tap(module('tasks'));
      await settle(tester);
      expect(taskManager.isOpen && taskManager.focused, true);
      expect(_captures(tester), true);
      await tester.tap(module('tasks'));
      await settle(tester);
      expect(taskManager.isOpen, false);
    });

    testWidgets('it can always start on Overview', (tester) async {
      final layout = emptyLayout.withEnabled('tasks', true);
      final desk = Desk(
        first: environment(),
        options: {
          ...layoutOf(
            layout.withEntry(
              layout.entry('tasks')!.withOption('opens', 'overview'),
            ),
          ),
          pageOption.id: 'history',
        },
      );
      await desk.show(tester);
      await tester.tap(module('tasks'));
      await settle(tester);
      expect(_state(tester).page, TaskPage.overview);
    });

    testWidgets('the middle button on Usage', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      for (var i = 0; i < 2; i++) {
        await tester.tap(module('usage'), buttons: kMiddleMouseButton);
        await settle(tester);
        expect(taskManager.isOpen && taskManager.focused, true);
        expect(barPopup.popup, null);
        await tester.tapAt(const Offset(40, 1000));
        await tester.pump();
      }
    });

    testWidgets('the menu of the bar', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      final bar = desk.now.output.logicalRect;
      await tester.tapAt(
        Offset(bar.width * 0.35, 12),
        buttons: kSecondaryButton,
      );
      await settle(tester);
      await tester.tap(find.widgetWithText(PopupRow, 'Task Manager'));
      await settle(tester);
      expect(barPopup.popup, null);
      expect(taskManager.isOpen && taskManager.focused, true);
      expect(_state(tester).page, TaskPage.overview);
      expect(tester.takeException(), null);
    });
  });
}
