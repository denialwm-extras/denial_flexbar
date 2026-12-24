// SPDX-License-Identifier: GPL-3.0-only
/// Shuffle and repeat of a player. Denial does not say them, so they are read
/// from the player itself, over MPRIS, while the Media panel is open.
library;

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum PlayRepeat {
  none('None'),
  playlist('Playlist'),
  track('Track');

  const PlayRepeat(this.mpris);
  final String mpris;
  PlayRepeat get next => values[(index + 1) % values.length];
}

/// Null for what the player does not offer.
typedef PlayModes = ({bool? shuffle, PlayRepeat? repeat});

const _player = 'org.mpris.MediaPlayer2.Player';

/// The modes of the player with this name on the bus.
final playModesProvider = NotifierProvider.autoDispose
    .family<PlayModesReading, PlayModes, String>(PlayModesReading.new);

class PlayModesReading extends Notifier<PlayModes> {
  PlayModesReading(this.player);
  final String player;
  DBusClient? _bus;

  static const PlayModes _none = (shuffle: null, repeat: null);

  @override
  PlayModes build() {
    if (player.startsWith('org.mpris.MediaPlayer2.')) unawaited(_open());
    ref.onDispose(() => unawaited(_bus?.close().catchError((_) {})));
    return _none;
  }

  DBusRemoteObject _object(DBusClient bus) => DBusRemoteObject(
    bus,
    name: player,
    path: DBusObjectPath('/org/mpris/MediaPlayer2'),
  );

  Future<void> _open() async {
    try {
      final bus = _bus = DBusClient.session(introspectable: false);
      final object = _object(bus);
      object.propertiesChanged.listen((change) {
        if (change.propertiesInterface == _player) {
          _take(change.changedProperties);
        }
      }, onError: (Object _) {});
      for (final name in const ['Shuffle', 'LoopStatus']) {
        try {
          _take({name: await object.getProperty(_player, name)});
        } on DBusMethodResponseException {
          // This player does not have it.
        }
      }
    } on Object {
      // Both buttons stay off.
    }
  }

  void _take(Map<String, DBusValue> values) {
    if (!ref.mounted) return;
    final shuffle = values['Shuffle'], repeat = values['LoopStatus'];
    state = (
      shuffle: shuffle is DBusBoolean ? shuffle.value : state.shuffle,
      repeat: repeat is DBusString
          ? PlayRepeat.values
                    .where((mode) => mode.mpris == repeat.value)
                    .firstOrNull ??
                state.repeat
          : state.repeat,
    );
  }

  Future<void> _set(String name, DBusValue value) async {
    final bus = _bus;
    if (bus == null) return;
    try {
      await _object(bus).setProperty(_player, name, value);
      _take({name: value});
    } on Object {
      // The player said no. What is shown is still what it does.
    }
  }

  Future<void> toggleShuffle() async {
    if (state.shuffle case final on?) await _set('Shuffle', DBusBoolean(!on));
  }

  Future<void> nextRepeat() async {
    if (state.repeat case final mode?) {
      await _set('LoopStatus', DBusString(mode.next.mpris));
    }
  }
}
