// SPDX-License-Identifier: GPL-3.0-only
/// What a click on the clock opens.
library;

import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/input.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';

/// Works like the sidebar plugin: one for all monitors, and a press outside of
/// it closes it.
class Sidebar extends ChangeNotifier implements ShellAction {
  int? monitor;
  final story = <String>[];
  Object? error;

  void _set(int? next) {
    if (monitor == next) return;
    monitor = next;
    story.add(next == null ? 'closed' : 'open $next');
    notifyListeners();
  }

  @override
  String get id => 'licorice_nook_bar.toggle';
  @override
  String get provider => 'Sidebar';
  @override
  String label(BuildContext context) => 'Toggle sidebar';
  @override
  String description(BuildContext context) => '';
  @override
  void invoke(ShellActionContext context) {
    if (error case final error?) throw error;
    _set(monitor == null ? context.monitorId : null);
  }

  Widget on(ShellSurfaceEnvironment environment) => Positioned(
    left: 0,
    top: 100,
    width: 300,
    height: 400,
    child: ListenableBuilder(
      listenable: this,
      builder: (context, _) => ShellOutsidePressScope(
        debugLabel: 'Sidebar',
        active: monitor == environment.output.monitorId,
        onOutsidePress: () => _set(null),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

/// Another action, before the one that is searched.
class Other extends Sidebar {
  @override
  String get id => 'other.toggle';
}

Desk withSidebar(
  Sidebar sidebar, {
  PanelEdge side = PanelEdge.top,
  bool second = false,
  String? opens,
}) => Desk(
  first: environment(
    side: side,
    thickness: 48,
    outputs: second ? const ['TEST-1', 'TEST-2'] : const [],
  ),
  second: second
      ? environment(
          side: side,
          thickness: 48,
          outputs: const ['TEST-1', 'TEST-2'],
          monitorId: 2,
          origin: Offset(monitor.width, 0),
        )
      : null,
  actions: [Other(), sidebar],
  beside: sidebar.on,
  options: opens == null
      ? const {}
      : layoutOf(BarLayout.initial.withOption('clock', 'opens', opens)),
);

Finder clockOf(int monitor) => monitor == 1
    ? module('clock').first
    : find.descendant(
        of: find.byKey(const ValueKey('second')),
        matching: module('clock'),
      );

void main() {
  setUpAll(loadFonts);

  testWidgets('a click opens the sidebar and the next one closes it', (
    tester,
  ) async {
    for (final side in [
      PanelEdge.top,
      PanelEdge.bottom,
      PanelEdge.left,
      PanelEdge.right,
    ]) {
      for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
        final sidebar = Sidebar(), reason = '${side.name} ${kind.name}';
        final desk = withSidebar(sidebar, side: side);
        await desk.show(tester);
        for (var i = 0; i < 3; i++) {
          await tester.tapAt(tester.getCenter(module('clock')), kind: kind);
          await settle(tester);
        }
        expect(sidebar.story, ['open 1', 'closed', 'open 1'], reason: reason);
        expect(desk.computer.calls, isEmpty, reason: reason);
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('it answers when the button goes down, and once', (tester) async {
    final sidebar = Sidebar();
    await withSidebar(sidebar).show(tester);
    final press = await tester.startGesture(
      tester.getCenter(module('clock')),
      kind: PointerDeviceKind.mouse,
    );
    expect(sidebar.story, ['open 1']);
    // Long enough to be seen as open before the button is up.
    await settle(tester);
    await press.up();
    await settle(tester);
    expect(sidebar.story, ['open 1']);
  });

  testWidgets('with two monitors it opens where the click was', (tester) async {
    final sidebar = Sidebar();
    await withSidebar(sidebar, second: true).show(tester);
    for (final monitor in [2, 2, 1, 2, 2]) {
      await tester.tap(clockOf(monitor));
      await settle(tester);
    }
    // One sidebar for both, so a click on the other clock closes it.
    expect(sidebar.story, ['open 2', 'closed', 'open 1', 'closed', 'open 2']);
  });

  testWidgets('without the sidebar it opens the dashboard', (tester) async {
    for (final actions in [
      null,
      <ShellAction>[],
      <ShellAction>[Other()],
    ]) {
      for (final opens in [null, 'sidebar', 'dashboard']) {
        final desk = Desk(
          options: opens == null
              ? const {}
              : layoutOf(BarLayout.initial.withOption('clock', 'opens', opens)),
        )..actions = actions;
        await desk.show(tester);
        await tester.tap(module('clock'));
        await settle(tester);
        expect(desk.computer.calls, ['dashboard'], reason: '$actions $opens');
        expect(find.bySemanticsLabel(RegExp('Toggle sidebar')), findsNothing);
        barPopup.close();
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('the sidebar can come and go while the bar runs', (tester) async {
    final sidebar = Sidebar();
    final desk = Desk()..actions = [];
    await desk.show(tester);
    await tester.tap(module('clock'));
    desk.actions = [sidebar];
    await desk.change(tester, desk.now);
    await tester.tap(module('clock'));
    // Gone, and the bar was not built again since.
    desk.actions = [];
    await desk.change(tester, desk.now);
    await tester.tap(module('clock'));
    expect(sidebar.story, ['open 1']);
    expect(desk.computer.calls, ['dashboard', 'dashboard']);
  });

  testWidgets('with the dashboard chosen the sidebar stays away', (
    tester,
  ) async {
    final sidebar = Sidebar();
    final desk = withSidebar(sidebar, opens: 'dashboard');
    await desk.show(tester);
    await tester.tap(module('clock'));
    await settle(tester);
    expect(desk.computer.calls, ['dashboard']);
    expect(sidebar.story, isEmpty);
  });

  testWidgets('the keyboard and a screen reader do the same', (tester) async {
    final handle = tester.ensureSemantics();
    final sidebar = Sidebar();
    final desk = withSidebar(sidebar);
    await desk.show(tester);
    await tester.pump();
    final clock = find.semantics.byLabel(RegExp('Toggle sidebar'));
    expect(clock, findsOne);
    tester.semantics.performAction(clock, SemanticsAction.tap);
    await settle(tester);
    tester.semantics.performAction(clock, SemanticsAction.tap);
    await settle(tester);
    expect(sidebar.story, ['open 1', 'closed']);

    // A press that ends elsewhere does not take the next key.
    final press = await tester.startGesture(tester.getCenter(module('clock')));
    await press.moveBy(const Offset(0, 300));
    await press.up();
    await settle(tester);
    Focus.of(
      tester.element(
        find
            .descendant(of: module('clock'), matching: find.byType(Padding))
            .first,
      ),
    ).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await settle(tester);
    expect(sidebar.story, ['open 1', 'closed', 'open 1', 'closed', 'open 1']);
    expect(desk.computer.calls, isEmpty);
    handle.dispose();
  });

  testWidgets('the other buttons do not open it', (tester) async {
    final sidebar = Sidebar();
    await withSidebar(sidebar).show(tester);
    for (final button in [
      kMiddleMouseButton,
      kBackMouseButton,
      kSecondaryButton,
    ]) {
      await tester.tapAt(
        tester.getCenter(module('clock')),
        buttons: button,
        kind: PointerDeviceKind.mouse,
      );
      await settle(tester);
    }
    expect(sidebar.story, isEmpty);
    expect(barPopup.popup?.kind, BarPopupKind.menu);
  });

  testWidgets('an error in the sidebar stays there', (tester) async {
    final sidebar = Sidebar()..error = StateError('invented');
    await withSidebar(sidebar).show(tester);
    await tester.tap(module('clock'));
    await tester.pump();
    expect(tester.takeException(), isStateError);
    await tester.tap(module('audio'));
    await settle(tester);
    expect(barPopup.popup, isNotNull);
  });

  testWidgets('the row of More opens the same', (tester) async {
    for (final (opens, story, calls) in [
      ('sidebar', ['open 1', 'closed', 'open 1'], <String>[]),
      ('dashboard', <String>[], ['dashboard', 'dashboard']),
    ]) {
      final sidebar = Sidebar();
      final desk = withSidebar(sidebar, opens: opens);
      await desk.show(tester);
      Future<void> row() async {
        barHidden.update(1, const ['clock']);
        barPopup.open(
          const BarPopup(monitorId: 1, kind: BarPopupKind.more, item: 'more'),
        );
        await settle(tester);
        await tester.tap(find.text('Clock'));
        await settle(tester);
        expect(barPopup.popup, isNull);
      }

      await row();
      if (opens == 'sidebar') {
        await tester.tapAt(const Offset(900, 700));
        await settle(tester);
      }
      await row();
      expect(sidebar.story, story);
      expect(desk.computer.calls, calls);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets(
    'the sidebar is a choice only where it is installed, and is saved',
    (tester) async {
      for (final there in [true, false]) {
        final sidebar = Sidebar();
        final desk = withSidebar(sidebar);
        if (!there) desk.actions = [Other()];
        await desk.show(tester);
        barPopup.open(
          const BarPopup(
            kind: BarPopupKind.options,
            monitorId: 1,
            item: 'clock',
          ),
        );
        await settle(tester);
        expect(find.text('Clicking it opens'), findsOneWidget);
        expect(find.text('Media panel'), findsOneWidget);
        expect(find.text('Sidebar'), there ? findsOneWidget : findsNothing);
        if (there) {
          await tester.tap(find.text('Denial dashboard'));
          await settle(tester);
          expect(desk.layout.entry('clock')?.options['opens'], 'dashboard');
          barPopup.close();
          await settle(tester);
          await tester.tap(module('clock'));
          expect(desk.computer.calls, ['dashboard']);
          expect(sidebar.story, isEmpty);
        }
        barPopup.close();
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
