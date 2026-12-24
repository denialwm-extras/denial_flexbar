// SPDX-License-Identifier: GPL-3.0-only
/// Popups, the Media panel and the Task Manager are as see-through as the bar,
/// with one blur behind each. The switch makes all of them solid. SPEC 27.
library;

import 'package:denial_flexbar/colors.dart';
import 'package:denial_flexbar/denial_flexbar.dart' show FlexBarSettings;
import 'package:denial_flexbar/layout_model.dart';
import 'package:denial_flexbar/options.dart';
import 'package:denial_flexbar/pictures.dart';
import 'package:denial_flexbar/popups/branding.dart';
import 'package:denial_flexbar/popups/panel_card.dart';
import 'package:denial_flexbar/popups/popup_layer.dart';
import 'package:denial_flexbar/smooth.dart';
import 'package:denial_flexbar/state/bars.dart';
import 'package:denial_flexbar/state/history.dart';
import 'package:denial_flexbar/state/popup.dart';
import 'package:denial_flexbar/tasks/manager.dart';
import 'package:denial_flexbar/tasks/table.dart';
import 'package:denial_flexbar/tasks/window.dart';
import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';
import 'way_back_test.dart' show withRef;

const _modes = ShellTransparencyMode.values;
const _bar = 40.0;

ShellThemeData _theme(
  Look look, [
  double opacity = 1,
  ShellTransparencyMode mode = ShellTransparencyMode.blur,
]) => look.theme().copyWith(
  panelOpacity: opacity,
  transparencyMode: mode,
  glass: look.theme().glass.copyWith(opacity: opacity),
);

Desk _desk(ShellThemeData theme, {Map<String, Object> options = const {}}) =>
    Desk(
      theme: theme,
      first: environment(size: const Size(1920, 1080), thickness: _bar),
      options: {
        ...layoutOf(BarLayout.initial.withEnabled('panel', true)),
        ...options,
      },
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(module('panel'));
  await settle(tester);
  await _play(tester);
}

/// The settings and the theme arrive.
Future<void> _play(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

/// What draws the background of the popup.
Finder _ground() => find.byWidgetPredicate(
  (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_ShapePainter',
);

({Color from, Color? to, BarPopup popup}) _shape(WidgetTester tester) {
  final painter = tester.widget<CustomPaint>(_ground()).painter! as dynamic;
  return (
    // ignore: avoid_dynamic_calls
    from: painter.color as Color,
    // ignore: avoid_dynamic_calls
    to: painter.to as Color?,
    // ignore: avoid_dynamic_calls
    popup: painter.popup as BarPopup,
  );
}

Finder _filters() => find.descendant(
  of: find.byType(PopupLayer),
  matching: find.byType(BackdropFilter),
);

Color _label(WidgetTester tester) =>
    (tester
                .widget<DecoratedBox>(
                  find
                      .descendant(
                        of: find.byType(ExtrasBlock),
                        matching: find.byType(DecoratedBox),
                      )
                      .first,
                )
                .decoration
            as SmoothBox)
        .color!;

/// Everything that has to follow from how solid the bar is.
void _expect(
  WidgetTester tester,
  ShellThemeData theme,
  double opacity, {
  required bool joined,
  String? why,
}) {
  final shape = _shape(tester), colors = PanelColors(theme);
  expect(shape.from.a, closeTo(opacity, 0.005), reason: why);
  expect(shape.to!.a, closeTo(opacity, 0.005), reason: why);
  expect(shape.from.withValues(alpha: 1), colors.from, reason: why);
  expect(shape.to!.withValues(alpha: 1), colors.to, reason: why);
  final blurred = opacity < 1 && theme.backdropBlurEnabled;
  expect(_filters(), blurred ? findsOneWidget : findsNothing, reason: why);
  expect(
    find.descendant(
      of: find.byType(PanelCard),
      matching: find.byType(BackdropFilter),
    ),
    findsNothing,
    reason: why,
  );
  final ground = tester.getRect(_ground());
  if (blurred) {
    expect(tester.getRect(_filters()), ground, reason: 'behind all, $why');
  }
  expect(shape.popup.fused, joined, reason: why);
  expect(ground.top, joined ? _bar : _bar + popupGap, reason: why);
  // The label never lets more than a fifth through, and its marks nothing.
  expect(_label(tester).a, closeTo(opacity < .8 ? .8 : opacity, .005));
  final words = tester.widget<Text>(find.text('denial extras'));
  expect(words.style!.color!.a, 1);
  for (final mark in tester.widgetList<ShapePicture>(
    find.descendant(
      of: find.byType(ExtrasBlock),
      matching: find.byType(ShapePicture),
    ),
  )) {
    expect(mark.shapes.map((s) => s.color.a), everyElement(1));
  }
  expect(tester.takeException(), isNull);
}

void main() {
  for (final look in [Look.dark, Look.light]) {
    for (final mode in _modes) {
      for (final opacity in [1.0, 0.75, 0.6, 0.4, 0.1]) {
        testWidgets('${look.name}, ${mode.name}, $opacity', (tester) async {
          // The bar as the system, with its own, and without a background.
          for (final background in BarBackground.values) {
            final own = background == BarBackground.own;
            // With its own one, what the system has does not count.
            final theme = _theme(look, own ? 1.1 - opacity : opacity, mode);
            final desk = _desk(
              theme,
              options: {
                backgroundOption.id: background.name,
                opacityOption.id: opacity * 100,
              },
            );
            await desk.show(tester);
            expect(
              seeThroughOption.read(desk.settings.state),
              isTrue,
              reason: 'at the start',
            );
            await _open(tester);
            _expect(
              tester,
              theme,
              // The bar can go down to nothing, a popup cannot.
              own && opacity < .4 ? .4 : opacity,
              joined: opacity == 1 && background != BarBackground.none,
              why: background.name,
            );
            barPopup.close();
            await settle(tester);
            await tester.pumpWidget(const SizedBox.shrink());
          }
        });
      }
    }
  }

  testWidgets('it follows the bar while it is open', (tester) async {
    final solid = _theme(Look.dark);
    final desk = _desk(solid);
    await desk.show(tester);
    await _open(tester);
    _expect(tester, solid, 1, joined: true);
    final card = tester.element(find.byType(PanelCard));
    for (final (theme, opacity) in [
      (_theme(Look.dark, .75), .75),
      (_theme(Look.dark, .4, ShellTransparencyMode.glass), .4),
      (_theme(Look.light, .4, ShellTransparencyMode.off), .4),
      (_theme(Look.light), 1.0),
      (_theme(Look.dark, .75, ShellTransparencyMode.glass), .75),
    ]) {
      await desk.wear(tester, theme);
      await _play(tester);
      _expect(tester, theme, opacity, joined: opacity == 1, why: '$opacity');
    }
    // The settings of the bar, over the same theme.
    final theme = desk.theme;
    desk.settings
      ..setPluginOption(backgroundOption.id, 'own')
      ..setPluginOption(opacityOption.id, 100.0);
    await _play(tester);
    _expect(tester, theme, 1, joined: true, why: 'own');
    desk.settings.setPluginOption(opacityOption.id, 40.0);
    await _play(tester);
    _expect(tester, theme, .4, joined: false, why: 'own');
    desk.settings.setPluginOption(backgroundOption.id, 'none');
    await _play(tester);
    _expect(tester, theme, .75, joined: false, why: 'none');
    desk.settings.setPluginOption(backgroundOption.id, 'system');
    // Solid, but the bar is not, so they stay apart.
    desk.settings.setPluginOption(seeThroughOption.id, false);
    await _play(tester);
    _expect(tester, theme, 1, joined: false, why: 'switched off');
    desk.settings.setPluginOption(seeThroughOption.id, true);
    await _play(tester);
    _expect(tester, theme, .75, joined: false, why: 'switched on');
    // All of this in the same panel, not in a new one.
    expect(tester.element(find.byType(PanelCard)), same(card));
  });

  testWidgets('it opens joined as it becomes joined', (tester) async {
    final desk = _desk(_theme(Look.dark, .75));
    await desk.show(tester);
    await _open(tester);
    await desk.wear(tester, _theme(Look.dark));
    await _play(tester);
    final live = _shape(tester).popup, at = tester.getRect(_ground());
    barPopup.close();
    await settle(tester);
    await _open(tester);
    final fresh = _shape(tester).popup;
    expect(tester.getRect(_ground()), at);
    expect(
      (live.corner, live.cornerEnd, live.solidStart, live.solidEnd, live.round),
      (
        fresh.corner,
        fresh.cornerEnd,
        fresh.solidStart,
        fresh.solidEnd,
        fresh.round,
      ),
    );
  });

  testWidgets('every popup is as its bar', (tester) async {
    for (final mode in _modes) {
      for (final on in [true, false]) {
        for (final opacity in [1.0, .6]) {
          final theme = _theme(Look.dark, opacity, mode);
          final desk = _desk(theme, options: {seeThroughOption.id: on});
          await desk.show(tester);
          await tester.tap(module('panel'), buttons: 2);
          await settle(tester);
          final menu = barPopup.popup!, solid = !on || opacity == 1;
          expect(menu.kind, BarPopupKind.menu);
          for (final kind in BarPopupKind.values) {
            if ([BarPopupKind.windows, BarPopupKind.app].contains(kind)) {
              continue; // They need an app, and have the same background.
            }
            final why = '${kind.name} ${mode.name} $on $opacity';
            barPopup.open(
              kind == BarPopupKind.customize
                  ? menu.customize()
                  : menu.to(kind, item: 'panel'),
            );
            await settle(tester);
            await _play(tester);
            final shape = _shape(tester), ground = tester.getRect(_ground());
            expect(shape.from.a, closeTo(solid ? 1 : .6, .005), reason: why);
            final blurred = !solid && theme.backdropBlurEnabled;
            expect(_filters(), blurred ? findsOneWidget : findsNothing);
            if (blurred) {
              expect(tester.getRect(_filters()), ground, reason: why);
            }
            // Only a solid one grows out of a bar, and only of a solid bar.
            expect(
              shape.popup.fused,
              opacity == 1 && kind != BarPopupKind.customize,
              reason: why,
            );
            expect(tester.takeException(), isNull, reason: why);
          }
          barPopup.close();
          await settle(tester);
          await tester.pumpWidget(const SizedBox.shrink());
        }
      }
    }
  });

  Map<String, Object> clear(double percent) => {
    backgroundOption.id: 'own',
    opacityOption.id: percent,
  };
  Map<String, Object> second(BarState state, double percent) => {
    barKey(1, barStateOption.id): state.name,
    barKey(1, 'denial_flexbar.side'): PanelEdge.bottom.name,
    for (final MapEntry(:key, :value) in clear(percent).entries)
      barKey(1, key): value,
  };

  testWidgets('two bars, and each popup as its own', (tester) async {
    final desk = _desk(
      _theme(Look.dark, .5),
      options: {...clear(80), ...second(BarState.on, 60)},
    );
    await desk.show(tester);
    for (final (y, opacity) in [(20.0, .8), (1060.0, .6)]) {
      await tester.tapAt(Offset(700, y), buttons: 2);
      await settle(tester);
      expect(_shape(tester).from.a, closeTo(opacity, .005));
      barPopup.open(barPopup.popup!.customize());
      await settle(tester);
      expect(_shape(tester).from.a, closeTo(opacity, .005));
      barPopup.close();
      await settle(tester);
    }
  });

  testWidgets('the name of an item, without a blur', (tester) async {
    for (final (options, opacity) in [
      (<String, Object>{}, .85),
      (clear(90), .9),
      (<String, Object>{seeThroughOption.id: false}, 1.0),
    ]) {
      final desk = _desk(_theme(Look.dark, .4), options: options);
      await desk.show(tester);
      barTip.enter(
        desk,
        () => const BarTip(
          place: BarPopup(
            kind: BarPopupKind.menu,
            monitorId: 1,
            side: PanelEdge.top,
            anchor: Rect.fromLTWH(500, 0, 80, 40),
            barEdge: 40,
          ),
          lines: ['Its name'],
        ),
      );
      await tester.pump(BarTipController.wait);
      await tester.pump();
      final box = tester.widget<DecoratedBox>(
        find
            .ancestor(
              of: find.text('Its name'),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final color = (box.decoration as SmoothBox).color!;
      expect(color.a, closeTo(opacity, .005));
      expect(_filters(), findsNothing);
      barTip.hide();
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  group('Task Manager', () {
    final window = find.byType(TaskWindow);
    Finder inside(Finder what) => find.descendant(of: window, matching: what);
    final filter = inside(find.byType(BackdropFilter));
    final ground = inside(find.byKey(const ValueKey('window')));
    double alpha(WidgetTester tester) =>
        (tester.widget<DecoratedBox>(ground).decoration as SmoothBox).color!.a;
    void expectWindow(WidgetTester tester, double opacity, {bool blur = true}) {
      expect(alpha(tester), closeTo(opacity, .005));
      final blurred = blur && opacity < 1;
      expect(filter, blurred ? findsOneWidget : findsNothing);
      if (blurred) expect(tester.getRect(filter), tester.getRect(ground));
      expect(tester.takeException(), isNull);
    }

    Future<Desk> open(
      WidgetTester tester,
      ShellThemeData theme, [
      Map<String, Object> options = const {},
    ]) async {
      final desk = _desk(theme, options: options);
      await desk.show(tester);
      taskManager.open(1, page: TaskPage.processes);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      return desk;
    }

    Future<void> close(WidgetTester tester) async {
      taskManager.close();
      await settle(tester);
      await tester.pumpWidget(const SizedBox.shrink());
    }

    testWidgets('is as the bar in every mode', (tester) async {
      for (final look in [Look.dark, Look.light]) {
        for (final mode in _modes) {
          for (final opacity in [1.0, .6, .1]) {
            await open(tester, _theme(look, opacity, mode));
            expectWindow(
              tester,
              opacity,
              blur: mode != ShellTransparencyMode.off,
            );
            await close(tester);
          }
        }
      }
    });

    testWidgets('is as the first bar that is on', (tester) async {
      final theme = _theme(Look.dark, .5);
      Map<String, Object> first(BarState state) => {
        ...clear(80),
        barStateOption.id: state.name,
      };
      for (final (options, opacity) in [
        ({...first(BarState.on), ...second(BarState.on, 60)}, .8),
        ({...first(BarState.off), ...second(BarState.on, 60)}, .6),
        ({...first(BarState.off), ...second(BarState.off, 60)}, .8),
        ({...clear(10)}, .4),
        ({...clear(10), seeThroughOption.id: false}, 1.0),
      ]) {
        await open(tester, theme, options);
        expectWindow(tester, opacity);
        await close(tester);
      }
    });

    testWidgets('changes while it is open, and keeps its page', (tester) async {
      final desk = await open(tester, _theme(Look.dark));
      expectWindow(tester, 1);
      final rows = tester.element(inside(find.byType(TableRowOf)).first);
      await desk.wear(tester, _theme(Look.dark, .6));
      await _play(tester);
      expectWindow(tester, .6);
      desk.settings.setPluginOption(seeThroughOption.id, false);
      await _play(tester);
      expectWindow(tester, 1);
      desk.settings
        ..setPluginOption(seeThroughOption.id, true)
        ..setPluginOption(backgroundOption.id, 'own')
        ..setPluginOption(opacityOption.id, 75.0);
      await _play(tester);
      expectWindow(tester, .75);
      expect(
        tester.element(inside(find.byType(TableRowOf)).first),
        same(rows),
        reason: 'the same rows, not new ones',
      );
      await close(tester);
    });

    testWidgets('one blur, which goes where the window goes', (tester) async {
      await open(tester, _theme(Look.dark, .6));
      // A menu and a question are solid, over the same window.
      final player = inside(find.text('player')).first;
      await tester.tap(player, buttons: 2);
      await settle(tester);
      expect(inside(find.text('End process')), findsWidgets);
      expectWindow(tester, .6);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      await tester.tap(player);
      await settle(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await settle(tester);
      expect(inside(find.text('Cancel')), findsOneWidget);
      expectWindow(tester, .6);
      await tester.tap(inside(find.text('Cancel')));
      await settle(tester);
      final before = tester.getRect(ground);
      await tester.dragFrom(
        before.topCenter + const Offset(0, 20),
        const Offset(-60, 40),
      );
      await settle(tester);
      expectWindow(tester, .6);
      final moved = tester.getRect(ground);
      expect(moved.topLeft, isNot(before.topLeft));
      expect(moved.size, before.size);
      await tester.dragFrom(
        moved.bottomRight - const Offset(3, 3),
        const Offset(-80, -50),
      );
      await settle(tester);
      expectWindow(tester, .6);
      expect(tester.getRect(ground).width, lessThan(moved.width));
      await close(tester);
    });
  });

  testWidgets('the switch says what it does, and warns', (tester) async {
    Finder text(String text) => find.text(text, skipOffstage: false);
    final note = text('Popups and Task Manager match the bar.');
    final warning = text('Text may be hard to read on some wallpapers.');
    final desk = _desk(_theme(Look.dark));
    await desk.show(tester);
    barPopup.open(const BarPopup(kind: BarPopupKind.customize, monitorId: 1));
    await settle(tester);
    for (final (on, opacity, warns) in [
      (true, 1.0, false),
      (true, .85, false),
      (true, .8, true),
      (false, .8, false),
    ]) {
      desk.settings.setPluginOption(seeThroughOption.id, on);
      await desk.wear(tester, _theme(Look.dark, opacity));
      await _play(tester);
      expect(note, findsOneWidget);
      expect(
        warning,
        warns ? findsOneWidget : findsNothing,
        reason: '$opacity',
      );
    }
    expect(find.textContaining('always follows'), findsNothing);
    final row = const FlexBarSettings()
        .rows(tester.element(note))
        .whereType<SettingsRow>()
        .firstWhere((row) => row.option.id == seeThroughOption.id);
    expect(
      row.description,
      'Popups and Task Manager match the bar. Turn off for solid backgrounds.',
    );
  });

  testWidgets('Restore defaults turns it on, and Undo off', (tester) async {
    final desk = _desk(
      _theme(Look.dark),
      options: {seeThroughOption.id: false},
    );
    await desk.show(tester);
    bool on() => seeThroughOption.read(desk.settings.state);
    expect(on(), isFalse, reason: 'what somebody chose stays');
    openSettings(desk);
    await settle(tester);
    await withRef(tester, desk, barHistory.restoreDefaults);
    expect(on(), isTrue);
    await withRef(tester, desk, barHistory.undo);
    expect(on(), isFalse);
  });
}
