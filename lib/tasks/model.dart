// SPDX-License-Identifier: GPL-3.0-only
/// What the Task Manager knows after one reading. All of it can be sent from
/// one isolate to another.
library;

import 'dart:typed_data';

/// Whose process it is.
enum Owner { own, person, system }

/// How careful one has to be with a process.
enum Care {
  none,

  /// Without it the desktop closes.
  session,

  /// The sound, the messages between apps and the portals.
  service,
}

/// One process. The id alone is not enough: Linux uses it again.
typedef ProcessKey = ({int pid, int start});

class Proc {
  const Proc({
    required this.pid,
    required this.start,
    required this.parent,
    required this.owner,
    required this.user,
    required this.name,
    this.command = '',
    this.app = '',
    this.service = false,
    this.care = Care.none,
    this.cpu,
    this.memory = 0,
    this.read,
    this.write,
    this.gpu,
    this.started,
  });
  final int pid, parent;

  /// In ticks since the computer started.
  final int start;
  final Owner owner;
  final String user, name, command;

  /// The id of the app from its control group, or nothing for a process that
  /// belongs to none. With [service] it is one only if such an app is
  /// installed.
  final String app;
  final bool service;
  final Care care;

  /// The share of the whole computer, or null before the second reading.
  final double? cpu;

  /// Bytes that only this process has.
  final int memory;

  /// Bytes per second. Null where Linux does not let us read.
  final double? read, write;
  final double? gpu;
  final DateTime? started;

  ProcessKey get key => (pid: pid, start: start);
  bool get canEnd => owner == Owner.own && pid > 1;
}

class DiskUse {
  const DiskUse(this.name, this.used, this.total, this.share);
  final String name;
  final int used, total;

  /// From 0 to 1, of what a person can use.
  final double share;
}

class NetUse {
  const NetUse(this.name, this.down, this.up);
  final String name;

  /// Bytes per second, or null before the second reading.
  final double? down, up;
}

/// The memory and the model of a graphics card. Its load comes from Denial.
class CardUse {
  const CardUse(this.id, {this.model, this.used, this.total});
  final String id;
  final String? model;
  final int? used, total;
}

class SystemUse {
  const SystemUse({
    this.cpu,
    this.cores,
    this.hertz,
    this.memoryUsed = 0,
    this.memoryTotal = 0,
    this.swapUsed = 0,
    this.swapTotal = 0,
    this.disks = const [],
    this.nets = const [],
    this.cards = const [],
  });
  final double? cpu;
  final Float32List? cores;
  final double? hertz;
  final int memoryUsed, memoryTotal, swapUsed, swapTotal;
  final List<DiskUse> disks;
  final List<NetUse> nets;
  final List<CardUse> cards;
}

/// Which processes a page needs.
enum Wanted { none, own, all }

class Reading {
  const Reading({required this.system, this.processes, this.tellsGpu = false});
  final SystemUse system;

  /// Null when nobody asked for them, or when they could not be read.
  final List<Proc>? processes;

  /// Whether the driver says what each process uses of the graphics card.
  final bool tellsGpu;
}

enum SignalResult {
  sent,

  /// It had ended before, or another process has its number now.
  gone,
  denied,
}
