// SPDX-License-Identifier: GPL-3.0-only
/// The pinned apps and the open ones on a bar. SPEC 19.1.
library;

import 'dart:convert';
import 'dart:ui' show Tristate;

import 'package:licorice_flexbar/look.dart';
import 'package:licorice_flexbar/modules/apps.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/apps_cards.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/state/open_apps.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';

const installed = [
  LaunchableApplication(
    id: 'Files.desktop',
    appId: 'files',
    name: 'Files',
    windowAppIds: ['org.example.Files'],
  ),
  LaunchableApplication(
    id: 'mail.desktop',
    appId: 'mail',
    name: 'Mail',
    windowAppIds: [],
  ),
  LaunchableApplication(
    id: 'web.desktop',
    appId: 'web',
    name: 'Web browser',
    windowAppIds: [],
  ),
  LaunchableApplication(
    id: 'notes.desktop',
    appId: 'notes',
    name: 'Notes',
    windowAppIds: [],
  ),
];

AppWindow at(
  int id,
  String app, {
  int monitor = 1,
  int desktop = 1,
  bool here = true,
  bool active = false,
  bool minimized = false,
  bool attention = false,
}) => AppWindow(
  id: id,
  app: app,
  monitorId: monitor,
  desktop: desktop,
  here: here,
  active: active,
  minimized: minimized,
  attention: attention,
);

List<OpenApp> join(List<AppWindow> windows, [List<String> pinned = const []]) =>
    joinApps(pinned: pinned, installed: installed, windows: windows);

const two = {1: 'A-1', 2: 'B-1'}, three = {1: 'A-1', 2: 'B-1', 3: 'C-1'};

/// Only the apps are on the bar.
final only = layoutOf(emptyLayout.withEnabled('apps', true));

ShellState state(List<DenialWindow> windows) =>
    ShellState(windows: windows, windowSnapshotSequence: 1, locked: false);

Future<Desk> shown(
  WidgetTester tester, {
  List<String> pinned = const [],
  List<ApplicationWindow> here = const [],
  List<DenialWindow> all = const [],
  Map<String, Object> options = const {},
  ShellSurfaceEnvironment? first,
  ShellSurfaceEnvironment? second,
}) async {
  final desk = Desk(
    first: first ?? environment(thickness: 40),
    second: second,
    options: {
      ...only,
      ...options,
      if (pinned.isNotEmpty) pinnedAppsOption.id: jsonEncode(pinned),
    },
    shell: state(all),
  );
  desk.container.read(desk.computer.appCell.notifier).set(installed);
  desk.container.read(desk.computer.windowCell.notifier).set(here);
  await desk.show(tester);
  return desk;
}

Finder cellOf(String app) => find.byKey(ValueKey(app));
Finder mark(String app) =>
    find.descendant(of: cellOf(app).first, matching: find.byType(AppMark));
Finder pressed(String label) =>
    find.byWidgetPredicate((w) => w is Press && w.label == label);
Finder row(String label) => find.widgetWithText(PopupRow, label);

/// The keys from the start of the bar.
List<String> order(WidgetTester tester) {
  final marks = tester
      .widgetList<AppMark>(find.byType(AppMark))
      .map((mark) => mark.app.key)
      .toList();
  final places = {for (final app in marks) app: tester.getCenter(mark(app))};
  return marks..sort((a, b) {
    final d = places[a]! - places[b]!;
    return (d.dx + d.dy).sign.toInt();
  });
}

Future<TestGesture> mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: const Offset(900, 700));
  addTearDown(mouse.removePointer);
  return mouse;
}

void main() {
  setUpAll(loadFonts);

  group('the list', () {
    test('has the pinned ones first and the others as they opened', () {
      final apps = join(
        [
          at(9, 'web', active: true),
          at(4, 'org.example.files'),
          at(2, 'unknown.tool'),
          at(5, 'web'),
        ],
        ['mail.desktop', 'web.desktop', 'gone.desktop'],
      );
      expect(apps.map((a) => a.name), ['Mail', 'Web browser', 'Tool', 'Files']);
      expect(apps.map((a) => a.pinned), [true, true, false, false]);
      expect(apps[0].closed, isTrue);
      expect(apps[1].windows.map((w) => w.id), [5, 9]);
      expect(apps[2].launch, isNull);
      expect(apps[3].launch, 'Files.desktop');
    });

    test('knows an app by its window whatever it was pinned with', () {
      for (final id in ['files', 'FILES.desktop', 'org.example.Files']) {
        final apps = join([at(1, 'org.example.Files')], [id]);
        expect(apps, hasLength(1), reason: id);
        expect(apps.single.pinned, isTrue);
        expect(apps.single.closed, isFalse);
      }
    });

    test('an app is closed only without a window anywhere', () {
      final mail = join([at(1, 'mail', here: false, desktop: 3)]).single;
      expect(mail.closed, isFalse);
      expect(mail.active, isFalse);
      expect(mail.minimized, isFalse);
      expect(mail.away, hasLength(1));
    });

    test('is dim only with every window minimized here', () {
      bool dim(List<AppWindow> windows) => join(windows).single.minimized;
      expect(dim([at(1, 'mail', minimized: true)]), isTrue);
      expect(dim([at(1, 'mail', minimized: true), at(2, 'mail')]), isFalse);
      expect(dim([at(1, 'mail', minimized: true, here: false)]), isFalse);
    });

    test('a new order keeps the place of a pinned app that is not there', () {
      expect(reorder(['a', 'gone', 'b', 'c'], ['c', 'a', 'b']), [
        'c',
        'gone',
        'a',
        'b',
      ]);
    });
  });

  group('the words', () {
    void says(
      List<AppWindow> windows,
      String tip,
      String label, {
      MonitorNames monitors = two,
    }) {
      final app = join(windows, ['web']).single;
      expect(appTip(app, 1, monitors), tip);
      expect(appLabel(app, 1, monitors), label);
    }

    test('say where the windows are', () {
      AppWindow away(int id, {int monitor = 1, int desktop = 3}) =>
          at(id, 'web', here: false, monitor: monitor, desktop: desktop);
      says([], 'Web browser', 'Web browser, not open');
      says(
        [at(1, 'web', minimized: true)],
        'Web browser',
        'Web browser, 1 window, minimized',
      );
      says(
        [away(1)],
        'Web browser\n1 window on desktop 3',
        'Web browser, 1 window, on desktop 3',
      );
      says(
        [away(1, monitor: 2)],
        'Web browser\n1 window on the other monitor',
        'Web browser, 1 window, on the other monitor',
      );
      says(
        [away(1, monitor: 2)],
        'Web browser\n1 window on B-1',
        'Web browser, 1 window, on B-1',
        monitors: three,
      );
      says(
        [at(1, 'web'), at(2, 'web'), away(3)],
        'Web browser\n2 windows here, 1 on desktop 3',
        'Web browser, 3 windows, 1 on desktop 3',
      );
      says(
        [away(1), away(2, desktop: 4), away(3, desktop: 5)],
        'Web browser\n3 windows on other desktops',
        'Web browser, 3 windows on other desktops',
      );
      says(
        [at(1, 'web', attention: true)],
        'Web browser',
        'Web browser, 1 window, needs attention',
      );
    });

    test('of the menu say what closes', () {
      List<(String, int)> closes(List<AppWindow> windows) => [
        for (final close in closeChoices(join(windows, ['web']).single, 1, two))
          (close.label, close.windows.length),
      ];
      final away = at(9, 'web', here: false, desktop: 3);
      expect(closes([]), isEmpty);
      expect(closes([at(1, 'web')]), [('Close window', 1)]);
      expect(closes([at(1, 'web'), at(2, 'web'), at(3, 'web')]), [
        ('Close 3 windows', 3),
      ]);
      expect(closes([away]), [('Close window on desktop 3', 1)]);
      expect(closes([at(1, 'web'), at(2, 'web'), away]), [
        ('Close 2 windows here', 2),
        ('Close all 3 windows', 3),
      ]);
    });
  });

  group('a click', () {
    testWidgets('opens a closed app', (tester) async {
      final desk = await shown(tester, pinned: ['mail.desktop']);
      await tester.tap(mark('mail'));
      expect(desk.computer.calls, ['launch mail.desktop 1']);
    });

    testWidgets('goes to the only window, and minimizes the active one', (
      tester,
    ) async {
      final desk = await shown(
        tester,
        here: [
          window(id: 1, app: 'mail'),
          window(id: 2, app: 'web', active: false),
        ],
      );
      await tester.tap(mark('mail'));
      await tester.tap(mark('web'));
      expect(desk.computer.calls, ['minimize 1', 'activate 2']);
    });

    testWidgets('goes to a window on another desktop or monitor', (
      tester,
    ) async {
      final desk = await shown(
        tester,
        all: [
          appWindow(1, app: 'mail', desktop: 3),
          appWindow(2, app: 'web', desktop: 2, monitor: 2),
        ],
      );
      await tester.tap(mark('mail'));
      await tester.tap(mark('web'));
      expect(desk.computer.calls, [
        'desktop 1/3',
        'activate 1',
        'desktop 2/2',
        'activate 2',
      ]);
    });

    testWidgets(
      'with several windows shows all of them, and again hides them',
      (tester) async {
        final desk = await shown(
          tester,
          here: [window(id: 1, app: 'web', title: 'One')],
          all: [
            appWindow(1, app: 'web', title: 'One'),
            appWindow(2, app: 'web', title: 'Two', desktop: 3),
          ],
        );
        await tester.tap(mark('web'));
        await settle(tester);
        expect(desk.computer.calls, isEmpty);
        expect(find.byKey(const ValueKey('preview 1')), findsOneWidget);
        expect(find.byKey(const ValueKey('preview 2')), findsOneWidget);
        expect(find.text('Desktop 3'), findsOneWidget);
        await tester.tap(mark('web'));
        await settle(tester);
        expect(barPopup.popup, isNull);

        await tester.tap(mark('web'));
        await settle(tester);
        await tester.tap(pressed('Two, Desktop 3'));
        await settle(tester);
        expect(desk.computer.calls, ['desktop 1/3', 'activate 2']);
        expect(barPopup.popup, isNull);
      },
    );

    testWidgets('with the middle button opens one more window', (tester) async {
      final desk = await shown(tester, here: [window(app: 'web')]);
      await tester.tap(mark('web'), buttons: kMiddleMouseButton);
      expect(desk.computer.calls, ['launch web.desktop 1']);
    });
  });

  testWidgets('the wheel goes through the windows of this desktop', (
    tester,
  ) async {
    final desk = await shown(
      tester,
      here: [
        window(id: 1, app: 'web'),
        window(id: 2, app: 'web', active: false),
        window(id: 3, app: 'web', active: false, minimized: true),
      ],
      all: [appWindow(4, app: 'web', desktop: 3)],
    );
    await wheel(tester, mark('web'), 120);
    expect(desk.computer.calls, ['activate 2']);
  });

  group('the menu', () {
    testWidgets('opens a window, pins and closes', (tester) async {
      final desk = await shown(
        tester,
        here: [window(id: 1, app: 'web')],
        all: [
          appWindow(1, app: 'web'),
          appWindow(2, app: 'web', desktop: 3),
        ],
      );
      Future<void> choose(String label) async {
        await tester.tap(mark('web'), buttons: kSecondaryMouseButton);
        await settle(tester);
        await tester.tap(row(label));
        await settle(tester);
        expect(barPopup.popup, isNull);
      }

      await choose('New window');
      expect(desk.computer.calls, ['launch web.desktop 1']);
      await choose('Pin');
      expect(readPinned(desk.settings.state), ['web.desktop']);
      await choose('Unpin');
      expect(readPinned(desk.settings.state), isEmpty);
      await choose('Close window here');
      expect(desk.shell.closed, [1]);
      await choose('Close all 2 windows');
      expect(desk.shell.closed, [1, 1, 2]);
    });

    testWidgets('offers nothing that an unknown app cannot do', (tester) async {
      await shown(tester, here: [window(app: 'unknown.tool')]);
      await tester.tap(mark('unknown.tool'), buttons: kSecondaryMouseButton);
      await settle(tester);
      expect(row('New window'), findsNothing);
      expect(row('Pin'), findsNothing);
      expect(row('Close window'), findsOneWidget);
    });
  });

  group('a pointer that rests', () {
    Future<Desk> web(WidgetTester tester) => shown(
      tester,
      pinned: ['mail.desktop'],
      here: [window(id: 1, app: 'web')],
      all: [appWindow(1, app: 'web')],
    );

    testWidgets('shows the windows, which stay under it and then go', (
      tester,
    ) async {
      final desk = await web(tester);
      final pointer = await mouse(tester);
      await pointer.moveTo(tester.getCenter(mark('web')));
      await tester.pump(const Duration(milliseconds: 450));
      expect(barPopup.popup, isNull);
      await tester.pump(const Duration(milliseconds: 60));
      await settle(tester);
      expect(barPopup.popup!.passing, isTrue);
      expect(barTip.tip, isNull);

      // Over the space between them there is time to arrive.
      await pointer.moveTo(tester.getCenter(find.byType(WindowsCard)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(barPopup.popup, isNotNull);

      await pointer.moveTo(const Offset(900, 700));
      await tester.pump(const Duration(milliseconds: 150));
      expect(barPopup.popup, isNotNull);
      await tester.pump(const Duration(milliseconds: 60));
      expect(barPopup.popup, isNull);
      await settle(tester);
      expect(desk.computer.calls, isEmpty);
    });

    testWidgets('closes a window with its X', (tester) async {
      final desk = await web(tester);
      final pointer = await mouse(tester);
      await pointer.moveTo(tester.getCenter(mark('web')));
      await tester.pump(const Duration(milliseconds: 510));
      await settle(tester);
      final close = find.byWidgetPredicate(
        (w) => w is PopupIconButton && w.label.startsWith('Close '),
      );
      await pointer.moveTo(tester.getCenter(close));
      await settle(tester);
      await pointer.down(tester.getCenter(close));
      await pointer.up();
      await settle(tester);
      expect(desk.shell.closed, [1]);
      // The window is gone, and the popup with it.
      desk.shell.put(state([]));
      desk.container.read(desk.computer.windowCell.notifier).set([]);
      await settle(tester);
      expect(barPopup.popup, isNull);
    });

    testWidgets('says only the name of a closed app', (tester) async {
      await web(tester);
      final pointer = await mouse(tester);
      await pointer.moveTo(tester.getCenter(mark('mail')));
      await tester.pump(const Duration(milliseconds: 510));
      await settle(tester);
      expect(barPopup.popup, isNull);
      expect(barTip.tip!.lines, ['Mail']);
    });

    testWidgets('never takes the place of another popup', (tester) async {
      final desk = await web(tester);
      openSettings(desk);
      await settle(tester);
      final before = barPopup.popup;
      final pointer = await mouse(tester);
      await pointer.moveTo(tester.getCenter(mark('web')));
      await tester.pump(const Duration(milliseconds: 600));
      expect(barPopup.popup, same(before));
    });
  });

  group('the order of the pinned apps', () {
    const pinned = ['files.desktop', 'mail.desktop', 'web.desktop'];
    for (final side in [PanelEdge.top, PanelEdge.left]) {
      testWidgets('changes when one is dragged on the ${side.name}', (
        tester,
      ) async {
        final desk = await shown(
          tester,
          pinned: pinned,
          here: [window(app: 'notes')],
          first: environment(side: side, thickness: 48),
        );
        expect(order(tester), ['files', 'mail', 'web', 'notes']);
        final from = tester.getCenter(mark('files'));
        final by = tester.getCenter(mark('web')) - from;
        final hand = await tester.startGesture(
          from,
          kind: PointerDeviceKind.mouse,
        );
        for (var i = 1; i <= 10; i++) {
          await hand.moveTo(from + by * 1.2 * (i / 10));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await hand.up();
        await settle(tester);
        expect(order(tester), ['mail', 'web', 'files', 'notes']);
        expect(readPinned(desk.settings.state).map(sameApp), [
          'mail',
          'web',
          'files',
        ]);
        expect(desk.computer.calls, isEmpty);
      });
    }

    testWidgets('changes with Alt and the arrows', (tester) async {
      final desk = await shown(tester, pinned: pinned);
      final inner = find.descendant(
        of: mark('files'),
        matching: find.byKey(const ValueKey('icon files')),
      );
      Focus.of(tester.element(inner)).requestFocus();
      await tester.pump();
      Future<void> alt(LogicalKeyboardKey key) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await settle(tester);
      }

      await alt(LogicalKeyboardKey.arrowRight);
      expect(order(tester), ['mail', 'files', 'web']);
      await alt(LogicalKeyboardKey.arrowLeft);
      await alt(LogicalKeyboardKey.arrowLeft);
      expect(order(tester), ['files', 'mail', 'web']);
      expect(desk.computer.calls, isEmpty);
    });
  });

  testWidgets('without room the closed ones go to More, from the end', (
    tester,
  ) async {
    final desk = await shown(
      tester,
      pinned: ['files.desktop', 'mail.desktop', 'notes.desktop'],
      here: [window(id: 1, app: 'web')],
      first: environment(thickness: 40, size: const Size(130, 800)),
    );
    await settle(tester);
    expect(order(tester), contains('web'));
    final gone = barHidden.of(1);
    expect(gone, isNotEmpty);
    expect(gone, contains('${appPiece}notes'));
    expect(gone, isNot(contains('${appPiece}web')));
    expect(tester.takeException(), isNull);
    barPopup.open(const BarPopup(kind: BarPopupKind.more, monitorId: 1));
    await settle(tester);
    await tester.tap(row('Notes'));
    expect(desk.computer.calls, ['launch notes.desktop 1']);
  });

  group('the marks', () {
    /// The size of each, and whether it is hollow.
    List<(Size, bool)> marks(WidgetTester tester, String app) => [
      for (final element
          in find
              .descendant(
                of: find.descendant(of: mark(app), matching: find.byType(Flex)),
                matching: find.byType(BarShape),
              )
              .evaluate())
        (element.size!, (element.widget as BarShape).ring != null),
    ];

    for (final (thickness, dot, line, hollow) in [
      (36.0, const Size(3, 2), const Size(10, 2), const Size(4, 4)),
      (48.0, const Size(5, 3), const Size(16, 3), const Size(5, 5)),
    ]) {
      testWidgets('are at most three in a bar of $thickness', (tester) async {
        final desk = await shown(
          tester,
          first: environment(thickness: thickness),
          here: [
            window(id: 1, app: 'web', active: false),
            window(id: 2, app: 'web', active: false),
            window(id: 3, app: 'mail'),
          ],
          all: [
            for (final id in [5, 6, 7]) appWindow(id, app: 'web', desktop: 3),
            appWindow(8, app: 'files', desktop: 2),
          ],
        );
        expect(marks(tester, 'web'), [
          (dot, false),
          (dot, false),
          (hollow, true),
        ]);
        expect(marks(tester, 'mail'), [(line, false)]);
        expect(marks(tester, 'files'), [(hollow, true)]);
        expect(desk.computer.calls, isEmpty);
        // The marks are under the icon and never on it.
        for (final app in ['web', 'mail', 'files']) {
          final icon = tester.getRect(
            find.descendant(
              of: mark(app),
              matching: find.byWidgetPredicate(
                (w) => w.key.toString().contains('icon '),
              ),
            ),
          );
          for (final shape
              in find
                  .descendant(of: mark(app), matching: find.byType(BarShape))
                  .evaluate()) {
            final rect = tester.getRect(find.byWidget(shape.widget));
            if (rect.width > 16) continue;
            expect(rect.overlaps(icon), isFalse, reason: '$app $rect $icon');
          }
        }
      });
    }

    testWidgets('of a Taskbar of 36 px have an icon of 20', (tester) async {
      await shown(
        tester,
        first: environment(thickness: 36),
        options: {styleOption.id: BarStyle.taskbar.name},
        here: [window(app: 'web')],
      );
      expect(tester.getSize(mark('web')), const Size.square(28));
      expect(
        tester.getSize(find.byKey(const ValueKey('icon web'))),
        const Size.square(20),
      );
    });
  });

  testWidgets('a reader hears the name, the windows and the state', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await shown(tester, here: [window(app: 'web')]);
    final node = tester.getSemantics(mark('web'));
    expect(node.label, 'Web browser, 1 window');
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isSelected, Tristate.isTrue);
    handle.dispose();
  });
}
