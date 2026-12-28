// SPDX-License-Identifier: GPL-3.0-only
/// What the mouse, the wheel, a touchpad and the keyboard do on the bar.
library;

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/look.dart';
import 'package:licorice_flexbar/modules/button.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/customize.dart';
import 'package:licorice_flexbar/popups/player_card.dart';
import 'package:licorice_flexbar/popups/session_card.dart';
import 'package:licorice_flexbar/popups/usage_card.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'bar_checks.dart';
import 'fakes.dart';
import 'hands.dart';

Future<void> press(WidgetTester tester, Finder at, int button) async {
  await tester.tap(at, buttons: button, kind: PointerDeviceKind.mouse);
  await settle(tester);
}

void setDesktop(Desk desk, int active) => desk.container
    .read(desk.computer.workspaceCell.notifier)
    .set(WorkspaceStatus(count: 5, active: active, occupied: const {1, 2}));

void main() {
  setUpAll(loadFonts);

  group('desktops', () {
    testWidgets('a click goes there, the wheel stops at both ends', (
      tester,
    ) async {
      final desk = Desk();
      final calls = desk.computer.calls;
      await desk.show(tester);
      await tester.tap(desktop(4));
      expect(calls, ['desktop 1/4']);
      calls.clear();
      await wheel(tester, module('workspaces'), -120);
      await wheel(tester, module('workspaces'), 120);
      expect(calls, ['desktop 1/1', 'desktop 1/3']);
      calls.clear();
      for (final (active, delta) in [(1, -120.0), (5, 120.0)]) {
        setDesktop(desk, active);
        await tester.pump();
        await wheel(tester, module('workspaces'), delta);
      }
      expect(calls, isEmpty);
      desk.container.read(desk.computer.workspacesOn.notifier).set(false);
      await tester.pump();
      expect(module('workspaces'), findsNothing);
    });

    testWidgets('a notch in small pieces is one step', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      for (var i = 0; i < 8; i++) {
        await wheel(tester, module('workspaces'), 15);
      }
      expect(desk.computer.calls, ['desktop 1/3']);
      // The other direction starts again.
      for (final delta in [60.0, -60.0, 60.0]) {
        await wheel(tester, module('workspaces'), delta);
      }
      expect(desk.computer.calls, hasLength(1));
      // Very fast, in one event.
      await wheel(tester, module('workspaces'), 600);
      expect(desk.computer.calls, hasLength(2));
    });

    testWidgets('a swipe on the touchpad is one step, short or long', (
      tester,
    ) async {
      for (final side in sides) {
        final desk = Desk(first: environment(side: side, thickness: 48));
        await desk.show(tester);
        final calls = desk.computer.calls;
        for (final (by, call) in [
          (const Offset(0, -40), 'desktop 1/3'),
          (const Offset(0, -900), 'desktop 1/3'),
          (const Offset(0, 900), 'desktop 1/1'),
          (const Offset(-900, 0), 'desktop 1/3'),
        ]) {
          await swipe(tester, module('workspaces'), by);
          expect(calls, [call], reason: '${side.name} $by');
          calls.clear();
        }
        await swipe(tester, module('workspaces'), const Offset(0, -10));
        expect(calls, isEmpty, reason: 'fingers that only rest');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the keyboard goes through them and chooses one', (
      tester,
    ) async {
      for (final side in [PanelEdge.top, PanelEdge.left]) {
        final desk = Desk(
          first: environment(side: side, thickness: 48),
          options: layoutOf(const BarLayout(start: [BarEntry('workspaces')])),
        );
        await desk.show(tester);
        final next = side == PanelEdge.top
            ? LogicalKeyboardKey.arrowRight
            : LogicalKeyboardKey.arrowDown;
        final before = side == PanelEdge.top
            ? LogicalKeyboardKey.arrowLeft
            : LogicalKeyboardKey.arrowUp;
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        for (final key in [
          LogicalKeyboardKey.enter,
          next,
          next,
          LogicalKeyboardKey.space,
          before,
          before,
          LogicalKeyboardKey.enter,
        ]) {
          await tester.sendKeyEvent(key);
          await tester.pump();
        }
        expect(desk.computer.calls, [
          'desktop 1/1',
          'desktop 1/3',
          'desktop 1/1',
        ], reason: side.name);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('volume', () {
    List<String> set(String value) => [
      'volume begin',
      'volume $value',
      'volume end',
    ];

    testWidgets('the wheel and fingers change it by steps', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      final calls = desk.computer.calls;
      desk.container.read(desk.computer.volumeCell.notifier).set(0.5);
      await tester.pump();
      await wheel(tester, module('audio'), 120);
      expect(calls, set('0.45'));
      calls.clear();
      await wheel(tester, module('audio'), -120);
      expect(calls, set('0.55'));
      calls.clear();
      await swipe(tester, module('audio'), const Offset(0, 360), pieces: 12);
      expect(calls, [...set('0.55'), ...set('0.55'), ...set('0.55')]);
      calls.clear();
      await press(tester, module('audio'), kMiddleMouseButton);
      expect(calls, ['mute true']);
    });

    testWidgets('above 100% up never lowers it', (tester) async {
      for (final id in ['audio', 'volume']) {
        final desk = Desk(
          options: layoutOf(BarLayout.initial.withEnabled('volume', true)),
        );
        await desk.show(tester);
        final calls = desk.computer.calls;
        for (final (now, up, down) in [
          (1.3, <String>[], set('1.25')),
          (1.0, <String>[], set('0.95')),
          (0.98, set('1.00'), set('0.93')),
        ]) {
          desk.container.read(desk.computer.volumeCell.notifier).set(now);
          await tester.pump();
          await wheel(tester, module(id), -120);
          expect(calls, up, reason: '$id up from $now');
          calls.clear();
          await wheel(tester, module(id), 120);
          expect(calls, down, reason: '$id down from $now');
          calls.clear();
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('its line and its button also take the wheel', (tester) async {
      for (final side in sides) {
        final desk = Desk(
          first: environment(side: side, thickness: 48),
          options: layoutOf(const BarLayout(start: [BarEntry('volume')])),
        );
        await desk.show(tester);
        desk.container.read(desk.computer.volumeCell.notifier).set(0.5);
        await tester.pump();
        final box = tester.getRect(module('volume'));
        for (final share in [0.15, 0.5, 0.85]) {
          final at = side.isHorizontal
              ? Offset(box.left + box.width * share, box.center.dy)
              : Offset(box.center.dx, box.top + box.height * share);
          desk.computer.calls.clear();
          await wheelAt(tester, at, -120);
          expect(desk.computer.calls, set('0.55'), reason: '$side $share');
          // Two fingers do not drag the line.
          desk.computer.calls.clear();
          await swipeAt(tester, at, const Offset(30, 60));
          expect(desk.computer.calls, isEmpty, reason: '$side $share');
        }
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  testWidgets('what a click does on each item', (tester) async {
    final desk = Desk(options: layoutOf(fullLayout));
    await desk.show(tester);
    for (final (id, kind) in [
      ('player', BarPopupKind.player),
      ('usage', BarPopupKind.usage),
      ('audio', BarPopupKind.sound),
      ('network', BarPopupKind.network),
      ('bluetooth', BarPopupKind.bluetooth),
      ('notifications', BarPopupKind.notifications),
      ('power', BarPopupKind.power),
      ('settings', BarPopupKind.customize),
    ]) {
      // The left half, because the player has buttons on the right.
      final box = tester.getRect(module(id));
      await tester.tapAt(box.centerLeft + const Offset(12, 0));
      await settle(tester);
      expect(barPopup.popup?.kind, kind, reason: id);
      expect(tester.takeException(), isNull, reason: id);
      barPopup.close();
      await settle(tester);
    }
    expect(desk.computer.calls, isEmpty);
    for (final id in ['clock', 'battery', 'launcher']) {
      await tester.tap(module(id));
    }
    expect(desk.computer.calls, ['dashboard', 'power settings', 'launcher']);
    await press(tester, module('notifications'), kMiddleMouseButton);
    expect(desk.notifications.toggles, 1);
    expect(barPopup.popup, isNull, reason: 'middle is not a click');
  });

  testWidgets('an item also answers at the very edge of the screen', (
    tester,
  ) async {
    final desk = Desk(first: environment(thickness: 48));
    await desk.show(tester);
    final x = tester.getCenter(module('clock')).dx;
    await tester.tapAt(Offset(x, 0.5));
    expect(desk.computer.calls, ['dashboard']);
  });

  testWidgets('the parts of an item are in its middle and reach the edge', (
    tester,
  ) async {
    for (final side in sides) {
      for (final style in BarStyle.values) {
        final desk = Desk(
          first: environment(side: side, thickness: 48),
          options: {
            // Room for the parts of the player, also on a side.
            ...layoutOf(
              fullLayout
                  .withEnabled('panel', false)
                  .withEnabled('tasks', false),
            ),
            styleOption.id: style.name,
          },
        );
        await desk.show(tester);
        final reason = '${side.name} ${style.name}';
        double across(Offset at) => side.isHorizontal ? at.dy : at.dx;
        final middle = across(
          tester.getCenter(
            find.descendant(
              of: module('power'),
              matching: find.byType(BarIcon),
            ),
          ),
        );
        for (final id in ['player', 'volume']) {
          final parts = find.descendant(
            of: module(id),
            matching: find.byType(PartButton),
          );
          expect(parts, findsWidgets, reason: reason);
          final icons = find.descendant(
            of: parts,
            matching: find.byType(BarIcon),
          );
          for (final icon in icons.evaluate()) {
            expect(
              across(
                tester.getCenter(find.byElementPredicate((e) => e == icon)),
              ),
              closeTo(middle, 0.51),
              reason: '$reason $id',
            );
          }
        }
        // The pixel at the edge of the screen belongs to the button.
        final at = tester.getCenter(
          find.descendant(
            of: module('volume'),
            matching: find.byType(PartButton),
          ),
        );
        await tester.tapAt(switch (side) {
          PanelEdge.top => Offset(at.dx, 0.5),
          PanelEdge.bottom => Offset(at.dx, monitor.height - 0.5),
          PanelEdge.left => Offset(0.5, at.dy),
          _ => Offset(monitor.width - 0.5, at.dy),
        });
        await tester.pump();
        expect(desk.computer.calls, ['mute true'], reason: reason);
        expect(barPopup.popup, isNull, reason: reason);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('the right button opens the menu of the item, on each part', (
    tester,
  ) async {
    for (final side in sides) {
      final desk = Desk(
        first: environment(side: side, thickness: 48),
        options: layoutOf(fullLayout),
      );
      await desk.show(tester);
      for (final id in shownModules()) {
        final box = tester.getRect(module(id));
        for (final share in [0.1, 0.5, 0.9]) {
          final at = side.isHorizontal
              ? Offset(box.left + box.width * share, box.center.dy)
              : Offset(box.center.dx, box.top + box.height * share);
          await tester.tapAt(at, buttons: kSecondaryButton);
          await tester.pump();
          final popup = barPopup.popup;
          expect(
            (popup?.kind, popup?.item),
            (BarPopupKind.menu, id),
            reason: '${side.name} $id at $share',
          );
          barPopup.close();
          await settle(tester);
        }
      }
      expect(desk.computer.calls, isEmpty);
      expect(desk.computer.player.calls, isEmpty);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('player', () {
    testWidgets('mouse buttons and the popup on four sides', (tester) async {
      for (final side in sides) {
        final desk = Desk(first: environment(side: side, thickness: 48));
        await desk.show(tester);
        final box = tester.getRect(module('player'));
        final cover = side.isHorizontal
            ? box.centerLeft + const Offset(20, 0)
            : box.topCenter + const Offset(0, 20);
        for (final button in [
          kMiddleMouseButton,
          kBackMouseButton,
          kForwardMouseButton,
        ]) {
          await tester.tapAt(
            cover,
            buttons: button,
            kind: PointerDeviceKind.mouse,
          );
          await settle(tester);
        }
        expect(desk.computer.player.calls, ['playPause', 'previous', 'next']);
        expect(find.byType(PlayerCard), findsNothing);

        await tester.tapAt(cover);
        await settle(tester);
        final popup = tester.getRect(find.byType(PlayerCard));
        expect((Offset.zero & monitor).intersect(popup), popup);
        expect(popup.overlaps(barBounds(desk.now)!), isFalse);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await settle(tester);
        expect(find.byType(PlayerCard), findsNothing, reason: side.name);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a click outside closes it', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      await tester.tapAt(tester.getTopLeft(module('player')) + inPlayer);
      await settle(tester);
      expect(find.byType(PlayerCard), findsOneWidget);
      await tester.tapAt(const Offset(1500, 800));
      await settle(tester);
      expect(find.byType(PlayerCard), findsNothing);
    });

    testWidgets('a second click closes it, a third opens it', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      for (final open in [true, false, true]) {
        await tester.tapAt(tester.getTopLeft(module('player')) + inPlayer);
        await settle(tester);
        expect(find.byType(PlayerCard), open ? findsOneWidget : findsNothing);
      }
    });

    testWidgets('the mouse alone does not open it', (tester) async {
      final desk = Desk();
      await desk.show(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(900, 800));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getTopLeft(module('player')) + inPlayer);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayerCard), findsNothing);
      expect(barTip.tip, isNotNull, reason: 'only its name shows');
    });
  });

  testWidgets('Usage opens its details at every size', (tester) async {
    for (final side in [PanelEdge.top, PanelEdge.right]) {
      for (final thickness in thicknesses) {
        final desk = Desk(
          first: environment(side: side, thickness: thickness),
        );
        await desk.show(tester);
        await tester.tap(module('usage'));
        await settle(tester);
        Finder inCard(Finder what) =>
            find.descendant(of: find.byType(UsageCard), matching: what);
        expect(inCard(find.textContaining('62')), findsWidgets);
        expect(inCard(find.textContaining('48')), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        barPopup.close();
      }
    }
  });

  group('session', () {
    Future<Desk> open(WidgetTester tester) async {
      final desk = Desk();
      await desk.show(tester);
      await tester.tap(module('power'));
      await settle(tester);
      return desk;
    }

    testWidgets('what closes apps asks first', (tester) async {
      final desk = await open(tester);
      expect(desk.power.calls, isEmpty);
      await tester.tap(find.text('Shut down'));
      await tester.pump();
      expect(find.text('Shut down?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.tap(find.text('Restart'));
      await tester.pump();
      expect(find.text('Restart?'), findsOneWidget);
      await tester.tap(find.text('Restart'));
      await tester.pump();
      await settle(tester);
      expect(desk.power.calls, [
        'request powerOff',
        'cancel',
        'request reboot',
        'confirm reboot',
      ]);
      expect(find.byType(SessionCard), findsNothing);
    });

    testWidgets('leaving takes back its own question only', (tester) async {
      final desk = await open(tester);
      await tester.tap(find.text('Log out'));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(desk.power.calls, ['request logout', 'cancel']);

      desk.power.calls.clear();
      await desk.power.request(SessionPowerAction.reboot);
      await tester.tap(module('power'));
      await settle(tester);
      expect(find.text('Restart?'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(desk.power.calls, ['request reboot']);
    });

    testWidgets('lock is one click', (tester) async {
      final desk = await open(tester);
      await tester.tap(find.text('Lock'));
      await tester.pump();
      await settle(tester);
      expect(desk.power.calls, ['request lock']);
      expect(find.byType(SessionCard), findsNothing);
    });
  });

  testWidgets('a popup leaves with its bar', (tester) async {
    for (final next in [
      environment(fullscreen: true),
      environment(locked: true),
      environment(side: PanelEdge.left),
    ]) {
      final desk = Desk();
      await desk.show(tester);
      await tester.tap(module('usage'));
      await settle(tester);
      expect(find.byType(UsageCard), findsOneWidget);
      await desk.change(tester, next);
      await settle(tester);
      expect(find.byType(UsageCard), findsNothing);
      expect(barPopup.popup, isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the keyboard opens a popup and a menu', (tester) async {
    final desk = Desk(
      options: layoutOf(const BarLayout(start: [BarEntry('power')])),
    );
    await desk.show(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.byType(SessionCard), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    // The focus is back on the item.
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await settle(tester);
    expect(barPopup.popup?.item, 'power');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(barPopup.popup?.kind, BarPopupKind.options);
  });

  testWidgets('Customize scrolls on a low monitor', (tester) async {
    final desk = Desk(first: environment(size: const Size(700, 300)));
    await desk.show(tester);
    openSettings(desk);
    await settle(tester);
    final popup = tester.getRect(find.byType(CustomizePanel));
    expect((Offset.zero & const Size(700, 300)).intersect(popup), popup);
    await tester.ensureVisible(find.text('Bar size'));
    await tester.pump();
    expect(tester.getRect(find.text('Bar size')).bottom, lessThan(300));
    expect(tester.getRect(find.text('Done')).bottom, lessThan(300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the words of each item are there for a screen reader', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final desk = Desk(
      options: layoutOf(BarLayout.initial.withEnabled('settings', true)),
    );
    await desk.show(tester);
    for (final label in [
      '14:32',
      '^CPU.*100',
      '^Bar settings',
      'Desktop 2.*current',
      '^Media',
    ]) {
      expect(
        find.bySemanticsLabel(RegExp(label, dotAll: true)),
        findsWidgets,
        reason: label,
      );
    }
    handle.dispose();
  });
}
