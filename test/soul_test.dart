// SPDX-License-Identifier: GPL-3.0-only
/// The stage of the Media panel: its sound, its ropes, its colors and its cover.
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:licorice_flexbar/colors.dart';
import 'package:licorice_flexbar/cover_look.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/panel_model.dart';
import 'package:licorice_flexbar/pictures.dart';
import 'package:licorice_flexbar/popups/branding.dart';
import 'package:licorice_flexbar/popups/cover_view.dart';
import 'package:licorice_flexbar/popups/media_block.dart';
import 'package:licorice_flexbar/popups/panel_card.dart';
import 'package:licorice_flexbar/popups/parts.dart';
import 'package:licorice_flexbar/popups/ropes.dart';
import 'package:licorice_flexbar/smooth.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/state/sound_levels.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'hands.dart';

/// A program that hears nothing until it is stopped.
class _Sound implements Process {
  final _out = StreamController<List<int>>();
  bool killed = false;
  @override
  Stream<List<int>> get stdout => _out.stream;
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  IOSink get stdin => IOSink(StreamController<List<int>>()..stream.drain());
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    unawaited(_out.close());
    return killed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected ${invocation.memberName}');
}

Desk _desk([ShellThemeData? theme]) => Desk(
  theme: theme,
  first: environment(size: const Size(1920, 1080), thickness: 40),
  options: layoutOf(BarLayout.initial.withEnabled('panel', true)),
);

Future<void> _open(WidgetTester tester) async {
  await tester.tap(module('panel'));
  await settle(tester);
}

Future<void> _play(WidgetTester tester, Desk desk, MprisPlaybackState media) {
  desk.container
      .read(desk.computer.mediaCell.notifier)
      .set(AsyncValue.data(media));
  return settle(tester);
}

Future<void> _silence(WidgetTester tester, Desk desk) {
  desk.container
      .read(desk.computer.mediaCell.notifier)
      .set(const AsyncValue.loading());
  return settle(tester);
}

/// The circle of the note without music.
Finder _note() => find
    .ancestor(
      of: find.byIcon(Icons.music_note_rounded),
      matching: find.byType(DecoratedBox),
    )
    .first;

Finder _arrow(String label) =>
    find.byWidgetPredicate((w) => w is Press && w.label == label);

typedef _Paint = (int r, int g, int b) Function(int x, int y);

/// A square picture, or a wide one.
Uint8List _pixels(_Paint paint, {int width = 96, int height = 96}) {
  final out = Uint8List(4 * width * height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final (r, g, b) = paint(x, y);
      final at = 4 * (y * width + x);
      out.setAll(at, [r, g, b, 255]);
    }
  }
  return out;
}

Future<Uint8List> _png(_Paint paint) async {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    _pixels(paint),
    96,
    96,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  final image = await done.future;
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}

(int, int, int) _red(int x, int y) => (200, 60, 40);
(int, int, int) _blue(int x, int y) => (30, 90, 200);

/// The pictures of the cover that are on screen.
List<ui.Image> _shown(WidgetTester tester) => [
  for (final paint in tester.widgetList<CustomPaint>(_face))
    ?(paint.painter! as FacePainter).now,
];

final _face = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is FacePainter,
);

final _anyRopes = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is RopesPainter,
);

/// The painter of the ropes.
RopesPainter _ropes(WidgetTester tester) =>
    tester.widget<CustomPaint>(_anyRopes).painter! as RopesPainter;

/// One window of loud sound.
void _loud(SoundLevels sound) => sound
  ..quiet = false
  ..bands = Float32List.fromList(List.filled(soundBands, 1))
  ..changed();

/// Lets real time go by for the pictures, until [done].
Future<void> _until(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 1));
  }
  expect(done(), isTrue);
}

void main() {
  group('the sound', () {
    Uint8List tone(double hertz, {double size = 0.5}) {
      final samples = Int16List(24000 ~/ 2);
      for (var i = 0; i < samples.length; i++) {
        samples[i] = (sin(2 * pi * hertz * i / 24000) * size * 32767).round();
      }
      return samples.buffer.asUint8List();
    }

    BandAnalysis hear(Uint8List bytes) {
      final analysis = BandAnalysis()..add(bytes);
      for (var i = 0; i < 20; i++) {
        analysis.measure();
      }
      return analysis;
    }

    test('a note moves its own band most', () {
      var last = -1;
      for (final hertz in [100.0, 440.0, 2000.0, 9000.0]) {
        final levels = hear(tone(hertz)).levels;
        final top = levels.indexOf(levels.reduce(max));
        final expected = (log(hertz / 60) / log(200) * soundBands).floor();
        expect((top - expected).abs(), lessThanOrEqualTo(1), reason: '$hertz');
        expect(top, greaterThan(last));
        last = top;
        expect(levels.every((v) => v >= 0 && v <= 1), isTrue);
      }
    });

    test('silence is still, and a sample may come in two pieces', () {
      expect(hear(Uint8List(4096)).levels.every((v) => v == 0), isTrue);
      final whole = tone(440), parts = BandAnalysis();
      for (var at = 0; at < whole.length; at += 333) {
        parts.add(whole.sublist(at, min(at + 333, whole.length)));
      }
      for (var i = 0; i < 20; i++) {
        parts.measure();
      }
      expect(parts.levels, hear(whole).levels);
    });
  });

  group('the capture', () {
    testWidgets('runs only while open, playing and turned on', (tester) async {
      final running = <_Sound>[];
      final desk = _desk()
        ..sound = () async {
          running.add(_Sound());
          return running.last;
        };
      await desk.show(tester);
      await settle(tester);
      expect(running, isEmpty);
      await _open(tester);
      expect(running, hasLength(1));
      expect(running.last.killed, isFalse);
      await _play(tester, desk, track(playing: false));
      expect(running.last.killed, isTrue);
      await _play(tester, desk, track());
      expect(running, hasLength(2));
      desk.settings.setPluginOption(movingRopesOption.id, false);
      await settle(tester);
      expect(running.last.killed, isTrue);
      desk.settings.setPluginOption(movingRopesOption.id, true);
      await settle(tester);
      expect(running, hasLength(3));
      barPopup.close();
      await settle(tester);
      expect(running.last.killed, isTrue);
      await tester.pump(const Duration(minutes: 1));
      expect(running, hasLength(3));
    });

    testWidgets('does not start while power is saved', (tester) async {
      var starts = 0;
      final desk = _desk()
        ..savesPower = true
        ..sound = () async {
          starts++;
          return _Sound();
        };
      await desk.show(tester);
      await _open(tester);
      expect(starts, 0);
    });
  });

  group('the block', () {
    /// The frames that something asked for in [time].
    Future<int> frames(WidgetTester tester, Duration time) async {
      var frames = 0;
      for (var at = Duration.zero; at < time; at += _step) {
        await tester.binding.delayed(_step);
        if (!tester.binding.hasScheduledFrame) continue;
        frames++;
        await tester.pump();
      }
      return frames;
    }

    /// A desk that counts its captures. The bar has nothing else that moves.
    (Desk, List<_Sound>) listening() {
      final running = <_Sound>[];
      return (
        Desk(options: layoutOf(emptyLayout.withEnabled('panel', true)))
          ..sound = () async {
            running.add(_Sound());
            return running.last;
          },
        running,
      );
    }

    /// How often the ropes and the time are drawn in [time].
    Future<(int, int)> pictures(
      WidgetTester tester,
      Duration time, [
      RopeMotion? motion,
    ]) async {
      final moving = motion ?? _ropes(tester).moving;
      var ropes = 0, clock = 0;
      void rope() => ropes++;
      void tick() => clock++;
      moving
        ..addListener(rope)
        ..clock.addListener(tick);
      await tester.pump(time);
      moving
        ..removeListener(rope)
        ..clock.removeListener(tick);
      return (ropes, clock);
    }

    const ten = Duration(seconds: 10);

    testWidgets('Moving ropes is on at the start, and off stops everything', (
      tester,
    ) async {
      expect(movingRopesOption.initial, isTrue);
      final (desk, running) = listening();
      await desk.show(tester);
      expect(movingRopesOption.read(desk.settings.state), isTrue);
      await _open(tester);
      final moving = _ropes(tester).moving;
      expect(moving.running, isTrue);
      expect(running.single.killed, isFalse);
      _loud(desk.container.read(soundLevelsProvider));
      var (ropes, clock) = await pictures(tester, ten);
      expect(ropes, inInclusiveRange(297, 304));
      expect(clock, inInclusiveRange(9, 10));

      desk.settings.setPluginOption(movingRopesOption.id, false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(running.single.killed, isTrue);
      expect(_anyRopes, findsNothing);
      (ropes, clock) = await pictures(tester, ten, moving);
      expect(ropes, 0);
      expect(clock, inInclusiveRange(9, 10));
      // Paused, not even the time has a timer.
      await _play(tester, desk, track(playing: false));
      expect(moving.running, isFalse);
      expect(await frames(tester, ten), 0);
      expect(running, hasLength(1));

      desk.settings.setPluginOption(movingRopesOption.id, true);
      await settle(tester);
      expect(_ropes(tester).moving, same(moving));
      expect(moving.running, isTrue);
      expect(running, hasLength(1));
    });

    for (final music in [true, false]) {
      testWidgets('off takes the ropes away and the '
          '${music ? 'cover' : 'note'} grows in its place', (tester) async {
        final (desk, _) = listening();
        await desk.show(tester);
        if (!music) await _silence(tester, desk);
        await _open(tester);
        final cover = music ? _face : _note();
        // What does not move: the panel, its parts and the words.
        List<Rect> places() => [
          for (final part in [
            find.byType(PanelCard),
            find.byType(MediaBlock),
            find.byType(ExtrasBlock),
            find.text(music ? 'Test player' : 'Nothing playing'),
          ])
            tester.getRect(part),
        ];

        final before = places(), at = tester.getRect(cover);
        expect(at.size, Size.square(music ? 196 : 132));
        expect(tester.getSize(_anyRopes), Size.square(music ? 300 : 216));
        expect(tester.getCenter(_anyRopes), at.center);

        desk.settings.setPluginOption(movingRopesOption.id, false);
        await tester.pump();
        await tester.pump();
        // They go at once, and the cover takes 240 ms.
        expect(_anyRopes, findsNothing);
        await tester.pump(const Duration(milliseconds: 60));
        final middle = tester.getSize(cover).width;
        expect(middle, greaterThan(at.width));
        expect(middle, lessThan(music ? 252 : 168));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.getSize(cover), Size.square(music ? 252 : 168));
        expect(tester.getCenter(cover), at.center);
        expect(places(), before);

        desk.settings.setPluginOption(movingRopesOption.id, true);
        await settle(tester);
        expect(_anyRopes, findsOneWidget);
        expect(tester.getRect(cover), at);
        expect(places(), before);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('they swing slowly without music, and hear nothing', (
      tester,
    ) async {
      final (desk, running) = listening();
      await desk.show(tester);
      await _open(tester);
      final painter = _ropes(tester), moving = painter.moving;
      final sound = desk.container.read(soundLevelsProvider);
      _loud(sound);
      await tester.pump(const Duration(seconds: 1));
      expect(moving.pull, everyElement(greaterThan(.95)));
      sound
        ..quiet = true
        ..changed();
      await tester.pump(const Duration(seconds: 1));
      expect(moving.pull, everyElement(closeTo(.2, .05)));
      expect(running.single.killed, isFalse);
      final (quiet, _) = await pictures(tester, ten);
      expect(quiet, inInclusiveRange(148, 153));
      await _play(tester, desk, track(playing: false));
      expect(running.single.killed, isTrue);
      final (paused, clock) = await pictures(tester, ten);
      expect(paused, inInclusiveRange(148, 153));
      expect(clock, 0);
      expect(_ropes(tester), same(painter));
      desk.container
          .read(desk.computer.mediaCell.notifier)
          .set(const AsyncValue.loading());
      await settle(tester);
      final (nothing, _) = await pictures(tester, ten);
      expect(nothing, inInclusiveRange(148, 153));
      expect(running, hasLength(1));
    });

    test('the painter draws again only for other colors or measures', () {
      final moving = RopeMotion();
      RopesPainter painter({double cover = 196, Color color = Colors.red}) =>
          RopesPainter(
            moving: moving,
            cover: cover,
            colors: [color, color, color],
            pixel: 1,
          );
      expect(painter().shouldRepaint(painter()), isFalse);
      expect(painter().shouldRepaint(painter(cover: 132)), isTrue);
      expect(painter().shouldRepaint(painter(color: Colors.blue)), isTrue);
      moving.dispose();
    });

    testWidgets('they go on with the month and with the menu open', (
      tester,
    ) async {
      final (desk, running) = listening();
      await desk.show(tester);
      await _open(tester);
      final moving = _ropes(tester).moving, at = tester.getRect(_face);
      await tester.tap(_arrow('Show the month'));
      await settle(tester);
      for (final menu in [false, true]) {
        if (menu) {
          await tester.tap(
            find.byType(MediaBlock),
            buttons: kSecondaryMouseButton,
          );
          await settle(tester);
          expect(find.widgetWithText(PopupRow, 'Shuffle'), findsOneWidget);
        } else {
          expect(find.text('December 2026'), findsOneWidget);
        }
        expect(_ropes(tester).moving, same(moving));
        _loud(desk.container.read(soundLevelsProvider));
        final (ropes, _) = await pictures(tester, ten);
        expect(ropes, inInclusiveRange(297, 304));
        expect(running.single.killed, isFalse);
        expect(tester.getRect(_face), at);
      }
    });

    testWidgets('no sound, no timer and no picture when the panel is closed', (
      tester,
    ) async {
      final (desk, running) = listening();
      await desk.show(tester);
      await _open(tester);
      _loud(desk.container.read(soundLevelsProvider));
      await tester.pump(const Duration(milliseconds: 100));
      final moving = _ropes(tester).moving;
      expect(moving.running, isTrue);
      barPopup.close();
      await settle(tester);
      expect(moving.running, isFalse);
      expect(running.single.killed, isTrue);
      expect(await frames(tester, ten), 0);
      expect(running, hasLength(1));
    });

    for (final (name, less) in [
      ('with reduced motion', false),
      ('while power is saved', true),
    ]) {
      testWidgets('$name it is as without ropes', (tester) async {
        if (!less) {
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final (desk, running) = listening();
        desk.savesPower = less;
        await desk.show(tester);
        await _open(tester);
        expect(movingRopesOption.read(desk.settings.state), isTrue);
        expect(_anyRopes, findsNothing);
        expect(tester.getSize(_face), const Size.square(252));
        // Only the time of the song moves, once in a second.
        expect(await frames(tester, ten), lessThanOrEqualTo(11));
        await _play(tester, desk, track(playing: false));
        expect(await frames(tester, ten), 0);
        await _silence(tester, desk);
        expect(_anyRopes, findsNothing);
        expect(tester.getSize(_note()), const Size.square(168));
        expect(await frames(tester, ten), 0);
        expect(running, isEmpty);
      });
    }

    testWidgets('the cover, the button and the track do what they say', (
      tester,
    ) async {
      final desk = _desk();
      await desk.show(tester);
      await _play(tester, desk, track(canSeek: true));
      await _open(tester);
      final cover = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is FacePainter,
      );
      final line = tester.getRect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is TrackPainter,
        ),
      );
      await tester.tap(cover);
      expect(desk.computer.player.calls, ['playPause']);
      await tester.tap(
        find.descendant(
          of: find.byType(MediaBlock),
          matching: find.byWidgetPredicate(
            (w) => w is Press && w.label == 'Pause',
          ),
        ),
      );
      expect(desk.computer.player.calls, ['playPause', 'playPause']);
      desk.computer.player.calls.clear();
      await tester.tapAt(line.center);
      await settle(tester);
      expect(desk.computer.player.calls, ['seek 100']);
      desk.computer.player.calls.clear();
      final drag = await tester.startGesture(
        line.centerLeft + Offset(line.width / 4, 0),
      );
      await drag.moveBy(Offset(line.width / 4, 0));
      await tester.pump();
      expect(find.text('1:40'), findsOneWidget);
      await drag.up();
      expect(desk.computer.player.calls, ['seek 100']);
      expect(find.bySemanticsLabel('Track position'), findsOneWidget);
    });

    testWidgets('nothing playing says so', (tester) async {
      final desk = _desk();
      await desk.show(tester);
      desk.container
          .read(desk.computer.mediaCell.notifier)
          .set(const AsyncValue.loading());
      await settle(tester);
      await _open(tester);
      expect(find.text('Nothing playing'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('large letters fit', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final desk = _desk();
      await desk.show(tester);
      await _open(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('the colors', () {
    const accents = [
      ShellBrandColors.defaultAccent,
      Color(0xff2f9e6e),
      Color(0xffe0662c),
      Color(0xffffd84a),
      Color(0xff1030a0),
      Color(0xff808080),
      Color(0xffffffff),
      Color(0xff000000),
    ];

    /// Every color that is on screen and could come from somewhere else.
    List<Color> seen(WidgetTester tester) {
      final track =
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (w) => w is CustomPaint && w.painter is TrackPainter,
                    ),
                  )
                  .painter!
              as TrackPainter;
      return [
        ..._ropes(tester).colors,
        track.on,
        track.off,
        for (final box in tester.widgetList<DecoratedBox>(
          find.descendant(
            of: find.byType(PanelCard),
            matching: find.byType(DecoratedBox),
          ),
        ))
          if (box.decoration case SmoothBox(:final color?)) color,
        for (final text in tester.widgetList<Text>(
          find.descendant(
            of: find.byType(PanelCard),
            matching: find.byType(Text),
          ),
        ))
          ?text.style?.color,
      ];
    }

    test('are read on the strongest point of the background', () {
      for (final look in Look.values) {
        for (final accent in accents) {
          final theme = look.theme(accent: accent);
          final panel = PanelColors(theme), ink = panel.ink;
          final why = '${look.name} $accent';
          for (final ground in [
            for (final t in [0.0, .25, .5, .75, 1.0])
              Color.lerp(panel.from, panel.to, t)!,
          ]) {
            for (final under in [ground, Color.alphaBlend(ink.block, ground)]) {
              for (final text in [ink.text, ink.dim, ink.ink]) {
                expect(
                  contrast(text, under),
                  greaterThanOrEqualTo(4.49),
                  reason: why,
                );
              }
              expect(
                contrast(ink.mark, under),
                greaterThanOrEqualTo(2.99),
                reason: why,
              );
            }
            expect(contrast(panel.ropes.first, ground), greaterThan(2.99));
          }
          expect(contrast(ink.onMark, ink.mark), greaterThan(4.49));
          expect(
            contrast(panel.artist, Color.lerp(panel.from, panel.to, .3)!),
            greaterThan(4.49),
          );
        }
      }
    });

    test('of the ropes go from the accent to the text', () {
      for (final look in [Look.dark, Look.light]) {
        for (final accent in accents.take(3)) {
          final theme = look.theme(accent: accent);
          final panel = PanelColors(theme), text = theme.colors.textPrimary;
          expect(panel.ropes, [
            panel.ink.mark,
            Color.lerp(panel.ink.mark, text, .28),
            Color.lerp(panel.ink.mark, text, .55),
          ]);
          final high = theme.colors.surfaceContainerHigh.withValues(alpha: 1);
          expect(panel.to, Color.lerp(high, accent, .12));
        }
      }
    });

    for (final look in [Look.dark, Look.light]) {
      testWidgets('never come from the cover, in ${look.name}', (tester) async {
        final desk = _desk(look.theme(accent: accents[1]));
        await tester.runAsync(() async {
          desk.computer.pictures['/a.png'] = await _png(_red);
          desk.computer.pictures['/b.png'] = await _png(_blue);
        });
        await desk.show(tester);
        await _play(tester, desk, track(art: 'file:///a.png'));
        await _open(tester);
        await _until(tester, () => _shown(tester).length == 1);
        await settle(tester);
        final one = seen(tester), first = _shown(tester).single;
        expect(
          _ropes(tester).colors,
          PanelColors(look.theme(accent: accents[1])).ropes,
        );
        await _play(tester, desk, track(art: 'file:///b.png'));
        await _until(tester, () => !identical(_shown(tester).single, first));
        await tester.pump(const Duration(seconds: 1));
        expect(seen(tester), one);
        // Nor from whether there is one.
        await _play(tester, desk, track());
        await _until(tester, () => _shown(tester).isEmpty);
        await tester.pump(const Duration(seconds: 1));
        expect(seen(tester), one);
      });
    }

    testWidgets('all follow the theme while the panel is open', (tester) async {
      final desk = _desk(Look.dark.theme(accent: accents[1]));
      await desk.show(tester);
      await _open(tester);
      final moving = _ropes(tester).moving;
      for (final theme in [
        Look.dark.theme(accent: accents[2]),
        Look.light.theme(accent: accents[2]),
        Look.light.theme(accent: accents[1]),
      ]) {
        final old = seen(tester);
        await desk.wear(tester, theme);
        await settle(tester);
        final panel = PanelColors(theme), now = seen(tester);
        expect(_ropes(tester).colors, panel.ropes);
        expect(now[3], panel.ink.mark);
        expect(now, contains(panel.ink.block));
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byType(MediaBlock),
                  matching: find.text('Invented Artist'),
                ),
              )
              .style!
              .color,
          panel.artist,
        );
        expect(now[3], isNot(old[3]));
        // The same ropes in other colors, not new ones.
        expect(_ropes(tester).moving, same(moving));
        expect(moving.running, isTrue);
      }
      // Without music too.
      await _silence(tester, desk);
      expect(
        _ropes(tester).colors,
        PanelColors(Look.light.theme(accent: accents[1])).ropes,
      );
    });
  });

  group('the cover', () {
    testWidgets('is only a picture, and old ones are let go', (tester) async {
      final desk = _desk();
      await tester.runAsync(() async {
        desk.computer.pictures['/a.png'] = await _png(_red);
        desk.computer.pictures['/b.png'] = await _png(_blue);
        desk.computer.pictures['/gray.png'] = await _png((x, y) => (x, x, x));
        desk.computer.pictures['/broken.png'] = Uint8List.fromList([1, 2, 3]);
      });
      await desk.show(tester);
      await _play(tester, desk, track(art: 'file:///a.png'));
      await _open(tester);
      await _until(tester, () => _shown(tester).length == 1);
      await settle(tester);
      final first = _shown(tester);
      expect(first.single.width, 254);

      await _play(tester, desk, track(title: 'Two', art: 'file:///b.png'));
      await _until(tester, () => !identical(_shown(tester)[0], first[0]));
      expect(first[0].debugDisposed, isFalse);
      await settle(tester);
      await tester.pump(const Duration(seconds: 1));
      expect(first.every((image) => image.debugDisposed), isTrue);
      final second = _shown(tester);

      await _play(tester, desk, track(title: 'Three', art: 'file:///gray.png'));
      await _until(tester, () => !identical(_shown(tester)[0], second[0]));
      await settle(tester);
      expect(_shown(tester), hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      expect(second.every((image) => image.debugDisposed), isTrue);

      // Broken and missing ones leave the note.
      for (final art in ['file:///broken.png', '', 'file:///gone.png']) {
        await _play(tester, desk, track(title: art, art: art));
        await _until(tester, () => _shown(tester).isEmpty);
        await settle(tester);
        expect(find.text('Invented Artist'), findsWidgets);
      }
      await _play(tester, desk, track(art: 'file:///a.png'));
      await _until(tester, () => _shown(tester).length == 1);
      final last = _shown(tester);
      barPopup.close();
      await settle(tester);
      expect(last.every((image) => image.debugDisposed), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is read once for a track', (tester) async {
      final desk = _desk();
      await tester.runAsync(() async {
        desk.computer.pictures['/a.png'] = await _png(_red);
      });
      await desk.show(tester);
      await _play(tester, desk, track(art: 'file:///a.png'));
      await _open(tester);
      await _until(tester, () => _shown(tester).length == 1);
      await settle(tester);
      final images = _shown(tester);
      for (final playing in [false, true, false]) {
        await _play(
          tester,
          desk,
          track(art: 'file:///a.png', playing: playing),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await settle(tester);
      }
      expect(_shown(tester), images);
    });

    test('is round with a soft edge, from the middle of a wide picture', () {
      final face = bakeFace(
        _pixels(
          (x, y) => x < 60 || x >= 140 ? _blue(x, y) : _red(x, y),
          width: 200,
          height: 80,
        ),
        200,
        80,
        104,
      );
      const across = 106;
      int alpha(int x, int y) => face[4 * (y * across + x) + 3];
      expect(alpha(0, 0), 0);
      expect(alpha(53, 53), 255);
      expect(face[4 * (53 * across + 53)], closeTo(200, 1));
      expect(face[4 * (53 * across + 3) + 2], closeTo(40, 1));
      final edge = {for (var i = 0; i < across; i++) alpha(i, 20)};
      expect(edge.where((a) => a > 0 && a < 255), isNotEmpty);
    });

    test('a photo is never decoded smaller than the square it fills', () {
      expect(SquareImage.cover(4000, 1000, 100).height, 100);
      expect(SquareImage.cover(4000, 1000, 100).width, 400);
      expect(SquareImage.cover(1000, 4000, 100).width, 100);
      expect(SquareImage.cover(90, 300, 100).width, isNull);
    });

    test('a drawn mark has soft edges that match what it covers', () {
      final path = Path()..addRect(const Rect.fromLTRB(1.25, 1, 3.5, 2.5));
      final bytes = coveredPixels(
        [(path: path, color: const Color(0xffffffff), line: 0)],
        const Rect.fromLTWH(0, 0, 4, 4),
        1,
        4,
        4,
      );
      int alpha(int x, int y) => bytes[4 * (y * 4 + x) + 3];
      // The outline is followed in steps of half a pixel: 4 % at a corner.
      expect(alpha(0, 1), 0);
      expect(alpha(1, 1), closeTo(191, 10));
      expect(alpha(2, 1), 255);
      expect(alpha(3, 1), closeTo(128, 10));
      expect(alpha(2, 2), closeTo(128, 10));
      expect(alpha(2, 3), 0);
    });

    testWidgets('a picture reaches one pixel past the shape that cuts it', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(devicePixelRatio: 1.5),
          child: Center(
            child: SizedBox.square(
              dimension: 40,
              child: PastEdge(size: 40, child: SizedBox.expand(key: Key('in'))),
            ),
          ),
        ),
      );
      final box = tester.renderObject<RenderBox>(find.byKey(const Key('in')));
      final drawn = MatrixUtils.transformRect(
        box.getTransformTo(null),
        Offset.zero & box.size,
      );
      expect(drawn.width, closeTo(40 + 2 / 1.5, 0.001));
    });
  });
}

const _step = Duration(milliseconds: 100);
