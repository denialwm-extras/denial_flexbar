// SPDX-License-Identifier: GPL-3.0-only
/// The Task Manager without its window: what it reads, how it sorts, and how
/// it ends processes. Only processes that a test started are ever ended.
library;

import 'dart:convert';
import 'dart:io';

import 'package:licorice_flexbar/tasks/cards.dart';
import 'package:licorice_flexbar/tasks/columns.dart';
import 'package:licorice_flexbar/tasks/disk_space.dart';
import 'package:licorice_flexbar/tasks/ending.dart';
import 'package:licorice_flexbar/tasks/model.dart';
import 'package:licorice_flexbar/tasks/numbers.dart';
import 'package:licorice_flexbar/tasks/place.dart';
import 'package:licorice_flexbar/tasks/reading.dart';
import 'package:licorice_flexbar/tasks/rows.dart';
import 'package:licorice_flexbar/tasks/worker.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// An invented computer, as files.
class _Kernel {
  _Kernel() {
    write('etc/passwd', 'root:x:0:0::/:/bin/sh\nsomebody:x:1000:1000::/:/x\n');
    write('proc/meminfo', '''
MemTotal:       1000 kB
MemFree:         100 kB
MemAvailable:    400 kB
SwapTotal:       200 kB
SwapFree:        150 kB
''');
    write(
      'proc/net/dev',
      'Inter-|\n face |\n'
          '    lo: 999 0 0 0 0 0 0 0 999 0\n'
          'enp5s0: 5000 0 0 0 0 0 0 0 700 0\n',
    );
    Directory('${root.path}/sys/class/net/enp5s0/device')
        .createSync(recursive: true);
    write(
      'proc/self/mounts',
      '/dev/a / btrfs rw 0 0\n/dev/a /home btrfs rw 0 0\n'
          '/dev/b /mnt/My\\040Games ext4 rw 0 0\n'
          'tmpfs /tmp tmpfs rw 0 0\n/dev/loop1 /snap/x squashfs ro 0 0\n',
    );
    load(busy: 0, idle: 0);
    write('proc/self/status', 'Name:\tx\nUid:\t1000\t1000\t1000\t1000\n');
  }
  final root = Directory.systemTemp.createTempSync('flexbar-tasks-');

  void write(String path, String text) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  void load({required int busy, required int idle}) => write(
    'proc/stat',
    'cpu  $busy 0 0 $idle 0 0 0 0 0 0\n'
        'cpu0 $busy 0 0 0 0 0 0 0 0 0\n'
        'cpu1 0 0 0 $idle 0 0 0 0 0 0\n'
        'intr 5\nbtime 1700000000\n',
  );

  void process(
    int pid,
    String name, {
    int uid = 1000,
    int parent = 1,
    int ticks = 0,
    int start = 500,
    String state = 'S',
    String group = '/',
    String? command,
    int memory = 10,
  }) {
    final at = 'proc/$pid';
    write(
      '$at/stat',
      '$pid ($name) $state $parent 1 1 0 -1 4194304 1 2 3 4 $ticks 0 0 0 20 0 '
          '1 0 $start 1000 50 1 1 1',
    );
    write('$at/status', 'Name:\t$name\nUid:\t$uid\t$uid\t$uid\t$uid\n');
    write('$at/cgroup', '0::$group\n');
    write('$at/cmdline', '${command ?? name}\x00--flag\x00');
    write('$at/statm', '100 ${memory + 5} 5 1 0 1 0');
    write('$at/io', 'rchar: 1\nread_bytes: 4096\nwrite_bytes: 0\n');
  }

  SystemReader reader({int self = 10}) => SystemReader(
    root: root.path,
    self: self,
    cards: CardReader(root: '${root.path}/none'),
    space: DiskSpace(
      (path) => switch (path) {
        '/' => (used: 60, free: 40, total: 110),
        _ => (used: 10, free: 90, total: 100),
      },
    ),
  );
}

Proc _proc(
  int pid,
  String name, {
  int parent = 1,
  int memory = 0,
  double? cpu,
  Owner owner = Owner.own,
  Care care = Care.none,
  String app = '',
  bool service = false,
}) => Proc(
  pid: pid,
  start: pid,
  parent: parent,
  owner: owner,
  user: 'somebody',
  name: name,
  command: '/usr/bin/$name',
  memory: memory,
  cpu: cpu,
  care: care,
  app: app,
  service: service,
);

/// Reads the real computer, without an isolate.
class _Here implements ProcessSource {
  final reader = SystemReader();
  @override
  Future<List<ProcessKey>> alive(List<ProcessKey> those) async => [
    for (final key in those)
      if (reader.isAlive(key)) key,
  ];
  @override
  Future<void> close() async {}
  @override
  Future<Reading> read(
    Wanted wanted, {
    bool overview = false,
    bool gpu = false,
  }) async => reader.read(wanted: wanted, overview: overview);
  @override
  Future<List<SignalResult>> send(List<ProcessKey> to, Signal signal) async => [
    for (final key in to) reader.signal(key, signal.signal),
  ];
}

const _browser = LaunchableApplication(
  id: 'org.example.Browser.desktop',
  appId: 'org.example.Browser',
  name: 'Example Browser',
  windowAppIds: [],
);

void main() {
  group('Reading', () {
    late _Kernel kernel;
    setUp(() => kernel = _Kernel());
    tearDown(() => kernel.root.deleteSync(recursive: true));

    test('the computer', () {
      final reader = kernel.reader();
      final first = reader.read(wanted: Wanted.none).system;
      expect(first.cpu, null, reason: 'nothing to compare with yet');
      expect(first.memoryUsed, 600 * 1024);
      expect(first.swapUsed, 50 * 1024);
      expect(
        [for (final disk in first.disks) (disk.name, disk.share)],
        [('System', 0.6), ('My Games', 0.1)],
        reason: 'one disk once, and none that is not one',
      );
      expect([for (final net in first.nets) net.name], ['Wired']);
      kernel.load(busy: 30, idle: 70);
      final next = reader.read(wanted: Wanted.none).system;
      expect(next.cpu, closeTo(0.3, 1e-6));
      expect(next.cores, [1.0, 0.0]);
      expect(next.nets.single.down, 0);
    });

    test('processes, with odd names, and none that ended', () {
      kernel
        ..process(20, 'a) S (b', memory: 3, ticks: 5)
        ..process(21, 'over', state: 'Z')
        ..process(22, 'exactly15letter', command: '/opt/exactly15letters-long')
        ..process(23, 'other', uid: 1001)
        ..process(24, 'root', uid: 0);
      final reader = kernel.reader();
      final own = reader.read().processes!;
      expect([for (final p in own) p.name]..sort(), [
        'a) S (b',
        'exactly15letters-long',
      ]);
      final odd = own.firstWhere((p) => p.pid == 20);
      expect((odd.parent, odd.start, odd.memory), (1, 500, 3 * 4096));
      expect(odd.cpu, null);
      expect(odd.command, 'a) S (b --flag');
      expect(
        odd.started,
        DateTime.fromMillisecondsSinceEpoch(1700000005 * 1000),
      );
      final all = {
        for (final p in reader.read(wanted: Wanted.all).processes!)
          p.pid: p.owner,
      };
      expect(all, {
        20: Owner.own,
        22: Owner.own,
        23: Owner.person,
        24: Owner.system,
      });
      expect(
        reader
            .read(wanted: Wanted.all)
            .processes!
            .firstWhere((p) => p.pid == 24)
            .canEnd,
        false,
      );
    });

    test('a number that is used again is another process', () {
      kernel.process(20, 'one', ticks: 900);
      final reader = kernel.reader();
      final old = reader.read().processes!.single.key;
      kernel.process(20, 'two', start: 900, ticks: 10);
      final now = reader.read().processes!.single;
      expect((now.name, now.cpu), ('two', null));
      expect(reader.isAlive(old), false);
      expect(reader.signal(old, ProcessSignal.sigterm), SignalResult.gone);
      expect(
        reader.signal((pid: 1, start: 0), ProcessSignal.sigterm),
        SignalResult.denied,
      );
    });

    test('a process of somebody else is never sent anything', () {
      kernel.process(24, 'root', uid: 0);
      expect(
        kernel.reader().signal((pid: 24, start: 500), ProcessSignal.sigterm),
        SignalResult.denied,
      );
    });

    test('without the files of the kernel it says so', () {
      Directory('${kernel.root.path}/proc').deleteSync(recursive: true);
      final reading = kernel.reader().read();
      expect(reading.processes, null);
      expect(reading.system.cpu, null);
    });

    test('the app in the name of a group', () {
      const base = '/user.slice/user-1000.slice/user@1000.service/app.slice';
      for (final (group, id, service) in [
        ('$base/app-firefox-1234.scope', 'firefox', false),
        (
          '$base/app-gnome-org.example.App-77.scope',
          'gnome-org.example.App',
          false,
        ),
        (
          '$base/app-flatpak-org.example.App-99.scope',
          'flatpak-org.example.App',
          false,
        ),
        (r'$base/app.slice/app-my\x2dapp-3.scope', 'my-app', false),
        (
          '$base/app-org.example.Tray@autostart.service',
          'org.example.Tray',
          true,
        ),
        ('$base/dbus.service', '', false),
        ('/system.slice/app-x-1.scope', '', false),
      ]) {
        expect(appOfGroup(group), (id: id, service: service), reason: group);
      }
    });

    test('how careful to be', () {
      const own = '/user.slice/session-2.scope';
      const app = '/user.slice/user@1.service/app.slice/app-x-1.scope';
      for (final (name, group, care) in [
        ('denial', own, Care.session),
        ('Xwayland', app, Care.session),
        ('systemd', '/user.slice/user@1.service/init.scope', Care.session),
        ('some-helper', own, Care.session),
        ('unknown', '', Care.session),
        (
          'pipewire',
          '/user.slice/x/session.slice/pipewire.service',
          Care.service,
        ),
        ('xdg-desktop-portal-gtk', app, Care.service),
        ('dbus-broker', app, Care.service),
        ('browser', app, Care.none),
        ('gpu-screen-recorder', own, Care.none),
      ]) {
        expect(careOf(name, group, ownGroup: own), care, reason: name);
      }
    });

    test('this computer', () {
      final reader = SystemReader();
      final reading = reader.read(wanted: Wanted.all);
      final me = reading.processes!.firstWhere((p) => p.pid == pid);
      expect((me.owner, me.care), (Owner.own, Care.session));
      expect(me.memory, greaterThan(1000000));
      expect(reading.system.memoryTotal, greaterThan(1 << 28));
      expect(reading.system.disks.first.total, greaterThan(1 << 28));
    });
  });

  group('Ending', () {
    late _Here source;
    late Ending ending;
    var done = 0;
    final started = <Process>[];
    setUp(() {
      done = 0;
      source = _Here();
      ending = Ending(() => source, onDone: () => done++);
    });
    tearDown(() {
      ending.dispose();
      for (final process in started) {
        process.kill(ProcessSignal.sigkill);
      }
      started.clear();
    });

    /// A process of this test, as a row of the list.
    Future<TaskRow> start(String script) async {
      final process = await Process.start('sh', ['-c', script]);
      started.add(process);
      // It says when it is ready.
      await process.stdout.transform(utf8.decoder).first;
      final all = (await source.read(Wanted.own)).processes!;
      final proc = all.firstWhere((p) => p.pid == process.pid);
      expect(proc.canEnd, true);
      return TaskRow.of(proc);
    }

    Future<void> until(Said said, {int seconds = 8}) async {
      final end = DateTime.now().add(Duration(seconds: seconds));
      while (ending.answer?.said != said && DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(ending.answer?.said, said);
    }

    test('one that closes', () async {
      final row = await start('echo ready; exec sleep 60');
      await ending.send(EndRequest.of([row], Signal.end)!);
      expect(ending.answer!.said, Said.closing);
      expect(ending.isGoing(row), true);
      await until(Said.closed);
      expect(ending.answer!.title, '${row.name} closed');
      expect(done, 1);
      expect(await started.single.exitCode, isNot(0));
    });

    test('one that ignores the request, and then Force quit', () async {
      final row = await start(
        "trap '' TERM; echo ready; while :; do sleep 0.2; done",
      );
      await ending.send(EndRequest.of([row], Signal.end)!);
      await until(Said.stuck);
      expect(source.reader.isAlive(row.proc.key), true);
      final force = ending.answer!.request!;
      expect(force.signal, Signal.force);
      expect(force.processes.single.pid, row.proc.pid);
      await ending.send(force);
      await until(Said.closed);
    });

    test('while a recorder runs, and then the recorder', () async {
      final folder = Directory.systemTemp.createTempSync('flexbar-test');
      addTearDown(() => folder.deleteSync(recursive: true));
      // Only the name is the one of a recorder. Nothing is recorded.
      final fake = '${folder.path}/gpu-screen-recorder';
      Link(fake).createSync('/usr/bin/sleep');
      final recorder = await start('echo ready; exec $fake 60');
      final other = await start('echo ready; exec sleep 60');
      await ending.send(EndRequest.of([other], Signal.end)!);
      await until(Said.closed);
      expect(source.reader.isAlive(other.proc.key), false);
      expect(source.reader.isAlive(recorder.proc.key), true);

      final row = TaskRow.of(
        (await source.read(Wanted.own)).processes!
            .firstWhere((p) => p.pid == recorder.proc.pid),
      );
      expect(row.name, 'gpu-screen-recorder');
      final request = EndRequest.of([row], Signal.end)!;
      expect(request.title, 'End gpu-screen-recorder?');
      await ending.send(request);
      await until(Said.closed);
      expect(source.reader.isAlive(recorder.proc.key), false);
    });

    test('one that holds the request back, as children of Denial do', () async {
      final row = await start(
        'echo ready; exec env --block-signal=INT,TERM sleep 60',
      );
      // It becomes another program a moment after it is ready.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await ending.send(EndRequest.of([row], Signal.end)!);
      await until(Said.stuck);
      expect(source.reader.isAlive(row.proc.key), true);
      await ending.send(ending.answer!.request!);
      await until(Said.closed);
    });

    test('one that ended before', () async {
      final row = await start('echo ready; exec sleep 60');
      started.single.kill(ProcessSignal.sigkill);
      await started.single.exitCode;
      await ending.send(EndRequest.of([row], Signal.end)!);
      expect(ending.answer!.said, Said.gone);
      expect(ending.answer!.title, 'That process had already ended');
    });

    test('pause and continue', () async {
      final row = await start('echo ready; exec sleep 60');
      String state() =>
          File('/proc/${row.proc.pid}/stat')
              .readAsStringSync()
              .split(') ')
              .last[0];
      // The kernel tells the process a moment later.
      Future<void> becomes(Matcher matcher) async {
        for (var i = 0; i < 100 && !matcher.matches(state(), {}); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(state(), matcher);
      }

      // It runs in the group of this test, as the parts of the desktop do in
      // the group of the shell, and those are never paused.
      expect(row.proc.care, Care.session);
      await ending.send(EndRequest.of([row], Signal.pause)!);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(state(), isNot('T'));

      final app = TaskRow.of(
        Proc(
          pid: row.proc.pid,
          start: row.proc.start,
          parent: row.proc.parent,
          owner: row.proc.owner,
          user: row.proc.user,
          name: row.proc.name,
          command: row.proc.command,
        ),
      );
      await ending.send(EndRequest.of([app], Signal.pause)!);
      await becomes(equals('T'));
      expect(ending.answer, null);
      await ending.send(EndRequest.of([app], Signal.resume)!);
      await becomes(isNot('T'));
    });

    test('what is asked, and what is left out', () {
      final app = TaskRow.app('a', 'Files', null, [_proc(5, 'files')]);
      final system = TaskRow.of(_proc(6, 'init', owner: Owner.system));
      final others = TaskRow.app(background, 'Background Services', null, [
        _proc(7, 'helper'),
      ]);
      final sound = TaskRow.of(_proc(8, 'pipewire', care: Care.service));
      final shell = TaskRow.of(_proc(9, 'denial', care: Care.session));
      expect(EndRequest.of([system, others], Signal.end), null);
      final quit = EndRequest.of([app, others], Signal.end)!;
      expect(quit.title, 'Quit Files?');
      expect(quit.left, contains('Background Services'));
      expect(quit.asks(wanted: false), false);
      expect(quit.asks(wanted: true), true);
      final both = EndRequest.of([sound, shell], Signal.end)!;
      expect(both.title, 'End your session?');
      expect(both.asks(wanted: false), true, reason: 'the desktop always asks');
      expect(EndRequest.of([shell], Signal.pause)!.forbidden, true);
      expect(EndRequest.of([app], Signal.pause)!.asks(wanted: true), false);
    });
  });

  group('Rows', () {
    final apps = AppIndex(const [_browser]);

    test('apps hold all their processes', () {
      final rows = appRows([
        _proc(5, 'browser', app: 'org.example.Browser', memory: 10, cpu: 0.1),
        _proc(6, 'tab', app: 'flatpak-org.example.Browser', memory: 5),
        _proc(7, 'tool', app: 'org.other.tool'),
        _proc(8, 'tray', app: 'org.other.Tray', service: true),
        _proc(9, 'shell'),
        _proc(10, 'theirs', owner: Owner.person),
      ], apps);
      expect(
        {for (final row in rows) row.name: row.processes.length},
        {'Example Browser': 2, 'Tool': 1, 'Background Services': 2},
      );
      final browser = rows.first;
      expect((browser.memory, browser.cpu, browser.canEnd), (15, 0.1, true));
      expect(rows.last.canEnd, false);
    });

    test('order, and rows that stay while they are held', () {
      final rows = [
        TaskRow.of(_proc(5, 'b', memory: 1)),
        TaskRow.of(_proc(6, 'a', memory: 9)),
        TaskRow.of(_proc(7, 'c', memory: 9)),
      ];
      List<String> names(TaskColumns columns, [Map<Object, int>? held]) => [
        for (final row in findRows(rows, '', rowOrder(columns, held))) row.name,
      ];
      const columns = TaskColumns();
      expect(names(columns), ['a', 'c', 'b']);
      expect(names(columns.sortBy(null)), ['a', 'b', 'c']);
      expect(names(columns.sortBy(null).sortBy(null)), ['c', 'b', 'a']);
      expect(names(columns, {rows[0].key: 0, rows[2].key: 1}), ['b', 'c', 'a']);
    });

    test('a tree keeps the parents of what was found', () {
      final all = [
        _proc(5, 'one', parent: 0),
        _proc(6, 'two', parent: 5),
        _proc(7, 'three', parent: 6),
        _proc(8, 'four', parent: 5),
      ];
      final order = rowOrder(const TaskColumns().sortBy(null));
      List<(String, int)> tree(
        String search, [
        Set<Object> closed = const {},
      ]) => [
        for (final row in treeRows(all, search, closed, order))
          (row.name, row.depth),
      ];
      expect(tree(''), [('one', 0), ('four', 1), ('two', 1), ('three', 2)]);
      expect(tree('', {all[1].key}), [('one', 0), ('four', 1), ('two', 1)]);
      expect(tree('three', {all[0].key}), [
        ('one', 0),
        ('two', 1),
        ('three', 2),
      ]);
    });

    test('search by name, number and command', () {
      final rows = [
        TaskRow.of(_proc(512, 'Editor')),
        TaskRow.of(_proc(5, 'x')),
      ];
      List<int> find(String text) => [
        for (final row in findRows(rows, text, rowOrder(const TaskColumns())))
          row.proc.pid,
      ];
      expect(find(' EDIT '), [512]);
      expect(find('5'), [5], reason: 'a whole number only');
      expect(find('/usr/bin/x'), [5]);
    });
  });

  group('Columns', () {
    test('come back as they were saved', () {
      final columns = const TaskColumns()
          .show(TaskColumn.pid, on: true)
          .move(TaskColumn.pid, TaskColumn.cpu)
          .resize(TaskColumn.cpu, 9999)
          .asLine(TaskColumn.memory, on: true)
          .sortBy(TaskColumn.cpu);
      final again = TaskColumns.of(columns.saved);
      expect(again.saved, columns.saved);
      expect(again.order.first, TaskColumn.pid);
      expect(again.width(TaskColumn.cpu), TaskColumn.most);
      expect((again.sort, again.down), (TaskColumn.cpu, true));
      expect(again.show(TaskColumn.cpu, on: false).sort, null);
    });
    test('take nothing unexpected', () {
      for (final bad in ['x', '[]', '{}', '{"order":3}']) {
        expect(TaskColumns.of(bad).saved, const TaskColumns().saved);
      }
    });
  });

  group('Place', () {
    const room = Rect.fromLTWH(10, 50, 1500, 900);
    test('the middle at first, and always whole in the room', () {
      expect(placeWindow(null, room).center, room.center);
      expect(
        placeWindow(const Rect.fromLTWH(5000, 5000, 3000, 100), room),
        Rect.fromLTWH(10, room.bottom - 488, 1500, 488),
      );
      const small = Rect.fromLTWH(0, 0, 500, 400);
      expect(placeWindow(null, small), small);
    });
    test('the other side stays when one is pulled', () {
      final from = placeWindow(null, room);
      final to = resizeWindow(
        from,
        (x: -1, y: 1),
        const Offset(900, 900),
        room,
      );
      expect((to.right, to.width), (from.right, 620));
      expect((to.top, to.bottom), (from.top, room.bottom));
    });
    test('is saved for each monitor', () {
      const places = {'DP-1': Rect.fromLTWH(1, 2, 700, 500)};
      expect(readPlaces(writePlaces(places)), places);
      expect(readPlaces('nonsense'), isEmpty);
    });
  });

  test('Numbers', () {
    expect(memorySize(0), '0 MB');
    expect(memorySize(1536 * 1024 * 1024), '1.5 GB');
    expect(memoryPair(2 << 30, 16 << 30), ('2', '16 GB'));
    expect(speed(null), '–');
    expect(speed(0), '0 B/s');
    expect(speed(2400000), '2.4 MB/s');
    expect(percent(0.123, places: 1), '12.3%');
    expect(spoken('2.4 MB/s'), '2.4 megabytes per second');
    expect(count(1, 'process', 'processes'), '1 process');
  });

  test('The program that reads answers from an isolate of its own', () async {
    final source = WorkerSource();
    final reading = await source.read(Wanted.own);
    expect(reading.processes!.any((p) => p.pid == pid), true);
    expect(await source.alive([(pid: pid, start: 1)]), isEmpty);
    await source.close();
  });
}
