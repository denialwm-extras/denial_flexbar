// SPDX-License-Identifier: GPL-3.0-only
library;

import 'package:denial_flutter_sdk/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../layout_model.dart';
import '../look.dart';
import '../tasks/buddy.dart';
import '../tasks/manager.dart';
import 'button.dart';
import 'module.dart';
import 'status.dart' show iconLength;

/// Opens the Task Manager, or closes the one that has the keyboard.
class TasksModule extends BarModule {
  const TasksModule()
    : super('tasks', 'Task Manager', Icons.leaderboard_rounded, leave: 2);

  static const _opens = ItemChoice('opens', 'Opens on', {
    'last': 'Last page',
    'overview': 'Overview',
  }, note: 'It also opens from the bar menu and with a middle click on Usage.');

  static TaskPage? _page(BarEntry? entry) =>
      entry != null && _opens.of(entry) == 'overview'
      ? TaskPage.overview
      : null;

  @override
  Widget picture(double size, Color color) =>
      BuddyIcon(size: size, color: color);

  @override
  List<ItemOption> options(
    BuildContext context,
    WidgetRef ref,
    ShellServices services,
  ) => const [_opens];

  @override
  List<double> sizes(WidgetRef ref, BarScope scope, BarEntry entry) => [
    iconLength(scope.space),
  ];

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
    BarScope scope,
    BarEntry entry,
    int stage, {
    required bool joined,
  }) => ModuleButton(
    scope: scope,
    item: id,
    label: name,
    group: !joined,
    atPress: true,
    onTap: () => taskManager.toggle(scope.monitorId, page: _page(entry)),
    child: BuddyIcon(
      size: scope.space.bigIcon,
      color: scope.space.colors.text,
      around: edgePaint(scope.space),
    ),
  );

  @override
  BarRow row(WidgetRef ref, ShellServices services, ShellStrings strings) =>
      (value: null, open: () {});

  @override
  void openRow(
    BarRow row,
    ShellServices services,
    BarEntry? entry,
    int? monitorId,
  ) => taskManager.open(monitorId, page: _page(entry));
}
