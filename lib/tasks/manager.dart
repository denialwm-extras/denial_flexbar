// SPDX-License-Identifier: GPL-3.0-only
/// Whether the Task Manager is open, on which monitor, and what it saves.
/// There is one at a time.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:material_ui/material_ui.dart';

enum TaskPage {
  overview('Overview', Icons.dashboard_outlined),
  apps('Applications', Icons.apps_rounded),
  processes('Processes', Icons.list_alt_rounded),
  history('History', Icons.show_chart_rounded);

  const TaskPage(this.label, this.icon);
  final String label;
  final IconData icon;
  static TaskPage of(String name) => values.asNameMap()[name] ?? overview;
}

class TaskManager extends ChangeNotifier {
  bool _open = false, _focused = false;
  int? _monitor;

  /// Where it opens, or null for the last page.
  TaskPage? start;
  bool get isOpen => _open;

  /// Null is the main monitor.
  int? get monitorId => _monitor;

  /// Whether it has the keyboard.
  bool get focused => _focused;

  /// Opens it, or brings the one that is open here.
  void open(int? monitorId, {TaskPage? page}) {
    if (_open && _monitor == monitorId && _focused) return;
    if (!_open) start = page;
    _open = _focused = true;
    _monitor = monitorId;
    notifyListeners();
  }

  /// A click on the item: closes the one that has the keyboard.
  /// The press that starts the click is outside of the window and takes the
  /// keyboard from it, right after this. So this looks first and acts later.
  void toggle(int? monitorId, {TaskPage? page}) {
    final closes = _open && _focused && _monitor == monitorId;
    scheduleMicrotask(() => closes ? close() : open(monitorId, page: page));
  }

  void focus({required bool on}) {
    if (!_open || on == _focused) return;
    _focused = on;
    notifyListeners();
  }

  void close() {
    if (!_open) return;
    _open = _focused = false;
    notifyListeners();
  }
}

final taskManager = TaskManager();

const pageOption = ChoiceOption(
  'licorice_flexbar.tasks_page',
  initial: 'overview',
);

/// The names beside the icons of the pages.
const pageNamesOption = SwitchOption(
  'licorice_flexbar.tasks_wide',
  initial: true,
);
const askOption = SwitchOption('licorice_flexbar.tasks_ask', initial: true);
const treeOption = SwitchOption('licorice_flexbar.tasks_tree');
const eachCoreOption = SwitchOption('licorice_flexbar.tasks_each_core');
const cardOption = TextOption('licorice_flexbar.tasks_gpu');
