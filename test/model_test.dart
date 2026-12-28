// SPDX-License-Identifier: GPL-3.0-only
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:licorice_flexbar/colors.dart';
import 'package:licorice_flexbar/fit.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/modules/items.dart';
import 'package:licorice_flexbar/modules/workspaces.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/customize.dart';
import 'package:licorice_flexbar/space.dart';
import 'package:licorice_flexbar/state/meminfo.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/state/system_files.dart';
import 'package:licorice_flexbar/state/wallpaper_ink.dart';
import 'package:denial_flutter_sdk/panels.dart';
import 'package:denial_flutter_sdk/wallpaper.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

BarSpace space({
  double thickness = 40,
  PanelEdge side = PanelEdge.top,
  BarStyle style = BarStyle.floating,
  Corners items = systemCorners,
  Corners bar = systemCorners,
  double pixel = 1,
  double corners = 1,
}) {
  final theme = Look.dark.theme(corners: corners);
  return BarSpace(
    side: side,
    thickness: thickness,
    theme: theme,
    style: style,
    colors: BarColors(theme),
    separators: false,
    items: items,
    bar: bar,
    pixel: pixel,
    scale: 1,
    textScaler: TextScaler.noScaling,
  );
}

Corners shape(CornerShape shape, [double radius = 0]) =>
    (shape: shape, radius: radius);

void main() {
  group('layout', () {
    test('the first one has every module once', () {
      final ids = BarLayout.initial.entries.map((e) => e.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final id in ids) {
        expect(barModule(id), isNotNull, reason: id);
      }
      expect(barModule('weather'), isNull);
      expect(BarLayout.initial.entry('volume')!.enabled, isFalse);
      expect(BarLayout.initial.entry('position')!.enabled, isFalse);
      expect(BarLayout.initial.entry('apps')!.enabled, isFalse);
    });

    test('a saved layout reads back the same', () {
      final layout = BarLayout.initial
          .withEnabled('usage', false)
          .withOption('usage', 'cpu', false)
          .move('audio', BarZone.center, 0)
          .addSpacer(BarZone.start);
      expect(BarLayout.decode(layout.encode()), layout);
      expect(BarLayout.isCurrent(layout.encode()), isTrue);
      expect(layout.entry('usage')!.enabled, isFalse);
      expect(layout.center.first.id, 'audio');
      expect(layout.zoneOf('audio'), BarZone.center);
      expect(layout.start.last.id, startsWith(spacerPrefix));
    });

    test('text that is not a layout gives the default', () {
      final deep = '${'[' * 5000}${']' * 5000}';
      for (final text in [
        '',
        ' ',
        '{',
        'null',
        '3',
        '[]',
        '{}',
        '{"version":3,"start":[],"center":[],"end":[]}',
        '{"version":"1","start":[],"center":[],"end":[]}',
        '{"version":1,"start":3}',
        '{"version":1,"start":[${'"x",' * 40000}"x"]}',
        deep,
      ]) {
        expect(
          BarLayout.decode(text),
          BarLayout.initial,
          reason: text.substring(0, min(60, text.length)),
        );
        expect(BarLayout.isCurrent(text), isFalse);
      }
    });

    test('unknown modules and fields stay', () {
      final text = jsonEncode({
        'version': 2,
        'accent': 'later',
        'start': [
          {'id': 'weather', 'on': true, 'city': 'Berlin'},
          {'id': 'audio', 'on': false, 'graph': true},
        ],
        'center': <Object>[],
        'end': <Object>[],
      });
      final layout = BarLayout.decode(text).withEnabled('audio', true);
      final saved = jsonDecode(layout.encode()) as Map<String, Object?>;
      expect(saved['accent'], 'later');
      final start = saved['start']! as List<Object?>;
      expect(start[0], {'id': 'weather', 'on': true, 'city': 'Berlin'});
      expect(start[1], {'id': 'audio', 'on': true, 'graph': true});
    });

    test('a missing module is there and off, a double one is there once', () {
      final layout = BarLayout.decode(
        '{"version":2,"start":[{"id":"audio","on":true}],'
        '"center":[{"id":"audio","on":false}],"end":[]}',
      );
      expect(layout.entries.where((e) => e.id == 'audio').length, 1);
      expect(layout.entry('audio')!.enabled, isTrue);
      expect(layout.entry('clock')!.enabled, isFalse);
    });

    String first(List<(String, bool)> start, List<(String, bool)> end) =>
        jsonEncode({
          'version': 1,
          'start': [
            for (final (id, on) in start) {'id': id, 'on': on},
          ],
          'center': [
            {'id': 'clock', 'on': true},
          ],
          'end': [
            for (final (id, on) in end) {'id': id, 'on': on},
          ],
        });

    test('the meters of the first version become Usage', () {
      final layout = BarLayout.decode(
        first(
          [('workspaces', true), ('memory', false), ('cpu', true)],
          [('gpu', true), ('power', true)],
        ),
      );
      expect(layout.start.map((e) => e.id).take(2), ['workspaces', 'usage']);
      expect(layout.zoneOf('usage'), BarZone.start);
      final usage = layout.entry('usage')!;
      expect(usage.enabled, isTrue);
      expect(usage.options['order'], ['ram', 'cpu', 'gpu']);
      expect(
        [
          for (final part in const ['cpu', 'gpu', 'ram']) usage.shows(part),
        ],
        [true, true, false],
      );
      for (final old in ['cpu', 'gpu', 'memory']) {
        expect(layout.entry(old), isNull);
      }
      expect(BarLayout.decode(layout.encode()), layout);
    });

    test('meters that were all off stay off, and can come back', () {
      final layout = BarLayout.decode(
        first([], [('cpu', false), ('gpu', false), ('memory', false)]),
      );
      final usage = layout.entry('usage')!;
      expect(usage.enabled, isFalse);
      expect(usage.shows('cpu'), isTrue);
    });
  });

  group('fit', () {
    const sizes = [100.0, 90.0, 80.0, 60.0, 0.0];

    List<FitItem> items(Random random, int count) => [
      for (var i = 0; i < count; i++)
        FitItem(
          id: '$i',
          zone: BarZone.values[random.nextInt(3)],
          sizes: [
            for (var form = 0; form <= random.nextInt(fitStages); form++)
              12 + random.nextDouble() * 60,
          ]..sort((a, b) => b.compareTo(a)),
          leave: random.nextInt(9),
          joins: random.nextBool(),
        ),
    ];

    test('nothing overlaps or leaves the bar, on whole pixels', () {
      final random = Random(7);
      for (var round = 0; round < 4000; round++) {
        final pixel = [1.0, 1 / 1.25, 1 / 1.5, 0.5][random.nextInt(4)];
        final length = 150 + random.nextDouble() * 1800;
        final zonePad = random.nextInt(9).toDouble();
        final plan = fit(
          items(random, 1 + random.nextInt(14)),
          FitSpace(
            length: length,
            gap: 6,
            groupPad: 3,
            zonePad: zonePad,
            zoneGap: random.nextBool() ? 8 : null,
            pixel: pixel,
            moreSize: 30,
          ),
          previous: random.nextInt(8),
        );
        final sorted = plan.places.values.where((p) => p.size > 0).toList()
          ..sort((a, b) => a.offset.compareTo(b.offset));
        var end = 0.0;
        for (final place in sorted) {
          expect(place.offset, greaterThanOrEqualTo(end - 1e-6));
          final at = place.offset / pixel;
          expect(at, closeTo(at.roundToDouble(), 1e-4));
          end = place.offset + place.size;
        }
        expect(end, lessThanOrEqualTo(length + 1e-6));
      }
    });

    FitPlan three(double length, {int previous = 0}) => fit(
      [
        for (final (i, id) in ['a', 'b', 'c'].indexed)
          FitItem(id: id, zone: BarZone.start, sizes: sizes, leave: i),
      ],
      FitSpace(
        length: length,
        gap: 0,
        groupPad: 0,
        zonePad: 0,
        zoneGap: null,
        pixel: 1,
        moreSize: 20,
      ),
      previous: previous,
    );

    test('all items shrink a step before one goes to More', () {
      expect(three(300).stage, 0);
      expect(three(299).stage, 1);
      expect(three(239).stage, 3);
      expect(three(179).hidden, isNotEmpty);
      expect(three(179).places.keys, contains(moreId));
      expect(three(300).places.keys, isNot(contains(moreId)));
    });

    test('a bar that shrank waits for more room before it grows', () {
      final small = three(299);
      expect(three(301, previous: small.level).level, small.level);
      expect(three(300 + fitSpare, previous: small.level).level, 0);
    });
  });

  group('shapes', () {
    test('a round end leaves the corners of what is inside alone', () {
      // Every corner of the inner box is inside of the outer curve.
      for (final outer in [0.0, 6.0, 10.0, 14.0, 20.0, 28.0, 48.0]) {
        for (final inner in [0.0, 6.0, 10.0, 14.0, 28.0]) {
          for (var across = 1.0; across <= 20; across++) {
            for (final pixel in [1.0, 1 / 1.25, 1 / 1.5, 0.5]) {
              final room = BarSpace.endRoom(
                across,
                outer: outer,
                inner: inner,
                across: across,
                pixel: pixel,
              );
              expect(room, greaterThanOrEqualTo(across));
              expect(
                (room / pixel - (room / pixel).roundToDouble()).abs() < 1e-4 ||
                    room == across,
                isTrue,
              );
              final rest = outer - inner;
              if (rest <= 0) continue;
              final dx = max(0.0, rest - room), dy = max(0.0, rest - across);
              if (dx == 0 || dy == 0) continue;
              expect(
                sqrt(dx * dx + dy * dy),
                lessThanOrEqualTo(rest - min(across, 1) + 1e-6),
                reason: '$outer $inner $across',
              );
            }
          }
        }
      }
    });

    test('a pill bar with square items has the approved ends', () {
      final bar = space(
        thickness: 40 + 2 * BarSpace.marginOf(BarStyle.floating, 40),
        items: shape(CornerShape.square),
        bar: shape(CornerShape.pill),
      );
      expect(BarSpace.endRoom(4, outer: 20, across: 4), 12);
      expect(bar.end, greaterThan(bar.inset));
      expect(
        space(
          items: shape(CornerShape.pill),
          bar: shape(CornerShape.square),
        ).end,
        space().inset,
      );
    });

    test('the shape of the items does not change their size', () {
      for (final thickness in [24.0, 33.0, 48.0, 112.0]) {
        final first = space(thickness: thickness);
        for (final kind in CornerShape.ofItems) {
          final other = space(thickness: thickness, items: shape(kind, 28));
          expect(other.item, first.item);
          expect(other.itemStart, first.itemStart);
          expect(other.bodyRadius, first.bodyRadius, reason: 'independent');
          expect(other.itemRadius, lessThanOrEqualTo(other.item / 2));
        }
        for (final kind in CornerShape.ofBar) {
          final other = space(thickness: thickness, bar: shape(kind, 56));
          expect(other.item, first.item);
          expect(other.itemRadius, first.itemRadius, reason: 'independent');
          expect(other.bodyRadius, lessThanOrEqualTo(other.body / 2));
        }
      }
    });

    test('the curve of an attached bar is never larger than the bar', () {
      final theme = Look.dark.theme();
      for (final kind in CornerShape.ofBar) {
        for (final thickness in [24.0, 48.0, 112.0]) {
          final hug = BarSpace.hugOf(
            BarStyle.attached,
            shape(kind, 56),
            theme,
            thickness,
          );
          expect(hug, lessThanOrEqualTo(min(48, thickness)));
        }
      }
      expect(
        BarSpace.hugOf(BarStyle.attached, shape(CornerShape.square), theme, 40),
        0,
      );
      expect(
        BarSpace.hugOf(BarStyle.attached, shape(CornerShape.soft), theme, 40),
        10,
      );
      expect(
        BarSpace.hugOf(BarStyle.attached, shape(CornerShape.pill), theme, 40),
        40,
      );
    });

    test('desktops keep the measures of the six first looks', () {
      final theme = Look.dark.theme();
      double at(DesktopLook look, CornerShape kind, double size) =>
          cornerOf(look, shape(kind, 8), size, theme);
      expect(at(DesktopLook.outlined, CornerShape.circle, 24), 12);
      expect(at(DesktopLook.outlined, CornerShape.system, 24), 12);
      expect(at(DesktopLook.marks, CornerShape.pill, 8), 4);
      expect(at(DesktopLook.outlined, CornerShape.soft, 24), 6);
      expect(at(DesktopLook.marks, CornerShape.soft, 9), closeTo(2.52, 0.01));
      expect(at(DesktopLook.numbers, CornerShape.rounded, 24), 8);
      expect(at(DesktopLook.marks, CornerShape.rounded, 9), 3);
      expect(at(DesktopLook.numbers, CornerShape.square, 24), 0);
      expect(markOf(shape(CornerShape.pill)), 8);
      expect(markOf(shape(CornerShape.square)), 9);
    });
  });

  group('popup', () {
    const screen = Size(1920, 1080), size = Size(340, 300);
    const bars = {
      PanelEdge.top: Rect.fromLTWH(0, 0, 1920, 33),
      PanelEdge.bottom: Rect.fromLTWH(0, 1047, 1920, 33),
      PanelEdge.left: Rect.fromLTWH(0, 0, 33, 1080),
      PanelEdge.right: Rect.fromLTWH(1887, 0, 33, 1080),
    };
    double edge(PanelEdge side) => switch (side) {
      PanelEdge.bottom => 1047,
      PanelEdge.right => 1887,
      _ => 33,
    };
    Rect anchor(PanelEdge side, double at) => side.isHorizontal
        ? Rect.fromLTWH(at * 1890, bars[side]!.top, 30, 33)
        : Rect.fromLTWH(bars[side]!.left, at * 1050, 33, 30);

    test('it is beside the bar and inside the monitor', () {
      for (final MapEntry(key: side, value: bar) in bars.entries) {
        for (final at in [0.0, 0.03, 0.5, 0.97, 1.0]) {
          for (final fused in [true, false]) {
            for (final pixel in [1.0, 1 / 1.25, 1 / 1.5]) {
              final place = placePopup(
                side: side,
                anchor: anchor(side, at),
                barEdge: edge(side),
                fused: fused,
                size: size,
                screen: screen,
                pixel: pixel,
              );
              final popup = place.offset & size;
              expect(
                (Offset.zero & screen).inflate(1).intersect(popup),
                popup,
                reason: '$side $at',
              );
              expect(popup.deflate(1).overlaps(bar), isFalse);
              final gap = switch (side) {
                PanelEdge.bottom => bar.top - popup.bottom,
                PanelEdge.right => bar.left - popup.right,
                PanelEdge.left => popup.left - bar.right,
                _ => popup.top - bar.bottom,
              };
              expect(gap, closeTo(fused ? 0 : popupGap, pixel));
            }
          }
        }
      }
    });

    test('a fused one near the end goes to the edge or clears the curve', () {
      for (final side in bars.keys) {
        final extent = side.isHorizontal ? size.width : size.height;
        final room = side.isHorizontal ? screen.width : screen.height;
        for (final corner in [0.0, 10.0, 19.0, 48.0]) {
          for (var at = 0.0; at <= 1; at += 0.004) {
            final place = placePopup(
              side: side,
              anchor: anchor(side, at),
              barEdge: edge(side),
              fused: true,
              size: size,
              screen: screen,
              corner: corner,
            );
            final along = side.isHorizontal ? place.offset.dx : place.offset.dy;
            if (place.flushStart) {
              expect(along, 0);
            } else {
              expect(along - place.neck, greaterThanOrEqualTo(corner));
              expect(along, greaterThanOrEqualTo(max(19, corner + 8)));
            }
            if (place.flushEnd) {
              expect(along + extent, room);
            } else {
              expect(
                room - along - extent - place.neck,
                greaterThanOrEqualTo(corner),
              );
            }
          }
        }
      }
    });
  });

  group('readings', () {
    test('memory in use', () {
      expect(
        memoryUsed(
          'MemTotal:       32000 kB\nMemFree: 100 kB\n'
          'MemAvailable:   8000 kB\n',
        ),
        0.75,
      );
      expect(memoryUsed('MemTotal: 32000 kB\n'), isNull);
      expect(memoryUsed('MemTotal: 0 kB\nMemAvailable: 0 kB\n'), isNull);
      expect(memoryUsed(''), isNull);
    });

    test('network bytes of the cards that count', () {
      const text =
          'Inter-|   Receive     |  Transmit\n'
          ' face |bytes packets errs drop fifo frame compressed multicast|'
          'bytes packets\n'
          '    lo: 900 1 0 0 0 0 0 0 900 1 0 0 0 0 0 0\n'
          'wlan0: 1000 9 0 0 0 0 0 0 200 3 0 0 0 0 0 0\n'
          'enp5s0:50 9 0 0 0 0 0 0 7 3 0 0 0 0 0 0\n'
          'broken: 5\n';
      expect(netBytes(text, (name) => name != 'lo'), (down: 1050, up: 207));
      expect(netBytes('', (_) => true), (down: 0, up: 0));
    });

    test('the time a battery has left', () {
      expect(
        batteryTime(
          'POWER_SUPPLY_STATUS=Discharging\nPOWER_SUPPLY_ENERGY_NOW=30000000\n'
          'POWER_SUPPLY_ENERGY_FULL=50000000\nPOWER_SUPPLY_POWER_NOW=10000000',
        ),
        const Duration(hours: 3),
      );
      expect(
        batteryTime(
          'POWER_SUPPLY_STATUS=Charging\nPOWER_SUPPLY_CHARGE_NOW=3000\n'
          'POWER_SUPPLY_CHARGE_FULL=4000\nPOWER_SUPPLY_CURRENT_NOW=-2000',
        ),
        const Duration(minutes: 30),
      );
      expect(batteryTime('POWER_SUPPLY_STATUS=Full'), isNull);
      expect(batteryTime(''), isNull);
    });

    test('desktops that go away with windows', () {
      expect(desktopsLost([1, 5, 4, 5], 3), [4, 5]);
      expect(
        lostWarning([4, 5], 3),
        'Windows on desktops 4 and 5 will move to desktop 3.',
      );
      expect(
        lostWarning([5], 4),
        'Windows on desktop 5 will move to desktop 4.',
      );
    });
  });

  group('the text on a wallpaper', () {
    WallpaperStrip strip({
      Rect rect = const Rect.fromLTWH(0, 0, 100, 10),
      double darkness = 0,
    }) => (
      resource: const WallpaperResource.file('/invented.png'),
      alignment: Alignment.center,
      zoom: 1,
      darkness: darkness,
      screen: const Size(100, 50),
      strip: rect,
    );

    ByteData rows(int Function(int y) grey) {
      final data = ByteData(100 * 50 * 4);
      for (var y = 0; y < 50; y++) {
        for (var x = 0; x < 100; x++) {
          for (var c = 0; c < 3; c++) {
            data.setUint8((y * 100 + x) * 4 + c, grey(y));
          }
          data.setUint8((y * 100 + x) * 4 + 3, 255);
        }
      }
      return data;
    }

    test('only the part behind the bar counts', () {
      final data = rows((y) => y < 10 ? 255 : 0);
      const image = Size(100, 50);
      final top = stripLight(data, image, strip())!;
      expect(top.dark, closeTo(1, 0.001));
      final bottom = stripLight(
        data,
        image,
        strip(rect: const Rect.fromLTWH(0, 40, 100, 10)),
      )!;
      expect(bottom.light, 0);
      final darker = stripLight(data, image, strip(darkness: 0.5))!;
      expect(darker.light, lessThan(0.3));
    });

    test('it is dark on light, light on dark, with a line on both', () {
      expect(chooseInk((dark: 1, light: 1), BarInk.auto).light, isFalse);
      expect(chooseInk((dark: 1, light: 1), BarInk.auto).edge, isFalse);
      expect(chooseInk((dark: 0, light: 0), BarInk.auto).light, isTrue);
      expect(chooseInk((dark: 0, light: 0), BarInk.auto).edge, isFalse);
      expect(chooseInk((dark: 0, light: 1), BarInk.auto).light, isTrue);
      expect(chooseInk((dark: 0, light: 1), BarInk.auto).edge, isTrue);
      expect(chooseInk((dark: 1, light: 1), BarInk.light).edge, isTrue);
      expect(chooseInk((dark: 1, light: 1), BarInk.dark).edge, isFalse);
      expect(chooseInk(null, BarInk.auto).light, isTrue);
      expect(chooseInk(null, BarInk.auto).edge, isTrue);
      expect(chooseInk(null, BarInk.dark).light, isFalse);
    });
  });

  test('every color can be read in every theme', () {
    const accents = [
      Color(0xFF7C5CFF),
      Color(0xFFFFE08A),
      Color(0xFF101010),
      Color(0xFFFFFFFF),
      Color(0xFF00C853),
      Color(0xFFB3261E),
    ];
    for (final look in Look.values) {
      for (final accent in accents) {
        final theme = look.theme(accent: accent);
        final colors = BarColors(theme);
        final reason = '${look.name} $accent';
        final group = Color.alphaBlend(colors.block, colors.surface);
        final card = Color.alphaBlend(colors.card, colors.surface);
        for (final under in [colors.surface, group, card]) {
          for (final over in [
            colors.text,
            colors.dim,
            colors.ink,
            colors.error,
          ]) {
            expect(
              contrast(over, under),
              greaterThanOrEqualTo(4.5),
              reason: reason,
            );
          }
          // The desktop in use, the chosen segment and the chosen side.
          expect(
            contrast(colors.mark, under),
            greaterThanOrEqualTo(3),
            reason: reason,
          );
        }
        expect(
          contrast(colors.onMark, colors.mark),
          greaterThanOrEqualTo(4.5),
          reason: reason,
        );
      }
    }
  });
}
