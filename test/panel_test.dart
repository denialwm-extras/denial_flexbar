// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';
import 'dart:io';

import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/panel_model.dart';
import 'package:licorice_flexbar/pictures.dart';
import 'package:licorice_flexbar/popups/branding.dart';
import 'package:licorice_flexbar/popups/calendar.dart';
import 'package:licorice_flexbar/popups/cover_view.dart';
import 'package:licorice_flexbar/popups/media_block.dart';
import 'package:licorice_flexbar/popups/panel_card.dart';
import 'package:licorice_flexbar/popups/panel_page.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/popups/phrase.dart';
import 'package:licorice_flexbar/popups/updates_card.dart';
import 'package:licorice_flexbar/state/play_modes.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/state/updates.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';

const _arch = UpdateTools(
  pacman: true,
  checker: true,
  terminals: {'foot', 'kitty'},
);
const _aur = UpdateTools(
  pacman: true,
  checker: true,
  helper: 'paru',
  terminals: {'foot'},
);

ProgramResult _said(int code, [String out = '', String error = '']) =>
    (code: code, out: out, error: error);

/// This many made up packages.
String _packages(int count) =>
    [for (var i = 0; i < count; i++) 'invented-$i 1.0-1 -> 1.1-1\n'].join();

Desk _desk({
  Map<String, Object> options = const {},
  UpdateTools tools = _arch,
  double width = 1920,
}) => Desk(
  first: environment(size: Size(width, 1080), thickness: 40),
  options: {
    ...layoutOf(
      BarLayout.initial.withEnabled('panel', true).withEnabled('updates', true),
    ),
    ...options,
  },
)..tools = tools;

Future<void> _open(WidgetTester tester, [String item = 'panel']) async {
  await tester.tap(module(item));
  await settle(tester);
}

Finder _arrow(String label) =>
    find.byWidgetPredicate((w) => w is Press && w.label == label);

void main() {
  setUpAll(loadFonts);

  group('the calendar of the panel', () {
    test('the week starts where the country does, or where one says', () {
      int first(String choice, [Map<String, String> env = const {}]) =>
          firstWeekday(choice, env);
      expect(first('monday', {'LANG': 'en_US.UTF-8'}), DateTime.monday);
      expect(first('sunday'), DateTime.sunday);
      expect(first('saturday'), DateTime.saturday);
      expect(first('', {'LANG': 'en_US.UTF-8'}), DateTime.sunday);
      expect(first('', {'LANG': 'pl_PL.UTF-8'}), DateTime.monday);
      expect(first('', {'LANG': 'ar_EG'}), DateTime.saturday);
      expect(first('', {'LANG': 'C'}), DateTime.monday);
      expect(
        first('', {'LANG': 'en_US.UTF-8', 'LC_TIME': 'de_DE.UTF-8'}),
        DateTime.monday,
      );
    });

    test('a month has whole weeks around it, also in a leap year', () {
      for (final first in [1, 6, 7]) {
        for (var month = 1; month <= 12; month++) {
          final days = calendarDays(DateTime(2028, month), first);
          expect(days.length % 7, 0);
          expect(days.first.weekday, first);
          expect(days.toSet(), hasLength(days.length));
          final inside = days.where((d) => d.month == month);
          expect(inside.length, DateTime(2028, month + 1, 0).day);
        }
      }
    });
  });

  group('looking for updates', () {
    test('counts only what each program calls an update', () {
      int? count(ProgramResult r, {bool helper = false}) =>
          countUpdates(r, helper: helper);
      expect(count(_said(0, _packages(8))), 8);
      expect(count(_said(2)), 0);
      expect(count(_said(1, '', 'ERROR: cannot fetch updates')), isNull);
      expect(count(_said(0, _packages(3)), helper: true), 3);
      expect(count(_said(1), helper: true), 0);
      expect(count(_said(1, '', 'error: no net'), helper: true), isNull);
      expect(
        count(_said(0, 'a 1-1 -> 2-1 [ignored]\nb 1-1 -> 2-1\n'), helper: true),
        1,
      );
    });

    test('starts the terminal that was chosen, else the one of the system', () {
      const command = ['sudo', 'pacman', '-Syu'];
      const many = UpdateTools(
        pacman: true,
        terminals: {'foot', 'alacritty'},
        preferred: 'alacritty',
      );
      expect(many.inTerminal('foot', command), ['foot', ...command]);
      expect(many.inTerminal('', command), ['alacritty', '-e', ...command]);
      // One that went away again.
      expect(many.inTerminal('xterm', command)?.first, 'alacritty');
      expect(const UpdateTools(pacman: true).inTerminal('', command), isNull);
      expect(
        const UpdateTools(
          terminals: {'foot'},
          preferred: 'xdg-terminal-exec',
        ).inTerminal('', command),
        ['xdg-terminal-exec', ...command],
      );
    });

    test('finds only programs that can run', () {
      final folder = Directory.systemTemp.createTempSync('flexbar-tools');
      addTearDown(() => folder.deleteSync(recursive: true));
      final env = {'PATH': 'here:${folder.path}', 'TERMINAL': '/usr/bin/foot'};
      File('${folder.path}/pacman').writeAsStringSync('');
      expect(UpdateTools.find(env).pacman, isFalse);
      for (final name in ['pacman', 'yay', 'foot']) {
        File('${folder.path}/$name').writeAsStringSync('');
        Process.runSync('chmod', ['+x', '${folder.path}/$name']);
      }
      final tools = UpdateTools.find(env);
      expect(tools.pacman, isTrue);
      expect(tools.checker, isFalse);
      expect(tools.helper, 'yay');
      expect(tools.terminals, {'foot'});
      expect(tools.preferred, 'foot');
    });

    testWidgets('nothing uses the internet until it is turned on', (
      tester,
    ) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      expect(find.text('Update checks are off'), findsOneWidget);
      await tester.pump(const Duration(hours: 7));
      expect(desk.programs.asked, isEmpty);

      desk.programs.answers['checkupdates'] = _said(0, _packages(8));
      await tester.tap(find.text('Turn on'));
      await settle(tester);
      expect(desk.programs.asked, ['checkupdates --nocolor']);
      expect(find.text('8 updates'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp(r'^Updates, 8 available, checked today')),
        findsOneWidget,
      );
      expect(find.text('AUR'), findsNothing);
    });

    testWidgets('it checks only while somebody can see it', (tester) async {
      final desk = _desk(options: {checkUpdatesOption.id: true});
      desk.programs.answers['checkupdates'] = _said(2);
      await desk.show(tester);
      await settle(tester);
      expect(desk.programs.asked, hasLength(1));
      // Up to date: the bar has nothing to say.
      expect(module('updates'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(hours: 13));
      expect(desk.programs.asked, hasLength(1));
    });

    testWidgets('each failure says what went wrong', (tester) async {
      final desk = _desk(options: {checkUpdatesOption.id: true}, tools: _aur);
      desk.programs.net = false;
      await desk.show(tester);
      await settle(tester);
      expect(module('updates'), findsOneWidget);
      await _open(tester, 'updates');
      expect(find.byType(UpdatesCard), findsOneWidget);
      expect(find.text('You are offline'), findsOneWidget);
      expect(find.text('Not checked yet'), findsOneWidget);

      desk.programs.net = true;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('The package servers did not answer.'), findsOneWidget);

      desk.programs.answers['checkupdates'] = _said(
        1,
        '',
        'ERROR: unable to lock database',
      );
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(
        find.text('Another program is using the package list.'),
        findsOneWidget,
      );

      // One source answers and the other does not.
      desk.programs.answers['checkupdates'] = _said(0, _packages(2));
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('2 updates'), findsOneWidget);
      expect(find.text('could not check'), findsOneWidget);

      desk.programs.answers['paru'] = _said(0, _packages(1));
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is PopupIconButton && w.label == 'Check for updates',
        ),
      );
      await settle(tester);
      expect(find.text('3 updates'), findsOneWidget);
      expect(desk.programs.asked.last, 'paru -Qua --color never');
    });

    testWidgets('without the checker it says what to install', (tester) async {
      final desk = _desk(
        options: {checkUpdatesOption.id: true},
        tools: const UpdateTools(pacman: true),
      );
      await desk.show(tester);
      await settle(tester);
      await _open(tester);
      expect(find.text('A tool is missing'), findsOneWidget);
      expect(desk.programs.asked, isEmpty);
      desk
        ..tools = _arch
        ..programs.answers['checkupdates'] = _said(2);
      await tester.tap(find.text('Check again'));
      await settle(tester);
      expect(desk.programs.asked, ['checkupdates --nocolor']);
      expect(find.text('A tool is missing'), findsNothing);
    });

    testWidgets('an update runs whole, in sight, in a terminal, and then it '
        'looks again', (tester) async {
      final desk = _desk(options: {checkUpdatesOption.id: true});
      desk.programs.answers['checkupdates'] = _said(0, _packages(8));
      final closed = Completer<void>();
      List<String>? started;
      desk.programs.shell = (command) {
        started = command;
        return closed.future;
      };
      await desk.show(tester);
      await settle(tester);
      await _open(tester);
      await tester.tap(find.text('Update'));
      await tester.pump();
      expect(started!.first, 'foot');
      expect(started!.sublist(started!.length - 3), ['sudo', 'pacman', '-Syu']);
      expect(find.text('Open in the terminal'), findsOneWidget);
      expect(find.text('Update'), findsNothing);
      expect(barPopup.popup, isNotNull);
      // The terminal is in sight now, and the panel makes room for it.
      desk.programs.onOpen!();
      await settle(tester);
      expect(barPopup.popup, isNull);
      desk.programs.answers['checkupdates'] = _said(2);
      closed.complete();
      await settle(tester);
      expect(desk.programs.asked.where((a) => a.startsWith('check')).length, 2);
      await _open(tester);
      expect(find.text('Open in the terminal'), findsNothing);
    });

    testWidgets('a terminal that does not open is said', (tester) async {
      final desk = _desk(options: {checkUpdatesOption.id: true});
      desk.programs
        ..answers['checkupdates'] = _said(0, _packages(8))
        ..shell = (_) => throw const ProcessException('foot', []);
      await desk.show(tester);
      await settle(tester);
      await _open(tester);
      await tester.tap(find.text('Update'));
      await settle(tester);
      expect(find.text('Could not update'), findsOneWidget);
    });

    testWidgets('no pacman, no item and no block', (tester) async {
      final desk = _desk(tools: const UpdateTools());
      await desk.show(tester);
      expect(module('updates'), findsNothing);
      await _open(tester);
      expect(find.byType(UpdatesBlock), findsNothing);
    });
  });

  group('the panel', () {
    testWidgets('opens from its item with everything, and closes up around '
        'what is off', (tester) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      final card = find.byType(PanelCard);
      expect(tester.getSize(card), const Size(892, 504));
      expect(find.text('Invented Name'), findsOneWidget);
      expect(find.text('14:32'), findsWidgets);
      expect(find.text('An invented song with a long name'), findsWidgets);

      // An empty row goes. A piece without a neighbor has all of the row, but
      // the signature never grows.
      double wide(Type piece) => tester.getSize(find.byType(piece)).width;
      Size size() => tester.getSize(card);
      Future<void> off(SwitchOption option) async {
        desk.settings.setPluginOption(option.id, false);
        await settle(tester);
      }

      expect((wide(TimeBlock), wide(UpdatesBlock)), (514, 514));
      // Its two lines are in the middle.
      final updates = find.descendant(
        of: find.byType(UpdatesBlock),
        matching: find.byType(Text),
      );
      expect(
        (tester.getRect(updates.at(0)).top +
                tester.getRect(updates.at(1)).bottom) /
            2,
        closeTo(tester.getCenter(find.byType(UpdatesBlock)).dy, 1),
      );
      await off(extrasBlockOption);
      expect(size(), const Size(892, 504));
      expect(wide(UpdatesBlock), 864);
      await off(updatesBlockOption);
      expect(size(), const Size(892, 418));
      await off(mediaBlockOption);
      expect(size(), const Size(892, 92));
      await off(dateBlockOption);
      expect(size(), const Size(892, 92));
      expect(wide(PhraseLine), greaterThan(700));
      desk.settings.setPluginOption(profileBlockOption.id, false);
      await settle(tester);
      expect(find.text('Nothing to show here'), findsOneWidget);
      expect(tester.getSize(card).height, 85);
      await tester.tap(find.text('Choose blocks'));
      await settle(tester);
      expect(find.byType(PanelPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps its height in every state', (tester) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      const all = Size(892, 504);
      Size size() => tester.getSize(find.byType(PanelCard));
      Rect shelf() => tester.getRect(find.byType(TimeBlock));
      Future<void> play(AsyncValue<MprisPlaybackState> media) async {
        desk.container.read(desk.computer.mediaCell.notifier).set(media);
        await settle(tester);
      }

      final at = shelf();
      expect(size(), all);
      expect(find.byType(MonthView), findsNothing);
      for (final title in ['Short', 'A made up title that goes on ' * 6]) {
        await play(AsyncValue.data(track(title: title)));
        expect(size(), all);
        expect(tester.takeException(), isNull);
      }
      await play(AsyncValue.data(track(playing: false)));
      expect(size(), all);
      expect(find.byIcon(Icons.play_arrow_rounded), findsWidgets);
      await tester.tap(_arrow('Show the month'));
      await settle(tester);
      expect(size(), all);
      expect(find.byType(MonthView), findsOneWidget);
      expect(find.text('Wednesday'), findsOneWidget);
      expect(
        _arrow('Pause').evaluate().length + _arrow('Play').evaluate().length,
        1,
      );
      await tester.tap(_arrow('Show the week'));
      await settle(tester);
      expect(find.byType(MonthView), findsNothing);

      // Without music the month is there, and there is nothing to open.
      await play(const AsyncValue.loading());
      expect(size(), all);
      expect(find.byType(MonthView), findsOneWidget);
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(_arrow('Show the month'), findsNothing);
      expect(_arrow('Show the week'), findsNothing);
      expect(_arrow('Play'), findsNothing);
      expect(shelf(), at);

      // Without the music block, the month opens in its place.
      desk.settings.setPluginOption(mediaBlockOption.id, false);
      await settle(tester);
      expect(size(), const Size(892, 178));
      await tester.tap(_arrow('Show the month'));
      await settle(tester);
      expect(size(), all);
      expect(find.byType(MonthView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long title is smaller, on two lines', (tester) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      for (final (title, font, lines) in [
        ('Short', 42.0, 1),
        ('A made up title on two of its lines', 30.0, 2),
      ]) {
        desk.container
            .read(desk.computer.mediaCell.notifier)
            .set(AsyncValue.data(track(title: title)));
        await settle(tester);
        final text = tester.widget<Text>(
          find.descendant(
            of: find.byType(MediaBlock),
            matching: find.text(title),
          ),
        );
        expect((text.style!.fontSize, text.maxLines), (font, lines));
      }
    });

    testWidgets('is one column when there is less room', (tester) async {
      for (final (width, wide) in [(932.0, true), (900.0, false)]) {
        final desk = _desk(width: width);
        await desk.show(tester);
        await _open(tester);
        final card = tester.getRect(find.byType(PanelCard));
        expect(card.width, wide ? 892 : 412, reason: '$width');
        if (!wide) {
          final parts = [
            for (final part in [
              find.byWidgetPredicate(
                (w) => w is CustomPaint && w.painter is FacePainter,
              ),
              _arrow('Pause'),
              find.byType(PhraseLine),
              find.byType(TimeBlock),
              find.byType(UpdatesBlock),
              find.byType(ExtrasBlock),
            ])
              tester.getRect(part),
          ];
          for (var i = 1; i < parts.length; i++) {
            expect(parts[i].top, greaterThan(parts[i - 1].bottom));
          }
          // The label is as wide as the others, with the name in the middle.
          expect(parts.last.size, const Size(412, 76));
          final name = find.descendant(
            of: find.byType(ExtrasBlock),
            matching: find.byType(Text),
          );
          expect(tester.getCenter(name).dx, closeTo(card.center.dx, .5));
        }
        expect(tester.takeException(), isNull);
        barPopup.close();
        await settle(tester);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('shuffle and repeat are at the ends of the buttons', (
      tester,
    ) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      final play = tester.getRect(_arrow('Pause'));
      await tester.tap(_arrow('Shuffle'));
      await settle(tester);
      await tester.tap(_arrow('Repeat: off'));
      await settle(tester);
      expect(
        desk.container.read(
          playModesProvider('org.mpris.MediaPlayer2.synthetic'),
        ),
        (shuffle: true, repeat: PlayRepeat.playlist),
      );
      expect(tester.widget<Press>(_arrow('Shuffle')).toggled, isTrue);
      expect(_arrow('Repeat: everything'), findsOneWidget);
      barPopup.close();
      await settle(tester);
      await tester.pumpWidget(const SizedBox());

      // A player that has neither moves nothing.
      final none = _desk()..modes = (shuffle: null, repeat: null);
      await none.show(tester);
      await _open(tester);
      expect(_arrow('Shuffle'), findsNothing);
      expect(_arrow('Repeat: off'), findsNothing);
      expect(tester.getRect(_arrow('Pause')), play);
    });

    testWidgets('any choice of blocks and parts fits', (tester) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      const all = [
        profileBlockOption,
        showPhotoOption,
        showTimeOption,
        mediaBlockOption,
        dateBlockOption,
        updatesBlockOption,
      ];
      for (var bits = 0; bits < 1 << all.length; bits++) {
        for (final (i, option) in all.indexed) {
          desk.settings.setPluginOption(option.id, bits & (1 << i) != 0);
        }
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$bits');
      }
    });

    testWidgets('the date has no comma after the month', (tester) async {
      await _desk().show(tester);
      await _open(tester);
      final context = tester.element(find.byType(TimeBlock));
      expect(dateWithYear(context, DateTime(2026, 12, 23)), '23 December 2026');
    });

    testWidgets('a low screen scrolls to all of it', (tester) async {
      for (final side in PanelEdge.values.take(4)) {
        final desk = Desk(
          first: environment(
            side: side,
            size: const Size(1024, 480),
            thickness: 40,
          ),
          options: layoutOf(emptyLayout.withEnabled('panel', true)),
        )..tools = _arch;
        await desk.show(tester);
        await _open(tester);
        final extras = find.byType(ExtrasBlock);
        for (final month in [false, true]) {
          if (month) {
            await tester.ensureVisible(_arrow('Show the month'));
            await tester.tap(_arrow('Show the month'));
            await settle(tester);
          }
          await tester.ensureVisible(extras);
          await settle(tester);
          final at = tester.getRect(extras);
          expect(at.size, const Size(340, 76), reason: '$side');
          expect(at.top, greaterThanOrEqualTo(0), reason: '$side');
          expect(at.bottom, lessThanOrEqualTo(480), reason: '$side');
          expect(tester.takeException(), isNull, reason: '$side');
        }
        barPopup.close();
        await settle(tester);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the signature is the same whatever plays', (tester) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      Size size() => tester.getSize(find.byType(ExtrasBlock));
      expect(size(), const Size(340, 76));
      await tester.ensureVisible(_arrow('Show the month'));
      await tester.tap(_arrow('Show the month'));
      await settle(tester);
      expect(size(), const Size(340, 76));
      desk.container
          .read(desk.computer.mediaCell.notifier)
          .set(const AsyncValue.loading());
      await settle(tester);
      expect(size(), const Size(340, 76));
      expect(find.text('Licorice Plugins'), findsOneWidget);
    });

    testWidgets('fits a small monitor and every side', (tester) async {
      for (final side in PanelEdge.values.take(4)) {
        for (final size in const [Size(720, 1280), Size(1024, 600)]) {
          final desk = Desk(
            first: environment(side: side, size: size, thickness: 40),
            options: layoutOf(emptyLayout.withEnabled('panel', true)),
          )..tools = _arch;
          await desk.show(tester);
          await _open(tester);
          expect(tester.takeException(), isNull, reason: '$side $size');
          final at = tester.getRect(find.byType(PanelCard));
          expect(at.left, greaterThanOrEqualTo(0));
          expect(at.right, lessThanOrEqualTo(size.width));
          barPopup.close();
          await settle(tester);
          await tester.pumpWidget(const SizedBox());
        }
      }
    });

    testWidgets('no text is cut with letters twice as large', (tester) async {
      final desk = _desk(options: {checkUpdatesOption.id: true})
        ..textScale = 2
        ..programs.answers['checkupdates'] = _said(0, _packages(8));
      await desk.show(tester);
      await settle(tester);
      await _open(tester);
      expect(find.byType(PanelCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the calendar turns its months and comes back', (tester) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      expect(find.text('December 2026'), findsNothing);
      await tester.tap(_arrow('Show the month'));
      await settle(tester);
      expect(find.text('December 2026'), findsOneWidget);
      final next = find.byWidgetPredicate(
        (w) => w is PopupIconButton && w.label == 'Next month',
      );
      await tester.tap(next);
      await settle(tester);
      expect(find.text('January 2027'), findsOneWidget);
      await wheel(tester, find.text('January 2027'), -120);
      await settle(tester);
      await wheel(tester, find.text('December 2026'), -120);
      await settle(tester);
      expect(find.text('November 2026'), findsOneWidget);
      await tester.tap(find.text('November 2026'));
      await settle(tester);
      expect(find.text('December 2026'), findsOneWidget);
      // Closed and opened again, it is a week.
      barPopup.close();
      await settle(tester);
      await _open(tester);
      expect(find.text('December 2026'), findsNothing);
      expect(_arrow('Show the month'), findsOneWidget);
    });

    testWidgets('its menu shuffles and repeats, and Esc closes only that', (
      tester,
    ) async {
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(PanelCard),
          matching: find.byIcon(Icons.skip_next_rounded),
        ),
      );
      expect(desk.computer.player.calls, ['next']);
      await tester.tap(find.byType(MediaBlock), buttons: kSecondaryMouseButton);
      await settle(tester);
      await tester.tap(find.widgetWithText(PopupRow, 'Shuffle'));
      await settle(tester);
      await tester.tap(find.widgetWithText(PopupRow, 'Repeat'));
      await settle(tester);
      expect(find.text('Everything'), findsOneWidget);
      expect(
        desk.container.read(
          playModesProvider('org.mpris.MediaPlayer2.synthetic'),
        ),
        (shuffle: true, repeat: PlayRepeat.playlist),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.text('Shuffle'), findsNothing);
      expect(find.byType(PanelCard), findsOneWidget);
    });

    testWidgets('a player that has neither says so', (tester) async {
      final desk = _desk()..modes = (shuffle: null, repeat: null);
      await desk.show(tester);
      await _open(tester);
      await tester.tap(find.byType(MediaBlock), buttons: kSecondaryMouseButton);
      await settle(tester);
      expect(find.text('This player does not offer it'), findsNWidgets(2));
      for (final label in ['Shuffle', 'Repeat']) {
        expect(
          tester.widget<PopupRow>(find.widgetWithText(PopupRow, label)).onTap,
          isNull,
        );
      }
    });

    testWidgets('the clock opens it when it was chosen', (tester) async {
      final desk = _desk();
      final clock = desk.layout.entry('clock')!;
      desk.settings.setPluginOption(
        layoutOf(desk.layout).keys.single,
        layoutOf(desk.layout.withEntry(clock.withOption('opens', 'panel')))
            .values
            .single,
      );
      await desk.show(tester);
      await _open(tester, 'clock');
      expect(find.byType(PanelCard), findsOneWidget);
      expect(desk.computer.calls, isEmpty);
    });
  });

  group('its options', () {
    Future<void> page(WidgetTester tester, Desk desk) async {
      await desk.show(tester);
      barPopup.open(
        const BarPopup(
          kind: BarPopupKind.customize,
          monitorId: 1,
          item: 'panel',
        ),
      );
      await settle(tester);
      expect(find.byType(PanelPage), findsOneWidget);
    }

    Finder toggle(String label) =>
        find.byWidgetPredicate((w) => w is PopupSwitch && w.label == label);

    testWidgets('a block goes off and Undo brings it back', (tester) async {
      final desk = _desk();
      await page(tester, desk);
      await tester.ensureVisible(toggle('Media block'));
      await tester.tap(toggle('Media block'));
      await settle(tester);
      expect(mediaBlockOption.read(desk.settings.state), isFalse);
      await tester.tap(find.bySemanticsLabel('Undo').first);
      await settle(tester);
      expect(mediaBlockOption.read(desk.settings.state), isTrue);
    });

    testWidgets('Esc goes back to the items first', (tester) async {
      await page(tester, _desk());
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(PanelPage), findsNothing);
      expect(barPopup.popup, isNotNull);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(barPopup.popup, isNull);
    });

    testWidgets('the photo is chosen, dropped, or never answered', (
      tester,
    ) async {
      final desk = _desk();
      await page(tester, desk);
      await tester.tap(find.text('Choose'));
      await settle(tester);
      await tester.tap(find.text('Choose a file…'));
      await settle(tester);
      expect(find.text('Waiting for the file…'), findsOneWidget);
      desk.photos.answer.complete('/invented/photo.png');
      await settle(tester);
      expect(
        profilePhotoOption.read(desk.settings.state),
        '/invented/photo.png',
      );
      await tester.tap(find.text('Choose'));
      await settle(tester);
      await tester.tap(find.text('No photo').last);
      await settle(tester);
      expect(profilePhotoOption.read(desk.settings.state), noPhoto);

      desk.photos.answer = Completer();
      await tester.tap(find.text('Choose'));
      await settle(tester);
      await tester.tap(find.text('Choose a file…'));
      await settle(tester);
      barPopup.close();
      await settle(tester);
      expect(desk.photos.cancelled, 1);
      desk.photos.answer.complete('/invented/late.png');
      await settle(tester);
      expect(profilePhotoOption.read(desk.settings.state), noPhoto);
    });

    testWidgets('what the computer cannot do is not offered', (tester) async {
      await page(tester, _desk(tools: const UpdateTools()));
      expect(toggle('Updates block'), findsNothing);
      expect(toggle('Media block'), findsOneWidget);
      // Without a sound to read they still sway.
      expect(
        toggle(
          'Moving ropes, Sway around the cover. Turn off to use less power.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the phrase shows up in the panel', (tester) async {
      final desk = _desk();
      await page(tester, desk);
      await tester.enterText(find.byType(TextField).first, 'Coffee first');
      await settle(tester);
      expect(phraseOption.read(desk.settings.state), 'Coffee first');
      barPopup.close();
      await settle(tester);
      await _open(tester);
      expect(find.text('Coffee first'), findsOneWidget);
    });
  });

  final logo = MarkPicture.tryParse(
    File('assets/branding/licorice-lockup-dark.svg').readAsStringSync(),
  );

  test('the logo is read, and a strange file is not', () {
    expect(logo!.shapes, hasLength(2));
    expect(MarkPicture.tryParse('<svg></svg>'), isNull);
    expect(MarkPicture.tryParse('not a picture'), isNull);
  });

  testWidgets('the panel ends with the logo', (tester) async {
    final desk = _desk()..logo = logo;
    await desk.show(tester);
    await _open(tester);
    final block = find.byType(ExtrasBlock);
    final picture = find.descendant(
      of: block,
      matching: find.byType(ShapePicture),
    );
    expect(tester.getSize(block), const Size(340, 76));
    expect(tester.getSize(picture).height, 30);
    expect(tester.getSize(picture).width, closeTo(219, .5));
    expect(
      (tester.getCenter(picture) - tester.getCenter(block)).distance,
      lessThan(.5),
    );
    expect(find.text('Licorice Plugins'), findsNothing);
    expect(find.bySemanticsLabel('Licorice Plugins'), findsOneWidget);
    expect(
      tester.widget<ShapePicture>(picture).shapes.map((s) => s.color.a),
      everyElement(1),
    );

    // The picture is made beside the frames. Both of its colors must be there.
    late Set<int> colors;
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        final screen =
            desk.repaint.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await screen.toImage();
        final bytes = (await image.toByteData())!;
        final area = tester.getRect(picture);
        colors = {
          for (var y = area.top.ceil(); y < area.bottom.floor(); y++)
            for (var x = area.left.ceil(); x < area.right.floor(); x++)
              bytes.getUint32(4 * (y * image.width + x)) >> 8,
        };
        image.dispose();
        if (colors.length > 2) return;
      }
    });
    expect(colors, containsAll([0xff6b7f, 0xffe9d2]));
  });
}
