// SPDX-License-Identifier: GPL-3.0-only
import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/fit.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

const sides = [
  PanelEdge.top,
  PanelEdge.bottom,
  PanelEdge.left,
  PanelEdge.right,
];
const thicknesses = [24.0, 33.0, 48.0, 112.0];

Finder desktop(int number) => find.descendant(
  of: module('workspaces'),
  matching: find.byKey(ValueKey(number)),
);

/// Every shown module is inside the bar, beside the others, and draws nothing
/// larger than its box.
void checkBar(WidgetTester tester, Desk desk, {bool textFits = true}) {
  final bounds = barBounds(desk.now)!;
  final horizontal = desk.now.settings.layout.systemBarSide!.isHorizontal;
  final rects = <Rect>[];
  for (final id in shownModules()) {
    final rect = tester.getRect(module(id));
    expect(bounds.expandToInclude(rect), bounds, reason: '$id leaves the bar');
    expect(
      horizontal ? rect.height : rect.width,
      closeTo(desk.now.settings.layout.systemBarThickness, 1e-6),
    );
    for (final other in rects) {
      // Two neighbors that share a background touch, and a fraction of a
      // pixel cannot be written exactly.
      final both = other.intersect(rect);
      expect(
        both.width > 1e-6 && both.height > 1e-6,
        isFalse,
        reason: '$id overlaps by $both in ${bounds.size}',
      );
    }
    rects.add(rect);
    if (!textFits) continue;
    // Smaller than drawn means that the size of the form is wrong.
    for (final box in tester.renderObjectList<RenderFittedBox>(
      find.descendant(of: module(id), matching: find.byType(FittedBox)),
    )) {
      final child = box.child!;
      if (child.size.isEmpty) continue;
      final seen =
          child.localToGlobal(child.size.bottomRight(Offset.zero)) -
          child.localToGlobal(Offset.zero);
      expect(
        seen.dx / child.size.width,
        closeTo(1, 0.001),
        reason: '$id ${child.size} in ${box.size}',
      );
    }
    if (const {'player', 'title', 'position'}.contains(id)) continue;
    for (final text in tester.renderObjectList<RenderParagraph>(
      find.descendant(of: module(id), matching: find.byType(RichText)),
    )) {
      expect(text.didExceedMaxLines, isFalse, reason: '$id cuts ${text.text}');
      expect(
        text.getMaxIntrinsicWidth(double.infinity),
        lessThanOrEqualTo(text.size.width + 0.5),
        reason: '$id cuts "${text.text.toPlainText()}"',
      );
    }
  }
}

Set<String> enabled(BarLayout layout) => {
  for (final entry in layout.entries)
    if (entry.enabled) entry.id,
};

/// What has nothing to show in a test, or not on an upright bar.
Set<String> expected(BarLayout layout, PanelEdge side) =>
    {...enabled(layout)}
      ..removeAll(side.isHorizontal ? const {} : const {'title'});

/// The tests of a bar on [side]. The sides are in files of their own, so that
/// they can run at the same time.
void testSide(PanelEdge side) {
  for (final thickness in thicknesses) {
    testWidgets('${side.name} $thickness px at four scales', (tester) async {
      for (final scale in [1.0, 1.25, 1.5, 2.0]) {
        final desk = Desk(
          first: environment(
            side: side,
            thickness: thickness,
            scale: scale,
            // The items of the thickest bar are larger, and in 1920 px the
            // title leaves, as it is the first to do so.
            size: thickness > 100 ? const Size(2560, 1440) : monitor,
          ),
        );
        desk.container.read(desk.computer.windowCell.notifier).set([window()]);
        await desk.show(tester);
        await tester.pump(memoryLoad);
        expect(shownModules(), expected(desk.layout, side));
        checkBar(tester, desk);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('${side.name} $thickness px with too little room', (
      tester,
    ) async {
      var last = 99;
      for (final length in [2400.0, 1200.0, 800.0, 500.0, 320.0, 160.0]) {
        final size = side.isHorizontal
            ? Size(length, 1080)
            : Size(1920, length);
        for (final style in BarStyle.values) {
          final desk = Desk(
            first: environment(side: side, thickness: thickness, size: size),
            options: {...layoutOf(fullLayout), styleOption.id: style.name},
          );
          desk.container.read(desk.computer.windowCell.notifier).set([
            window(),
          ]);
          await desk.show(tester);
          final shown = shownModules();
          if (style == BarStyle.attached) {
            expect(shown.length, lessThanOrEqualTo(last));
            last = shown.length;
          }
          // What has no room is behind one button, and nothing is lost.
          final hidden = barHidden.of(1).toSet();
          expect(
            module(moreId).evaluate().isNotEmpty,
            hidden.isNotEmpty,
            reason: '${style.name} $length',
          );
          expect(shown.intersection(hidden), isEmpty);
          checkBar(tester, desk);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        }
      }
      expect(last, lessThan(BarLayout.initial.entries.length));
    });
  }

  testWidgets('${side.name} with larger text of the user', (tester) async {
    for (final thickness in thicknesses) {
      final desk = Desk(
        first: environment(side: side, thickness: thickness),
      )..textScale = 1.6;
      await desk.show(tester);
      checkBar(tester, desk, textFits: false);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('${side.name} with every mix of shapes', (tester) async {
    final desk = Desk(first: environment(side: side));
    desk.container.read(desk.computer.windowCell.notifier).set([window()]);
    const mixes = [
      (CornerShape.pill, CornerShape.square, 'system', 'numbers'),
      (CornerShape.square, CornerShape.pill, 'square', 'outlined'),
      (CornerShape.pill, CornerShape.square, 'circle', 'marks'),
      (CornerShape.rounded, CornerShape.rounded, 'pill', 'outlined'),
      (CornerShape.soft, CornerShape.soft, 'soft', 'apps'),
    ];
    for (final scale in [1.0, 1.25, 1.5, 2.0]) {
      for (final thickness in [24.0, 112.0]) {
        await desk.change(
          tester,
          environment(
            side: side,
            thickness: thickness,
            scale: scale,
            size: thickness > 100 ? const Size(2560, 1440) : monitor,
          ),
        );
        await desk.show(tester);
        for (final style in BarStyle.values) {
          for (final (bar, item, desktop, look) in mixes) {
            desk.settings
              ..setPluginOption(styleOption.id, style.name)
              ..setPluginOption(barShapeOption.id, bar.name)
              ..setPluginOption(barRadiusOption.id, 56.0)
              ..setPluginOption(itemShapeOption.id, item.name)
              ..setPluginOption(itemRadiusOption.id, 28.0)
              ..setPluginOption(
                layoutOption.id,
                BarLayout.initial
                    .withOption('workspaces', 'shape', desktop)
                    .withOption('workspaces', 'look', look)
                    .encode(),
              );
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 250));
            expect(
              shownModules(),
              expected(desk.layout, side),
              reason: '$scale $thickness $style $bar $item',
            );
            checkBar(tester, desk);
            expect(tester.takeException(), isNull);
          }
        }
      }
    }
  });
}

const memoryLoad = Duration(milliseconds: 10);
