// SPDX-License-Identifier: GPL-3.0-only
/// Reads the processes and the load of the computer from the files of the
/// kernel. It works without waiting, so it runs only in the isolate of
/// `worker.dart` and never where the bar is drawn.
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'cards.dart';
import 'disk_space.dart';
import 'model.dart';

/// Files of the kernel say no length, so they are read into one buffer that
/// stays.
class KernelFile {
  Uint8List bytes = Uint8List(4096);
  int length = 0;
  int _at = 0;

  /// Whether the file could be read. With [whole] it may be longer than one
  /// piece.
  bool load(String path, {bool whole = false}) {
    length = _at = 0;
    RandomAccessFile? file;
    try {
      file = File(path).openSync();
      while (true) {
        final got = file.readIntoSync(bytes, length);
        length += got;
        if (got == 0 || !whole) break;
        if (length == bytes.length) {
          bytes = Uint8List(bytes.length * 4)..setAll(0, bytes);
        }
      }
      return length > 0;
    } on FileSystemException {
      return false;
    } finally {
      file?.closeSync();
    }
  }

  String get text => _string(0, length);
  String _string(int from, int to) {
    var plain = true;
    for (var i = from; i < to; i++) {
      if (bytes[i] >= 0x80) {
        plain = false;
        break;
      }
    }
    final part = Uint8List.sublistView(bytes, from, to);
    return plain
        ? String.fromCharCodes(part)
        : const SystemEncoding().decode(part);
  }

  void to(int at) => _at = at;

  /// The next number, whatever comes before it.
  int number() {
    while (_at < length && (bytes[_at] < 48 || bytes[_at] > 57)) {
      _at++;
    }
    var value = 0;
    while (_at < length && bytes[_at] >= 48 && bytes[_at] <= 57) {
      value = value * 10 + bytes[_at++] - 48;
    }
    return value;
  }

  /// Passes over [count] fields that have a space after them.
  void skip(int count) {
    for (; count > 0 && _at < length; count--) {
      while (_at < length && bytes[_at] != 32) {
        _at++;
      }
      _at++;
    }
  }

  /// To the end of a line that starts with [name]. The lines come in order.
  bool line(String name) {
    var i = _at;
    while (i < length) {
      var same = 0;
      while (same < name.length &&
          i + same < length &&
          bytes[i + same] == name.codeUnitAt(same)) {
        same++;
      }
      if (same == name.length) {
        _at = i + same;
        return true;
      }
      while (i < length && bytes[i] != 10) {
        i++;
      }
      i++;
    }
    return false;
  }
}

/// The numbers of `/proc/<pid>/stat`.
class ProcStat {
  String name = '';
  int state = 0, parent = 0, ticks = 0, start = 0;

  /// The name can have spaces and brackets, so its end is the last bracket.
  bool parse(KernelFile file, {String? lastName}) {
    final bytes = file.bytes;
    var open = 0, close = file.length - 1;
    while (open < file.length && bytes[open] != 40) {
      open++;
    }
    while (close > open && bytes[close] != 41) {
      close--;
    }
    if (close <= open) return false;
    // The same text as before is not made again.
    var same = lastName != null && lastName.length == close - open - 1;
    for (var i = 0; same && i < lastName!.length; i++) {
      same = lastName.codeUnitAt(i) == bytes[open + 1 + i];
    }
    name = same ? lastName! : file._string(open + 1, close);
    state = bytes[close + 2];
    file.to(close + 4);
    parent = file.number();
    file
      ..to(file._at + 1)
      ..skip(9);
    ticks = file.number() + file.number();
    file
      ..to(file._at + 1)
      ..skip(6);
    start = file.number();
    return true;
  }

  /// It has ended, and only waits for its parent to notice.
  bool get dead => state == 90 || state == 88 || state == 120;
}

/// The id of the app in the name of a control group, or nothing. Both the
/// scopes of systemd (`app-<launcher>-<id>-<number>.scope`) and the ones of
/// Denial (`denial-<id>-<number>.scope`) say it. A service has an id that can be of
/// something else than an app.
({String id, bool service}) appOfGroup(String group) {
  if (group.contains('/app.slice/')) {
    for (final part in group.split('/').reversed) {
      final scope = _scope.firstMatch(part);
      final match = scope ?? _service.firstMatch(part);
      if (match != null) {
        return (id: unescapeGroup(match[1]!), service: scope == null);
      }
    }
  }
  return (id: '', service: false);
}

final _scope = RegExp(r'^(?:apps?|denial|flatpak)-(.+?)-[0-9a-f]+\.scope$');
final _service = RegExp(r'^app-(.+?)(?:@.*)?\.service$');

/// systemd writes a dash in a name as `\x2d`.
String unescapeGroup(String name) => name.replaceAllMapped(
  RegExp(r'\\x([0-9a-fA-F]{2})'),
  (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
);

const _services = {
  'pipewire',
  'pipewire-pulse',
  'wireplumber',
  'pulseaudio',
  'jackd',
  'jackdbus',
  'dbus-daemon',
  'dbus-broker',
  'dbus-broker-launch',
  'xdg-permission-store',
  'xdg-document-portal',
  'at-spi-bus-launcher',
  'at-spi2-registryd',
};

/// Programs that record the screen. A plugin starts them in the group of Denial,
/// but nothing else needs them.
const _recorders = {'gpu-screen-recorder', 'wf-recorder', 'wl-screenrec'};

/// How careful to be with a process of this [name] in this [group]. When in
/// doubt it belongs to the session. [ownGroup] is where Denial itself runs.
Care careOf(String name, String group, {required String ownGroup}) {
  final unit = group.substring(group.lastIndexOf('/') + 1);
  // Denial, the display server, and what starts and ends all the rest.
  if (name.startsWith('denial') ||
      unit.startsWith('denial-') && unit.endsWith('.service') ||
      name == 'Xwayland' ||
      name == 'systemd' ||
      name == '(sd-pam)' ||
      unit == 'init.scope') {
    return Care.session;
  }
  if (_services.contains(name) ||
      name.startsWith('xdg-desktop-portal') ||
      unit.contains('portal') ||
      group.contains('/session.slice/')) {
    return Care.service;
  }
  if (_recorders.contains(name)) return Care.none;
  // Apps have a group of their own. What shares the one of Denial was started
  // with the session, and we cannot tell what it is for.
  if (group.isEmpty || group == ownGroup) return Care.session;
  return Care.none;
}

class _Known {
  _Known(this.start);
  final int start;
  int readings = 0;
  Owner owner = Owner.system;
  String user = '', comm = '', name = '', command = '', app = '';
  bool service = false;
  Care care = Care.none;
  DateTime? started;
  int ticks = -1, at = 0;
  int read = 0, write = 0;

  /// Linux says no to its files.
  bool noNumbers = false;
}

class SystemReader {
  SystemReader({this.root = '', DiskSpace? space, CardReader? cards, int? self})
    : _space = space ?? DiskSpace.linux(),
      _cards = cards ?? CardReader(),
      _self = self ?? pid;

  /// In front of `/proc` and `/sys`, for the tests.
  final String root;
  final DiskSpace _space;
  final CardReader _cards;
  final int _self;

  final _file = KernelFile();
  final _stat = ProcStat();
  final _known = <int, _Known>{};
  final _clock = Stopwatch()..start();
  Map<int, String>? _people;
  int? _uid;
  String _group = '';
  DateTime? _boot;

  /// A tick of the kernel is 10 ms everywhere that Denial runs.
  static const _tick = 100, _page = 4096;

  // A card that slept until now can tell later.
  var _tellsGpu = false;

  Reading read({
    Wanted wanted = Wanted.own,
    bool overview = true,
    bool gpu = false,
  }) {
    final system = _system(overview: overview);
    if (wanted == Wanted.none) return Reading(system: system);
    final shares = gpu ? _cards.processes() : const <int, double>{};
    return Reading(
      system: system,
      tellsGpu: _tellsGpu = _tellsGpu || _cards.tellsProcesses,
      processes: _processes(wanted, shares, gpu: gpu),
    );
  }

  // The processes.

  void _whoAmI() {
    if (_uid != null) return;
    _uid = _uidOf('self') ?? -1;
    _group = _groupOf('$_self');
    final people = _people = {};
    if (_file.load('$root/etc/passwd', whole: true)) {
      for (final line in _file.text.split('\n')) {
        if (line.split(':') case [final name, _, final id, ...]) {
          people[int.tryParse(id) ?? -1] = name;
        }
      }
    }
    if (_file.load('$root/proc/stat', whole: true) && _file.line('btime ')) {
      _boot = DateTime.fromMillisecondsSinceEpoch(_file.number() * 1000);
    }
  }

  /// The one it acts as, which decides who may end it.
  int? _uidOf(String pid) =>
      _file.load('$root/proc/$pid/status') && _file.line('Uid:')
      ? _file.number()
      : null;

  String _groupOf(String pid) {
    if (!_file.load('$root/proc/$pid/cgroup')) return '';
    final text = _file.text;
    // The one without a controller is the only one of version 2.
    for (final line in text.split('\n')) {
      if (line.startsWith('0::')) return line.substring(3);
    }
    return '';
  }

  void _learn(int pid, _Known it, String comm) {
    final uid = _uidOf('$pid');
    it
      ..comm = comm
      ..owner = uid == null
          ? Owner.system
          : uid == _uid
          ? Owner.own
          : uid >= 1000 && uid < 60000
          ? Owner.person
          : Owner.system
      ..user = uid == null ? '' : _people![uid] ?? '$uid';
    var command = '';
    if (_file.load('$root/proc/$pid/cmdline')) {
      command = _file.text.replaceAll('\x00', ' ').trim();
    }
    it.command = command;
    it.name = comm;
    // The kernel keeps 15 letters. The rest is in the command.
    if (comm.length == 15) {
      final first = command.split(' ').first;
      final file = first.substring(first.lastIndexOf('/') + 1);
      if (file.startsWith(comm)) it.name = file;
    }
    final group = _groupOf('$pid');
    it.care = it.owner == Owner.own
        ? pid == _self
              ? Care.session
              : careOf(it.name, group, ownGroup: _group)
        : Care.none;
    final app = appOfGroup(group);
    it
      ..app = app.id
      ..service = app.service;
  }

  List<Proc>? _processes(
    Wanted wanted,
    Map<int, double> shares, {
    required bool gpu,
  }) {
    _whoAmI();
    final List<FileSystemEntity> all;
    try {
      all = Directory('$root/proc').listSync(followLinks: false);
    } on FileSystemException {
      return null;
    }
    final found = <Proc>[], seen = <int>{};
    for (final entry in all) {
      final path = entry.path;
      final pid = int.tryParse(path.substring(path.lastIndexOf('/') + 1));
      if (pid == null) continue;
      var it = _known[pid];
      // What belongs to others is only looked at when it shows, and now and
      // then to see whether it is still the same one.
      if (it != null &&
          wanted == Wanted.own &&
          it.owner != Owner.own &&
          (it.readings + pid) % 8 != 0) {
        it.readings++;
        seen.add(pid);
        continue;
      }
      if (!_file.load('$path/stat') ||
          !_stat.parse(_file, lastName: it?.comm) ||
          _stat.dead) {
        continue;
      }
      final now = _clock.elapsedMicroseconds;
      if (it == null || it.start != _stat.start) {
        it = _known[pid] = _Known(_stat.start)
          ..started = _boot?.add(
            Duration(milliseconds: _stat.start * 1000 ~/ _tick),
          );
      }
      // An app gets its group just after it starts, and a process can become
      // another program or another person.
      final ticks = _stat.ticks, parent = _stat.parent;
      final again = it.readings;
      if (again < 2 || (again + pid) % 8 == 0 || it.comm != _stat.name) {
        _learn(pid, it, _stat.name);
      }
      it.readings++;
      seen.add(pid);
      if (wanted == Wanted.own && it.owner != Owner.own) continue;

      final passed = now - it.at, first = it.ticks < 0;
      final cpu = first || passed <= 0
          ? null
          : ((ticks - it.ticks) / _tick / (passed / 1e6) / _coreCount).clamp(
              0.0,
              1.0,
            );
      it
        ..ticks = ticks
        ..at = now;
      var memory = 0;
      if (_file.load('$path/statm')) {
        _file.number();
        final resident = _file.number(), shared = _file.number();
        memory = math.max(0, resident - shared) * _page;
      }
      double? read, write;
      if (!it.noNumbers) {
        if (it.owner == Owner.own &&
            _file.load('$path/io') &&
            _file.line('read_bytes:')) {
          final r = _file.number();
          final w = _file.line('write_bytes:') ? _file.number() : 0;
          read = first || passed <= 0
              ? 0
              : math.max(0, r - it.read) / (passed / 1e6);
          write = first || passed <= 0
              ? 0
              : math.max(0, w - it.write) / (passed / 1e6);
          it
            ..read = r
            ..write = w;
        } else {
          it.noNumbers = true;
        }
      }
      found.add(
        Proc(
          pid: pid,
          start: it.start,
          parent: parent,
          owner: it.owner,
          user: it.user,
          name: it.name,
          command: it.command,
          app: it.app,
          service: it.service,
          care: it.care,
          cpu: cpu,
          memory: memory,
          read: read,
          write: write,
          gpu: gpu ? shares[pid] ?? 0 : null,
          started: it.started,
        ),
      );
    }
    _known.removeWhere((pid, _) => !seen.contains(pid));
    return found.isEmpty ? null : found;
  }

  /// Sends [signal] only to a process that is still the one that was chosen
  /// and still belongs to the person.
  SignalResult signal(ProcessKey key, ProcessSignal signal) {
    _whoAmI();
    if (key.pid <= 1) return SignalResult.denied;
    if (!isAlive(key)) return SignalResult.gone;
    final uid = _uidOf('${key.pid}');
    if (uid == null) return SignalResult.gone;
    if (uid != _uid) return SignalResult.denied;
    if (Process.killPid(key.pid, signal)) return SignalResult.sent;
    return isAlive(key) ? SignalResult.denied : SignalResult.gone;
  }

  /// Whether this very process is there and has not ended.
  bool isAlive(ProcessKey key) =>
      _file.load('$root/proc/${key.pid}/stat') &&
      _stat.parse(_file) &&
      _stat.start == key.start &&
      !_stat.dead;

  // The computer.

  int _coreCount = math.max(1, Platform.numberOfProcessors);
  List<int> _busy = const [], _all = const [];
  final _netLast = <String, (int, int, int)>{};
  final _netNames = <String, String?>{};
  var _count = 0;
  List<DiskUse> _disks = const [];

  SystemUse _system({required bool overview}) {
    final cores = _load();
    var memoryTotal = 0, free = 0, swapTotal = 0, swapFree = 0;
    if (_file.load('$root/proc/meminfo')) {
      int field(String name) => _file.line(name) ? _file.number() * 1024 : 0;
      memoryTotal = field('MemTotal:');
      free = field('MemAvailable:');
      swapTotal = field('SwapTotal:');
      swapFree = field('SwapFree:');
    }
    final nets = _nets();
    // Disks fill slowly.
    if (overview) {
      if (_count % 5 == 0) _disks = _readDisks();
      _count++;
    }
    return SystemUse(
      cpu: cores?.$1,
      cores: cores?.$2,
      hertz: overview ? _hertz() : null,
      memoryTotal: memoryTotal,
      memoryUsed: math.max(0, memoryTotal - free),
      swapTotal: swapTotal,
      swapUsed: math.max(0, swapTotal - swapFree),
      disks: overview ? _disks : const [],
      nets: nets,
      cards: overview ? _cards.read() : const [],
    );
  }

  (double, Float32List)? _load() {
    if (!_file.load('$root/proc/stat', whole: true)) return null;
    final busy = <int>[], all = <int>[];
    while (_file.line('cpu')) {
      final total = _file.bytes[_file._at] == 32;
      if (!total) _file.number();
      final user = _file.number(), nice = _file.number();
      final system = _file.number(), idle = _file.number();
      final wait = _file.number();
      final rest = _file.number() + _file.number() + _file.number();
      final used = user + nice + system + rest;
      busy.add(used);
      all.add(used + idle + wait);
    }
    final lastBusy = _busy, lastAll = _all;
    _busy = busy;
    _all = all;
    if (all.length < 2) return null;
    _coreCount = all.length - 1;
    if (lastAll.length != all.length) return null;
    double share(int i) {
      final passed = all[i] - lastAll[i];
      return passed <= 0
          ? 0
          : ((busy[i] - lastBusy[i]) / passed).clamp(0.0, 1.0);
    }

    return (
      share(0),
      Float32List.fromList([for (var i = 1; i < all.length; i++) share(i)]),
    );
  }

  /// The mean of the cores.
  double? _hertz() {
    var sum = 0, count = 0;
    for (var i = 0; i < _coreCount; i++) {
      final path =
          '$root/sys/devices/system/cpu/cpu$i/cpufreq/scaling_cur_freq';
      if (!_file.load(path)) break;
      sum += _file.number();
      count++;
    }
    return count == 0 ? null : sum * 1000 / count;
  }

  List<NetUse> _nets() {
    if (!_file.load('$root/proc/net/dev', whole: true)) return const [];
    final now = _clock.elapsedMicroseconds, found = <(String, NetUse)>[];
    for (final line in _file.text.split('\n').skip(2)) {
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final id = line.substring(0, colon).trim();
      final kind = _netNames.putIfAbsent(id, () {
        final at = '$root/sys/class/net/$id';
        // Only real cards: what goes through a tunnel or a bridge goes
        // through one of them too.
        if (!FileSystemEntity.isDirectorySync('$at/device')) return null;
        return FileSystemEntity.isDirectorySync('$at/wireless') ||
                FileSystemEntity.isLinkSync('$at/phy80211')
            ? 'Wi-Fi'
            : 'Wired';
      });
      if (kind == null) continue;
      final fields = line.substring(colon + 1).trim().split(_spaces);
      if (fields.length < 9) continue;
      final down = int.tryParse(fields[0]) ?? 0;
      final up = int.tryParse(fields[8]) ?? 0;
      final last = _netLast[id];
      _netLast[id] = (now, down, up);
      final seconds = last == null ? 0.0 : (now - last.$1) / 1e6;
      final known = last != null && seconds > 0;
      found.add((
        id,
        NetUse(
          kind,
          known ? math.max(0, down - last.$2) / seconds : null,
          known ? math.max(0, up - last.$3) / seconds : null,
        ),
      ));
    }
    bool twice(String name) => found.where((n) => n.$2.name == name).length > 1;
    return [
      for (final (id, net) in found)
        twice(net.name) ? NetUse('${net.name} ($id)', net.down, net.up) : net,
    ];
  }

  List<DiskUse> _readDisks() {
    if (!_file.load('$root/proc/self/mounts', whole: true)) return const [];
    final byDevice = <String, String>{};
    for (final line in _file.text.split('\n')) {
      final parts = line.split(' ');
      if (parts.length < 3) continue;
      final device = parts[0], place = _plain(parts[1]);
      // Not the images that packages come in, nor what is not a disk.
      if (!device.startsWith('/dev/') ||
          device.startsWith('/dev/loop') ||
          parts[2] == 'squashfs' ||
          parts[2].startsWith('fuse.portal')) {
        continue;
      }
      // One disk can be in many places. The shortest says the most.
      final before = byDevice[device];
      if (before == null || place.length < before.length) {
        byDevice[device] = place;
      }
    }
    final found = <(String, DiskUse)>[];
    for (final place in byDevice.values) {
      final use = _space.of(place);
      if (use == null || use.total <= 0) continue;
      final name = place == '/'
          ? 'System'
          : place.substring(place.lastIndexOf('/') + 1);
      final usable = use.used + use.free;
      found.add((
        place,
        DiskUse(
          name.isEmpty ? place : name[0].toUpperCase() + name.substring(1),
          use.used,
          use.total,
          usable <= 0 ? 0 : (use.used / usable).clamp(0.0, 1.0),
        ),
      ));
    }
    // The one of the system first, and then the largest.
    found.sort((a, b) {
      if (a.$1 == '/' || b.$1 == '/') return a.$1 == '/' ? -1 : 1;
      return b.$2.total.compareTo(a.$2.total);
    });
    return [for (final (_, disk) in found) disk];
  }
}

final _spaces = RegExp(r'\s+');

/// The kernel writes a space in a path as `\040`.
String _plain(String path) => path.replaceAllMapped(
  RegExp(r'\\([0-7]{3})'),
  (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)),
);
