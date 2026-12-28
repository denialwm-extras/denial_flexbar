// SPDX-License-Identifier: GPL-3.0-only
/// The bar follows the look of the system while it runs, and reads only what
/// it shows.
library;

import 'dart:ui' as ui;

import 'package:licorice_flexbar/colors.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/look.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/menu_cards.dart';
import 'package:licorice_flexbar/state/meminfo.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bar_checks.dart';
import 'fakes.dart';
import 'hands.dart';

/// The colors that are on the screen at some points, in pixels of a monitor
/// with this [scale].
Future<List<Color>> seen(
  WidgetTester tester,
  Desk desk,
  List<Offset> at, {
  double scale = 1,
}) async => (await tester.runAsync(() async {
  final screen =
      desk.repaint.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await screen.toImage(pixelRatio: scale);
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  image.dispose();
  return [
    for (final point in at)
      switch ((point.dy.floor() * image.width + point.dx.floor()) * 4) {
        final i => Color.fromARGB(
          bytes.getUint8(i + 3),
          bytes.getUint8(i),
          bytes.getUint8(i + 1),
          bytes.getUint8(i + 2),
        ),
      },
  ];
}))!;

void expectColor(Color actual, Color expected, String reason) {
  for (final (a, b) in [
    (actual.r, expected.r),
    (actual.g, expected.g),
    (actual.b, expected.b),
  ]) {
    expect(a, closeTo(b, 2.5 / 255), reason: '$reason: $actual, $expected');
  }
}

void main() {
  setUpAll(loadFonts);

  testWidgets('a new theme changes the bar and an open popup at once', (
    tester,
  ) async {
    final desk = Desk(
      first: environment(thickness: 48),
      options: {styleOption.id: 'floating'},
    );
    await desk.show(tester);
    final saved = {...desk.settings.state.plugins.values};
    await tester.tapAt(const Offset(560, 24), buttons: 2);
    await settle(tester);
    expect(find.byType(MenuCard), findsOneWidget);
    final row = tester.getRect(find.text('Customize bar'));
    for (final look in [...Look.values, Look.dark]) {
      for (final accent in [const Color(0xFF00897B), const Color(0xFFE91E63)]) {
        await desk.wear(tester, look.theme(accent: accent));
        await tester.pump(const Duration(milliseconds: 400));
        final colors = BarColors(desk.theme);
        final [bar, popup, active] = await seen(tester, desk, [
          const Offset(560, 24),
          Offset(row.right + 8, row.top - 6),
          tester.getRect(desktop(2)).centerLeft + const Offset(9, 0),
        ]);
        // Glass lets what is behind it through, as far as the system says.
        const behind = Color(0xff33414f);
        expectColor(
          bar,
          Color.alphaBlend(colors.bar, behind),
          '${look.name} bar',
        );
        expectColor(
          popup,
          Color.alphaBlend(
            colors.surface.withValues(alpha: colors.bar.a),
            behind,
          ),
          '${look.name} popup',
        );
        expectColor(active, colors.mark, '${look.name} $accent desktop');
      }
    }
    // Nothing of the theme is saved.
    expect(desk.settings.state.plugins.values, saved);
  });

  testWidgets('the font and the corners are those of the system', (
    tester,
  ) async {
    final desk = Desk(
      first: environment(thickness: 48),
      options: {styleOption.id: 'floating'},
    );
    await desk.show(tester);
    String? font() => tester
        .renderObject<RenderParagraph>(
          find.descendant(
            of: module('clock'),
            matching: find.byWidgetPredicate(
              (w) => w is RichText && w.text.toPlainText() == '14:32',
            ),
          ),
        )
        .text
        .style
        ?.fontFamily;
    final corner =
        tester.getTopLeft(find.byKey(const ValueKey('body 0'))) +
        const Offset(1, 1);
    final [round] = await seen(tester, desk, [corner]);
    final first = font();
    await desk.wear(tester, Look.dark.theme(corners: 0, font: 'Roboto'));
    await tester.pump(const Duration(milliseconds: 400));
    final [square] = await seen(tester, desk, [corner]);
    expect(font(), 'Roboto');
    expect(first, isNot('Roboto'));
    expect(round, isNot(square));
    expectColor(square, BarColors(desk.theme).surface, 'corner');
  });

  testWidgets('the bar is as clear as the system, and popups with it', (
    tester,
  ) async {
    const behind = Color(0xFFFF0000);
    final desk = Desk(
      first: environment(thickness: 48),
      theme: Look.dark.theme(opacity: 0.5),
    )..background = const ColoredBox(color: behind);
    await desk.show(tester);
    await tester.tapAt(const Offset(560, 24), buttons: 2);
    await settle(tester);
    final row = tester.getRect(find.text('Customize bar'));
    final at = [const Offset(560, 10), Offset(row.right + 8, row.top - 6)];
    final colors = BarColors(desk.theme);
    var [bar, popup] = await seen(tester, desk, at);
    expect(colors.bar.a, lessThan(1));
    expect(contrast(bar, colors.surface), greaterThan(1.05));
    expect(contrast(popup, colors.surface), greaterThan(1.05));
    // Solid only when somebody asks for it.
    desk.settings.setPluginOption(seeThroughOption.id, false);
    await settle(tester);
    [_, popup] = await seen(tester, desk, at);
    expectColor(popup, colors.surface, 'popup');
    // The bar with its own opacity does not follow the system.
    desk.settings
      ..setPluginOption(backgroundOption.id, 'own')
      ..setPluginOption(opacityOption.id, 100.0);
    await settle(tester);
    [bar, _] = await seen(tester, desk, at);
    expectColor(bar, colors.surface, 'own');
  });

  testWidgets('the graph of the memory comes with the second reading', (
    tester,
  ) async {
    final desk = Desk(
      options: layoutOf(
        const BarLayout(
          start: [
            BarEntry('usage', options: {'cpu': false, 'gpu': false}),
          ],
        ),
      ),
    );
    await desk.show(tester);
    await tester.pump(memoryLoad);
    final graph = find.descendant(
      of: module('usage'),
      matching: find.byType(Graph),
    );
    final before = tester.getSize(module('usage'));
    expect(find.textContaining('62%'), findsOneWidget);
    expect(graph, findsNothing);
    await tester.pump(memoryInterval);
    await tester.pump(memoryLoad);
    expect(tester.widget<Graph>(graph).history, hasLength(2));
    expect(tester.getSize(module('usage')), before);
  });

  testWidgets('no line between the bar and what is joined to it', (
    tester,
  ) async {
    for (final side in sides) {
      for (final scale in [1.0, 1.25, 1.5, 2.0]) {
        final desk = Desk(
          first: environment(side: side, thickness: 33, scale: scale),
        );
        await desk.show(tester);
        final color = BarColors(desk.theme).bar;
        final whole = desk.now.output.logicalRect.size * scale;
        // From inside of the bar to inside of the round corner.
        Future<void> check(double along, String reason) async {
          final edge = (33 * scale).floor();
          final points = [
            for (var i = edge - 1; i < edge + 4; i++)
              switch (side) {
                PanelEdge.top => Offset(along, i + 0.5),
                PanelEdge.bottom => Offset(along, whole.height - i - 0.5),
                PanelEdge.left => Offset(i + 0.5, along),
                _ => Offset(whole.width - i - 0.5, along),
              },
          ];
          final colors = await seen(tester, desk, points, scale: scale);
          for (final (i, seen) in colors.indexed) {
            expectColor(seen, color, '${side.name} $scale $reason ${i - 1}');
          }
        }

        await check(1.5, 'corner');
        final button = tester.getCenter(module('usage')) * scale;
        barPopup.open(
          BarPopup(
            kind: BarPopupKind.menu,
            monitorId: 1,
            side: side,
            anchor: tester.getRect(module('usage')),
            barEdge: switch (side) {
              PanelEdge.top || PanelEdge.left => 33,
              PanelEdge.bottom => desk.now.output.logicalRect.height - 33,
              _ => desk.now.output.logicalRect.width - 33,
            },
            fused: true,
            corner: 19,
            round: 19,
          ),
        );
        await settle(tester);
        await check(side.isHorizontal ? button.dx : button.dy, 'popup');
        barPopup.close();
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('every popup opens on each side, also with too much volume', (
    tester,
  ) async {
    for (final side in sides) {
      final desk = Desk(first: environment(side: side, thickness: 40));
      desk.container.read(desk.computer.volumeCell.notifier).set(1.3);
      desk.container.read(desk.computer.windowCell.notifier).set([window()]);
      await desk.show(tester);
      for (final kind in BarPopupKind.values) {
        barPopup.open(
          BarPopup(
            kind: kind,
            monitorId: 1,
            item: switch (kind) {
              BarPopupKind.options => 'usage',
              // Without its app such a popup closes at once.
              BarPopupKind.windows || BarPopupKind.app => 'editor',
              _ => null,
            },
          ),
        );
        await settle(tester);
        final reason = '${side.name} ${kind.name}';
        expect(tester.takeException(), isNull, reason: reason);
        expect(barPopup.popup?.kind, kind, reason: reason);
      }
      await tester.pumpWidget(const SizedBox());
      barPopup.close();
    }
  });
}
