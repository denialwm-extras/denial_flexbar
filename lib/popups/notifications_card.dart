// SPDX-License-Identifier: GPL-3.0-only
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/popup.dart';
import 'parts.dart';

class NotificationsCard extends ConsumerStatefulWidget {
  const NotificationsCard({super.key});
  @override
  ConsumerState<NotificationsCard> createState() => _NotificationsCardState();
}

class _NotificationsCardState extends ConsumerState<NotificationsCard> {
  /// The ones that were new when this opened. They count as read from then
  /// on, and stay marked here.
  late final Set<int> _new = {
    for (final record in ref.read(desktopNotificationsProvider).history)
      if (record.unread) record.notification.id,
  };

  @override
  void initState() {
    super.initState();
    _new.length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(desktopNotificationsProvider.notifier).markAllRead();
      }
    });
  }

  /// The text without the few tags that a notification can have.
  static String _plain(String text) => text
      .replaceAll(RegExp('<[^>]*>'), '')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .trim();

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(desktopNotificationsProvider);
    final controller = ref.read(desktopNotificationsProvider.notifier);
    final services = ShellServicesScope.of(context);
    final look = PopupLook.of(context), colors = look.colors;
    final silent = state.doNotDisturb;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupHead(
          'Notifications',
          actions: [
            PopupIconButton(
              Icons.clear_all_rounded,
              'Clear all',
              onTap: state.history.isEmpty ? null : controller.clearAll,
            ),
          ],
        ),
        PopupRow(
          icon: silent
              ? Icons.notifications_off_rounded
              : Icons.notifications_none_rounded,
          label: 'Do not disturb',
          trailing: PopupSwitch(
            value: silent,
            label: 'Do not disturb',
            onChanged: controller.setDoNotDisturb,
          ),
        ),
        if (state.history.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No notifications',
              style: look.note,
              textAlign: TextAlign.center,
            ),
          ),
        for (final record in state.history)
          Padding(
            key: ValueKey(record.notification.id),
            padding: const EdgeInsets.only(top: 8),
            child: Stack(
              children: [
                Press(
                  onTap: () {
                    if (controller.invokeDefaultAction(
                      record.notification.id,
                    )) {
                      barPopup.close();
                    }
                  },
                  color: colors.card,
                  radius: look.card,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 44, 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox.square(
                          dimension: 24,
                          child: services.buildApplicationIcon(
                            context,
                            record.notification.desktopEntry.isEmpty
                                ? record.notification.appName
                                : record.notification.desktopEntry,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _new.contains(record.notification.id)
                                    ? '${record.notification.appName} · New'
                                    : record.notification.appName,
                                style: look.note,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                _plain(record.notification.summary),
                                style: look.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (record.notification.body.isNotEmpty)
                                Text(
                                  _plain(record.notification.body),
                                  style: look.body,
                                  maxLines: 4,
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 2,
                  right: 2,
                  child: PopupIconButton(
                    Icons.close_rounded,
                    'Remove',
                    onTap: () =>
                        controller.dismissFromHistory(record.notification.id),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
