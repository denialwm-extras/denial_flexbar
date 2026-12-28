// SPDX-License-Identifier: GPL-3.0-only
/// The place and the size of Customize bar and of what is on it.
/// SPEC 4.7, 6 and 18.6.
library;

import 'dart:ui' as ui;

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/customize.dart';
import 'package:licorice_flexbar/popups/options_card.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bar_checks.dart';
import 'fakes.dart';
import 'hands.dart';

final panel = find.byType(CustomizePanel);

/// The cards of each row have one height.
void checkCards(WidgetTester tester, String reason) {
  final rows = find.byWidgetPredicate((w) => w is PopupChoice);
  expect(rows, findsWidgets);
  for (final row in rows.evaluate()) {
    final heights = {
      for (final card
          in find
              .descendant(
                of: find.byElementPredicate((e) => e == row),
                matching: find.byType(Press),
              )
              .evaluate())
        card.size!.height,
    };
    expect(heights, hasLength(1), reason: '$reason: $heights');
  }
}

Future<Desk> opened(
  WidgetTester tester, {
  ShellSurfaceEnvironment? first,
  Map<String, Object> options = const {},
}) async {
  final desk = Desk(first: first, options: options);
  await desk.show(tester);
  openSettings(desk);
  await settle(tester);
  return desk;
}

Future<void> close(WidgetTester tester) async {
  barPopup.close();
  await settle(tester);
  await tester.pumpWidget(const SizedBox());
}

/// What each style is called, in the choice of them.
Finder styleName(BarStyle style) => find.descendant(
  of: find.byWidgetPredicate((w) => w is PopupChoice<BarStyle>).first,
  matching: find.text(style.label),
);

void main() {
  setUpAll(loadFonts);

  testWidgets('no name of a style is broken in two', (tester) async {
    final desk = await opened(tester);
    for (final scale in [1.0, 1.5]) {
      desk.textScale = scale;
      await desk.wear(tester, desk.theme);
      await settle(tester);
      for (final style in BarStyle.values) {
        final text = tester.renderObject<RenderParagraph>(styleName(style));
        final letters = TextSelection(
          baseOffset: 0,
          extentOffset: style.label.length,
        );
        expect(
          text.getBoxesForSelection(letters),
          hasLength(1),
          reason: '${style.label} with text of $scale',
        );
      }
    }
    expect(tester.takeException(), isNull);
  });

  // The last two are the monitors that this was made for.
  for (final (size, scale) in const [
    (Size(1280, 860), 1.0),
    (Size(2293, 960), 1.5),
    (Size(1707, 1067), 1.5),
  ]) {
    testWidgets('in the middle and beside the bar at ${size.width}', (
      tester,
    ) async {
      for (final side in sides) {
        for (final thickness in [24.0, 40.0, 112.0]) {
          final desk = await opened(
            tester,
            first: environment(
              side: side,
              thickness: thickness,
              size: size,
              scale: scale,
            ),
          );
          final at = tester.getRect(panel), bar = barBounds(desk.now)!;
          final reason = '${side.name} $thickness: $at, bar $bar';
          final flat = side.isHorizontal;
          expect(
            at.height,
            closeTo(
              [
                800.0,
                size.height - 32,
                if (flat) size.height - 2 * (thickness + 8),
              ].reduce((a, b) => a < b ? a : b),
              1,
            ),
            reason: reason,
          );
          expect(
            at.width,
            closeTo(
              [
                1000.0,
                size.width - 32,
                if (!flat) size.width - 2 * (thickness + 8),
              ].reduce((a, b) => a < b ? a : b),
              1,
            ),
            reason: reason,
          );
          expect(at.center.dx, closeTo(size.width / 2, 1), reason: reason);
          expect(at.center.dy, closeTo(size.height / 2, 1), reason: reason);
          expect(at.inflate(7).overlaps(bar), isFalse, reason: reason);
          expect(tester.takeException(), isNull, reason: reason);
          await close(tester);
        }
      }
    });
  }

  testWidgets('it makes room when the bar changes under it', (tester) async {
    final desk = await opened(
      tester,
      first: environment(thickness: 24, size: const Size(1040, 860)),
    );
    for (final (side, thickness) in [
      (PanelEdge.top, 112.0),
      (PanelEdge.left, 112.0),
      (PanelEdge.bottom, 40.0),
    ]) {
      await desk.change(
        tester,
        environment(
          side: side,
          thickness: thickness,
          size: const Size(1040, 860),
        ),
      );
      await settle(tester);
      final at = tester.getRect(panel), bar = barBounds(desk.now)!;
      expect(at.inflate(7).overlaps(bar), isFalse, reason: '$side $at $bar');
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('what is out of sight has a bar and a soft edge', (tester) async {
    final desk = await opened(
      tester,
      first: environment(size: const Size(1280, 860)),
    );
    // Long after the last move.
    await tester.pump(const Duration(seconds: 5));
    final scroll = find.byType(RawScrollbar).first;
    final view = tester.getRect(scroll);
    final colors = PopupLook.of(tester.element(panel)).colors;
    late final ui.Image image;
    late final ByteData data;
    await tester.runAsync(() async {
      image =
          await (desk.repaint.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage();
      data = (await image.toByteData())!;
    });
    addTearDown(image.dispose);
    double off(double x, double y, Color color) {
      final i = (y.floor() * image.width + x.floor()) * 4;
      return [
        (data.getUint8(i) - color.r * 255).abs(),
        (data.getUint8(i + 1) - color.g * 255).abs(),
        (data.getUint8(i + 2) - color.b * 255).abs(),
      ].reduce((a, b) => a > b ? a : b);
    }

    // Content ends 10 px before the edge; the bar starts 4 px after it.
    expect(off(view.right - 4.5, view.top + 40, colors.dim), lessThan(3));
    expect(off(view.right - 8, view.top + 40, colors.surface), lessThan(3));
    for (var x = view.left + 24; x < view.right - 10; x++) {
      expect(off(x, view.bottom - 1, colors.surface), lessThan(16));
    }
  });

  testWidgets('the keyboard never stops under the soft edge', (tester) async {
    await opened(tester, first: environment(size: const Size(1280, 860)));
    final scroll = find.descendant(
      of: find.byType(RawScrollbar).first,
      matching: find.byType(SingleChildScrollView),
    );
    final view = tester.getRect(scroll);
    final position = tester
        .widget<SingleChildScrollView>(scroll)
        .controller!
        .position;
    var inside = 0;
    for (var i = 0; i < 70; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await settle(tester);
      final at = FocusManager.instance.primaryFocus!.context!;
      if (Scrollable.maybeOf(at)?.position != position) continue;
      inside++;
      final box = at.findRenderObject()! as RenderBox;
      final end = box.localToGlobal(Offset(0, box.size.height)).dy;
      expect(
        end,
        lessThanOrEqualTo(
          view.bottom - position.extentAfter.clamp(0, 24) + .01,
        ),
        reason: 'stop $i',
      );
    }
    expect(inside, greaterThan(10));
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('a chosen card is as high as the ones beside it', (tester) async {
    for (final style in BarStyle.values) {
      final desk = await opened(
        tester,
        options: {styleOption.id: style.name, itemShapeOption.id: 'soft'},
      );
      for (final part in ['Bar shape', 'Item shape', 'Desktop shape']) {
        await tester.ensureVisible(find.text(part));
        await tester.tap(find.text(part));
        await settle(tester);
        checkCards(tester, '${style.name} $part');
      }
      // The line of the keyboard moves nothing either.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await settle(tester);
      checkCards(tester, '${style.name} with the keyboard');
      expect(desk.settings.state, isNotNull);
      await close(tester);
    }
  });

  testWidgets('the options of the desktops say Show once', (tester) async {
    final desk = Desk();
    await desk.show(tester);
    barPopup.open(
      BarPopup(
        kind: BarPopupKind.options,
        monitorId: 1,
        item: 'workspaces',
        side: PanelEdge.top,
        anchor: tester.getRect(module('workspaces')),
        barEdge: 33,
      ),
    );
    await settle(tester);
    final card = find.byType(OptionsCard);
    expect(card, findsOneWidget);
    expect(find.text('Show'), findsOneWidget);
    expect(find.text('Look'), findsNothing);
    expect(
      tester.getTopLeft(find.text('Show')).dy,
      lessThan(tester.getTopLeft(find.text('Numbers')).dy),
    );
    expect(find.text('Hide empty desktops'), findsOneWidget);
    checkCards(tester, 'desktops');
  });

  testWidgets('the sample has only items that are there', (tester) async {
    await opened(tester);
    await tester.ensureVisible(find.text('Bar shape'));
    await tester.tap(find.text('Bar shape'));
    await settle(tester);
    expect(find.byIcon(Icons.system_update_alt_rounded), findsNothing);
    expect(find.text('10:30'), findsOneWidget);
  });

  testWidgets('the sign of a full battery is there only with 1 px of room at '
      'both sides', (tester) async {
    final seen = <bool>{};
    for (var thickness = 24.0; thickness <= 72; thickness++) {
      final desk = Desk(
        first: environment(side: PanelEdge.left, thickness: thickness),
        options: layoutOf(BarLayout.initial),
      );
      await desk.show(tester);
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.descendant(
            of: module('battery'),
            matching: find.textContaining('100'),
          ),
          matching: find.byType(RichText),
        ),
      );
      final item = thickness - (thickness < 36 ? 4 : 8);
      final painter = TextPainter(
        text: TextSpan(text: '100%', style: (text.text as TextSpan).style),
        textDirection: TextDirection.ltr,
      )..layout();
      final sign = text.text.toPlainText() == '100%';
      expect(
        sign,
        painter.width.ceil() <= (item > 56 ? 56 : item) - 2,
        reason: '$thickness px, ${painter.width} in $item',
      );
      painter.dispose();
      seen.add(sign);
      await tester.pumpWidget(const SizedBox());
    }
    expect(seen, {true, false});
  });
}
