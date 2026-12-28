// SPDX-License-Identifier: GPL-3.0-only
/// The actions of other plugins, found by their id. Nothing is imported from
/// those plugins, so each of them can be missing.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Opens the sidebar, or closes it when it is open.
const sidebarAction = 'licorice_nook_bar.toggle';

/// The names that actions had before Licorice Plugins, for who has not
/// updated the other plugin yet.
const _oldNames = {sidebarAction: 'denial_sidebar.toggle'};

Element? _found;

/// Denial keeps the actions of all plugins in this widget, beside the bar and
/// not above it. The search runs again only after the widget is gone.
ShellActionsBinding? _binding() {
  if (_found case final found? when found.mounted) {
    if (found.widget case final ShellActionsBinding binding) return binding;
  }
  _found = null;
  void visit(Element element) {
    if (_found != null) return;
    if (element.widget is ShellActionsBinding) {
      _found = element;
    } else {
      element.visitChildren(visit);
    }
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return _found?.widget as ShellActionsBinding?;
}

ShellAction? shellAction(String id) {
  final actions = _binding()?.actions ?? const <ShellAction>[];
  for (final name in [id, ?_oldNames[id]]) {
    for (final action in actions) {
      if (action.id == name) return action;
    }
  }
  return null;
}

/// Runs an action as Denial does for a shortcut. An error in the other plugin
/// is reported and stays there.
void runShellAction(
  ShellAction action,
  ShellServices services,
  int? monitorId,
) {
  unawaited(
    Future<void>.sync(
      () => action.invoke(
        ShellActionContext(services: services, monitorId: monitorId),
      ),
    ).catchError((Object error, StackTrace stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'Flex Bar for Denial',
          context: ErrorDescription('invoking ${action.id}'),
        ),
      );
    }),
  );
}

/// Builds with an action, or with null while there is none. The bar can be
/// built before the actions are there, so this looks again after the frame.
class ShellActionBuilder extends StatefulWidget {
  const ShellActionBuilder({
    super.key,
    required this.id,
    required this.builder,
  });
  final String id;
  final Widget Function(BuildContext context, ShellAction? action) builder;

  @override
  State<ShellActionBuilder> createState() => _ShellActionBuilderState();
}

class _ShellActionBuilderState extends State<ShellActionBuilder> {
  ShellAction? _action;

  void _look() => SchedulerBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final now = shellAction(widget.id);
    if (now != _action) setState(() => _action = now);
  });

  @override
  void initState() {
    super.initState();
    _action = shellAction(widget.id);
    _look();
  }

  @override
  void didUpdateWidget(ShellActionBuilder old) {
    super.didUpdateWidget(old);
    _look();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _action);
}
