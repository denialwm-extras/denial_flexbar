// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'parts.dart';

/// Lock, sleep, log out and the others. What closes apps asks first, here.
class SessionCard extends ConsumerStatefulWidget {
  const SessionCard({super.key, required this.onDone});
  final VoidCallback onDone;

  @override
  ConsumerState<SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends ConsumerState<SessionCard> {
  /// Keeps the provider until this card has taken back its own question.
  late final ProviderSubscription<SessionPowerState> _power;
  late final SessionPowerController _controller;

  /// The question that this card asked. Another panel can ask its own.
  SessionPowerAction? _asked;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _power = ProviderScope.containerOf(
      context,
      listen: false,
    ).listen(sessionPowerProvider, (_, _) {});
    _controller = ref.read(sessionPowerProvider.notifier);
  }

  @override
  void dispose() {
    final power = _power, asked = _asked, controller = _controller;
    // No provider can change while widgets leave.
    scheduleMicrotask(() {
      if (power.closed) return;
      if (asked != null && power.read().confirmationAction == asked) {
        controller.cancelConfirmation();
      }
      power.close();
    });
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _failed = false);
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    }
    if (!mounted) return;
    final state = ref.read(sessionPowerProvider);
    if (state.confirmationAction == null && state.error == null) {
      widget.onDone();
    }
  }

  void _request(SessionPowerAction action) {
    _asked = action.requiresConfirmation ? action : null;
    unawaited(_run(() => _controller.request(action)));
  }

  void _cancel() {
    _asked = null;
    _controller.cancelConfirmation();
  }

  static const _actions = {
    SessionPowerAction.lock: ('Lock', Icons.lock_outline_rounded),
    SessionPowerAction.suspend: ('Sleep', Icons.bedtime_outlined),
    SessionPowerAction.hibernate: ('Hibernate', Icons.ac_unit_rounded),
    SessionPowerAction.logout: ('Log out', Icons.logout_rounded),
    SessionPowerAction.restartDenial: ('Restart Denial', Icons.refresh_rounded),
    SessionPowerAction.reboot: ('Restart', Icons.restart_alt_rounded),
    SessionPowerAction.powerOff: (
      'Shut down',
      Icons.power_settings_new_rounded,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sessionPowerProvider);
    final question = state.confirmationAction, look = PopupLook.of(context);
    final error = _failed ? 'The action failed.' : state.error;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (question != null && question == _asked) ...[
          Text('${_actions[question]!.$1}?', style: look.head),
          const SizedBox(height: 4),
          Text(
            'Open apps will close. Unsaved work may be lost.',
            style: look.note,
          ),
          const SizedBox(height: 12),
          PopupButton(
            _actions[question]!.$1,
            onTap: state.busy
                ? null
                : () => unawaited(_run(_controller.confirm)),
            main: true,
          ),
          const SizedBox(height: 8),
          PopupButton(
            'Cancel',
            autofocus: true,
            onTap: state.busy ? null : _cancel,
          ),
        ] else
          for (final MapEntry(key: action, value: (label, icon))
              in _actions.entries)
            PopupRow(
              icon: icon,
              label: label,
              height: 44,
              danger:
                  action == SessionPowerAction.powerOff &&
                  state.availabilityFor(action).enabled,
              note: state.availabilityFor(action).unavailableReason,
              // One question at a time, also when another panel asks it.
              onTap:
                  !state.busy &&
                      question == null &&
                      state.availabilityFor(action).enabled
                  ? () => _request(action)
                  : null,
            ),
        if (error != null) PopupError(error),
      ],
    );
  }
}
