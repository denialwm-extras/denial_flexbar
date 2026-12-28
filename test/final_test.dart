// SPDX-License-Identifier: GPL-3.0-only
/// The Media Clock, the settings of a Taskbar, the phrase and the terminal.
/// SPEC 24.8 to 24.10.
library;

import 'dart:async';
import 'dart:io';

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/modules/apps.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/panel_model.dart';
import 'package:licorice_flexbar/popups/customize_bars.dart';
import 'package:licorice_flexbar/popups/panel_card.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/popups/phrase.dart';
import 'package:licorice_flexbar/state/bar_setup.dart';
import 'package:licorice_flexbar/state/open_apps.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/state/terminal.dart';
import 'package:licorice_flexbar/state/updates.dart';
import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'apps_test.dart' show mark, shown;
import 'fakes.dart';
import 'hands.dart';

Desk _bar(
  List<String> items, {
  Map<String, Object> options = const {},
  PanelEdge side = PanelEdge.top,
}) => Desk(
  first: environment(size: const Size(1920, 1080), thickness: 40, side: side),
  options: {
    ...layoutOf(
      items.fold(emptyLayout, (all, id) => all.withEnabled(id, true)),
    ),
    ...options,
  },
);

final _taskbar = {styleOption.id: BarStyle.taskbar.name};

Finder _row(String label) => find.widgetWithText(PopupRow, label);
Finder _inside(Finder of, Finder what) =>
    find.descendant(of: of, matching: what);

void main() {
  setUpAll(loadFonts);
  tearDown(barPopup.close);

  group('the Media Clock', () {
    testWidgets('is a clock with a date, and opens the panel', (tester) async {
      final desk = _bar(['panel']);
      await desk.show(tester);
      final texts = tester
          .widgetList<Text>(_inside(module('panel'), find.byType(Text)))
          .map((text) => text.data ?? '')
          .toList();
      expect(texts, hasLength(2));
      expect(texts.first, matches(r'^\d+:\d\d'));
      expect(texts.last, matches(r'\d'));
      expect(_inside(module('panel'), find.byType(Icon)), findsNothing);
      await tester.tap(module('panel'));
      await settle(tester);
      expect(barPopup.popup?.kind, BarPopupKind.panel);
      expect(desk.computer.calls, isEmpty);
    });

    testWidgets('has two switches, and the date can go', (tester) async {
      final desk = _bar(['panel', 'clock']);
      await desk.show(tester);
      barPopup.open(
        const BarPopup(
          kind: BarPopupKind.customize,
          monitorId: 1,
          item: 'panel',
        ),
      );
      await settle(tester);
      expect(find.text('Clock is also on this bar.'), findsOneWidget);
      expect(find.text('24-hour clock'), findsOneWidget);
      expect(find.text('Day of the week'), findsNothing);
      final date = find.byWidgetPredicate(
        (w) => w is PopupSetting && w.label == 'Show date',
      );
      await tester.ensureVisible(date);
      await tester.tap(_inside(date, find.byType(PopupSwitch)));
      await settle(tester);
      expect(_inside(module('panel').first, find.byType(Text)), findsOneWidget);
    });

    testWidgets('stands upright without the day of the week', (tester) async {
      await _bar(['panel'], side: PanelEdge.left).show(tester);
      // Hours, minutes and the day of the month.
      expect(_inside(module('panel'), find.byType(Text)), findsNWidgets(3));
    });
  });

  group('the settings of a Taskbar', () {
    testWidgets('open from the bar by their name, with Apps first', (
      tester,
    ) async {
      final desk = _bar(['apps'], options: _taskbar);
      await desk.show(tester);
      await tester.tapAt(
        const Offset(1800, 20),
        buttons: kSecondaryMouseButton,
      );
      await settle(tester);
      expect(find.text('Customize bar'), findsNothing);
      await tester.tap(_row(taskbarSettings));
      await settle(tester);
      expect(find.text(taskbarSettings), findsOneWidget);
      final apps = tester.getTopLeft(find.text('Windows from')).dy;
      expect(apps, lessThan(tester.getTopLeft(find.text('Background')).dy));
      expect(find.text('Icon size'), findsOneWidget);
    });

    testWidgets('are not there on another style', (tester) async {
      await _bar(['apps']).show(tester);
      await tester.tapAt(
        const Offset(1800, 20),
        buttons: kSecondaryMouseButton,
      );
      await settle(tester);
      await tester.tap(_row('Customize bar'));
      await settle(tester);
      expect(find.text('Windows from'), findsNothing);
      expect(find.text(taskbarSettings), findsNothing);
    });

    testWidgets('open from the menu of an app', (tester) async {
      await shown(tester, pinned: ['mail.desktop'], options: _taskbar);
      await tester.tap(mark('mail'), buttons: kSecondaryMouseButton);
      await settle(tester);
      await tester.tap(_row(taskbarSettings));
      await settle(tester);
      expect(barPopup.popup?.kind, BarPopupKind.customize);
    });

    testWidgets('have a shortcut, which adds one when there is none', (
      tester,
    ) async {
      final desk = _bar(['clock']);
      await desk.show(tester);
      const OpenTaskbarSettings().invoke(
        ShellActionContext(services: desk.computer, monitorId: 1),
      );
      await settle(tester);
      expect(find.byType(AddBar), findsOneWidget);
    });

    testWidgets('choose the windows, the closed apps and the size', (
      tester,
    ) async {
      Future<List<String>> apps(Map<String, Object> chosen) async {
        final entry = chosen.entries.fold(
          emptyLayout.withEnabled('apps', true).entry('apps')!,
          (BarEntry entry, option) =>
              entry.withOption(option.key, option.value),
        );
        await shown(
          tester,
          pinned: ['mail.desktop'],
          here: [window(id: 1, app: 'web')],
          all: [
            appWindow(1, app: 'web'),
            appWindow(2, app: 'files', desktop: 3),
            appWindow(3, app: 'notes', monitor: 2),
          ],
          options: layoutOf(
            emptyLayout.withEnabled('apps', true).withEntry(entry),
          ),
        );
        final keys = [
          for (final mark in tester.widgetList<AppMark>(find.byType(AppMark)))
            mark.app.key,
        ];
        await tester.pumpWidget(const SizedBox());
        return keys;
      }

      expect(await apps({}), hasLength(4));
      expect(await apps({windowsFrom.id: 'monitor'}), isNot(contains('notes')));
      expect(await apps({windowsFrom.id: 'desktop'}), ['mail', 'web']);
      expect(await apps({closedApps.id: false}), isNot(contains('mail')));
    });
  });

  group('the phrase', () {
    Finder field() => _inside(find.byType(PhraseLine), find.byType(TextField));
    Future<Desk> panel(WidgetTester tester, [String phrase = '']) async {
      final desk = _bar(['panel'], options: {phraseOption.id: phrase});
      await desk.show(tester);
      await tester.tap(module('panel'));
      await settle(tester);
      return desk;
    }

    testWidgets('is written in the panel and saved by Enter', (tester) async {
      final desk = await panel(tester);
      await tester.tap(find.text('Add a phrase'));
      await settle(tester);
      await tester.enterText(field(), 'a' * 100);
      await tester.pump();
      expect(find.text('80/80'), findsOneWidget);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(phraseOption.read(desk.settings.state), 'a' * 80);
      expect(field(), findsNothing);
      expect(find.byType(PanelCard), findsOneWidget);
    });

    testWidgets('Esc leaves it as it was and the panel open', (tester) async {
      final desk = await panel(tester, 'Coffee first');
      final name = _inside(find.byType(PhraseLine), find.text('Invented Name'));
      final at = tester.getTopLeft(name).dx;
      await tester.tap(find.text('Coffee first'));
      await settle(tester);
      expect(tester.getTopLeft(name).dx, at);
      await tester.enterText(field(), 'Something else');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(phraseOption.read(desk.settings.state), 'Coffee first');
      expect(find.byType(PanelCard), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(barPopup.popup, isNull);
    });

    testWidgets('a click beside it saves, and nothing deletes it', (
      tester,
    ) async {
      final desk = await panel(tester, 'Coffee first');
      await tester.tap(find.text('Coffee first'));
      await settle(tester);
      await tester.enterText(field(), '  ');
      final card = tester.getTopLeft(find.byType(PanelCard));
      await tester.tapAt(card + const Offset(2, 2));
      await settle(tester);
      expect(phraseOption.read(desk.settings.state), '');
      expect(find.text('Add a phrase'), findsOneWidget);
    });

    testWidgets('closing the panel saves what was written', (tester) async {
      final desk = await panel(tester);
      await tester.tap(find.text('Add a phrase'));
      await settle(tester);
      await tester.enterText(field(), 'Late words');
      barPopup.close();
      await settle(tester);
      expect(phraseOption.read(desk.settings.state), 'Late words');
      expect(tester.takeException(), isNull);
    });

    testWidgets('is not there when it is off', (tester) async {
      final desk = _bar(['panel'], options: {showPhraseOption.id: false});
      await desk.show(tester);
      await tester.tap(module('panel'));
      await settle(tester);
      expect(find.byType(PhraseLine), findsNothing);
    });
  });

  group('the terminal', () {
    const table =
        'Num RefCount Protocol Flags Type St Inode Path\n'
        '0: 2 0 00010000 0001 01 101 /run/user/1/wayland-3\n'
        '0: 2 0 00010000 0001 01 102 /run/user/1/wayland-0\n'
        '0: 2 0 00010000 0001 01 103 /tmp/.X11-unix/X4\n'
        '0: 2 0 00010000 0001 01 104 @/tmp/.X11-unix/X9\n'
        '0: 2 0 00010000 0001 01 105\n';

    test('gets the screen that this process serves, and no other', () {
      expect(servedScreens(table, {'101', '103', '105'}, '/run/user/1'), (
        wayland: 'wayland-3',
        x11: ':4',
      ));
      expect(servedScreens(table, {'101'}, '/run/user/2').wayland, isNull);
      expect(servedScreens(table, const {}, '/run/user/1'), (
        wayland: null,
        x11: null,
      ));
    });

    test('gets nothing that is only for the compositor', () {
      const own = {
        'HOME': '/home/invented',
        'NOTIFY_SOCKET': 'x',
        'DISPLAY': ':0',
      };
      expect(windowEnvironment(own, (wayland: 'wayland-3', x11: null)), {
        'HOME': '/home/invented',
        'WAYLAND_DISPLAY': 'wayland-3',
      });
      expect(windowEnvironment(own, (wayland: null, x11: null)), {
        'HOME': '/home/invented',
        'DISPLAY': ':0',
      });
    });

    test('one that ends at once never opened', () async {
      var opened = false;
      for (final command in [
        ['/bin/sh', '-c', 'exit 1'],
        ['/invented/terminal'],
      ]) {
        await expectLater(
          runTerminal(command, onOpen: () => opened = true),
          throwsA(isA<ProcessException>()),
        );
      }
      expect(opened, isFalse);
    });

    test('one that stays says so, and ends when it closes', () async {
      var opened = false;
      await runTerminal(['sleep', '1.2'], onOpen: () => opened = true);
      expect(opened, isTrue);
    });

    test('shows the command and runs it only after Enter', () async {
      final folder = Directory.systemTemp.createTempSync('flexbar_update');
      addTearDown(() => folder.deleteSync(recursive: true));
      final made = File('${folder.path}/ran');
      final [program, ...rest] = visibleUpdate(['touch', made.path]);
      Future<String> run(String typed) async {
        final process = await Process.start(program, rest);
        process.stdin.write(typed);
        unawaited(process.stdin.close());
        final said = await process.stdout
            .transform(systemEncoding.decoder)
            .join();
        await process.exitCode;
        return said;
      }

      expect(await run(''), startsWith('\$ touch ${made.path}\n'));
      expect(made.existsSync(), isFalse, reason: 'the window was closed');
      expect(await run('\n\n'), contains('Done.'));
      expect(made.existsSync(), isTrue);
    });
  });
}
