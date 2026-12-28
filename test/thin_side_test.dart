// SPDX-License-Identifier: GPL-3.0-only
/// The text of an upright bar that is narrower than its words. SPEC 4.7.
library;

import 'package:licorice_flexbar/layout_model.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'bar_checks.dart';
import 'fakes.dart';

Finder inUsage(Finder what) =>
    find.descendant(of: module('usage'), matching: what);

/// The widest line of the item, inside of it.
void checkLines(WidgetTester tester, String id, double item) {
  for (final text in tester.renderObjectList<RenderParagraph>(
    find.descendant(of: module(id), matching: find.byType(RichText)),
  )) {
    expect(
      text.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(item + 0.01),
      reason: '$id cuts "${text.text.toPlainText()}"',
    );
  }
}

GpuLoad card(int number, double load) => GpuLoad(
  id: 'card $number',
  label: number == 0 ? 'GPU' : 'GPU $number',
  series: series(load, temperature: 48),
);

void main() {
  setUpAll(loadFonts);

  for (final thickness in [24.0, 28.0, 33.0, 40.0, 48.0]) {
    for (final textScale in [1.0, 1.3]) {
      testWidgets('Usage at $thickness px with text at $textScale', (
        tester,
      ) async {
        final item = thickness - (thickness < 36 ? 4 : 8);
        for (final name in [true, false]) {
          for (final cards in [1, 2]) {
            final desk = Desk(
              first: environment(side: PanelEdge.left, thickness: thickness),
              options: layoutOf(
                BarLayout.initial.withOption('usage', 'name', name),
              ),
            )..textScale = textScale;
            await desk.show(tester);
            final sizes = <Size>{};
            for (final load in [0.09, 0.94, 1.0, 0.09]) {
              desk.container
                  .read(desk.computer.cpuCell.notifier)
                  .set(series(load, temperature: 62));
              desk.container.read(desk.computer.gpuCell.notifier).set([
                for (var i = 0; i < cards; i++)
                  card(cards == 1 ? 0 : i + 1, load),
              ]);
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 200));
              final reason = '$load name $name cards $cards';
              sizes.add(tester.getSize(module('usage')));
              expect(sizes, hasLength(1), reason: reason);
              checkLines(tester, 'usage', item);
              checkBar(tester, desk);
              expect(tester.takeException(), isNull, reason: reason);
              expect(
                inUsage(find.byIcon(Icons.warning_amber_rounded)),
                load < 0.9 ? findsNothing : findsNWidgets(1 + cards),
                reason: reason,
              );
              // One look for all of the names.
              final words = inUsage(find.textContaining('PU')).evaluate();
              final icons = inUsage(find.byIcon(Icons.straighten_rounded))
                  .evaluate();
              if (!name) {
                expect(words, isEmpty);
                expect(icons, isEmpty);
              }
              if (words.isNotEmpty) expect(icons, isEmpty, reason: reason);
            }
            await tester.pumpWidget(const SizedBox());
          }
        }
      });
    }
  }

  testWidgets('a high load says which one, how much and that it is high', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final desk = Desk(first: environment(side: PanelEdge.left, thickness: 24));
    desk.container
        .read(desk.computer.cpuCell.notifier)
        .set(series(0.94, temperature: 62));
    await desk.show(tester);
    expect(
      find.bySemanticsLabel(RegExp('CPU: 94%, high load')),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('the number and the sign have their room on a level bar', (
    tester,
  ) async {
    for (final thickness in [24.0, 33.0, 48.0]) {
      final desk = Desk(first: environment(thickness: thickness));
      await desk.show(tester);
      final sizes = <Size>{};
      for (final load in [0.09, 0.94, 1.0]) {
        desk.container.read(desk.computer.cpuCell.notifier).set(series(load));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        // The temperature stays away in each of them.
        sizes.add(tester.getSize(module('usage')));
        checkBar(tester, desk);
      }
      expect(sizes, hasLength(1), reason: '$thickness');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  group('clock', () {
    BarLayout only(Set<String> parts) =>
        ['time', 'date', 'weekday', 'seconds'].fold(
          BarLayout.initial,
          (layout, part) =>
              layout.withOption('clock', part, parts.contains(part)),
        );
    Finder text(String text) =>
        find.descendant(of: module('clock'), matching: find.text(text));

    for (final thickness in [24.0, 28.0, 33.0, 40.0, 48.0]) {
      testWidgets('at $thickness px', (tester) async {
        final item = thickness - (thickness < 36 ? 4 : 8);
        for (final textScale in [1.0, 1.3]) {
          for (final parts in [
            {'time', 'date', 'weekday'},
            {'time', 'weekday'},
            {'date', 'weekday'},
            {'weekday'},
          ]) {
            final desk = Desk(
              first: environment(side: PanelEdge.right, thickness: thickness),
              options: layoutOf(only(parts)),
            )..textScale = textScale;
            await desk.show(tester);
            checkLines(tester, 'clock', item);
            checkBar(tester, desk);
            expect(tester.takeException(), isNull);
            if (parts.contains('time')) expect(text('14'), findsOneWidget);
            if (parts.contains('date')) expect(text('23'), findsOneWidget);
            // Never an item with nothing in it.
            if (parts.length == 1) expect(text('Wed'), findsOneWidget);
            if (thickness == 24 && textScale > 1 && parts.length > 1) {
              expect(text('Wed'), findsNothing, reason: '$textScale $parts');
            }
            if (thickness >= 40) expect(text('Wed'), findsOneWidget);
            await tester.pumpWidget(const SizedBox());
          }
        }
      });
    }
  });
}
