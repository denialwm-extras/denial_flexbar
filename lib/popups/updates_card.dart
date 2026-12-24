// SPDX-License-Identifier: GPL-3.0-only
/// How many packages can be updated, in the Media panel and in the popup of
/// the bar. The update itself runs in a terminal, where its command is seen.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../modules/button.dart' show motion;
import '../panel_model.dart';
import '../smooth.dart';
import '../state/popup.dart';
import '../state/updates.dart';
import 'parts.dart';

/// "today, 09:32", or null when nothing answered yet.
String? checkedWhen(DateTime? at, DateTime now, ShellStrings strings) {
  if (at == null) return null;
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  final day = switch (days) {
    0 => 'today',
    1 => 'yesterday',
    _ => strings.shortDate(at),
  };
  return '$day, ${strings.time(at)}';
}

String updateCount(int count) => count == 1 ? '1 update' : '$count updates';

/// The popup of the Updates item.
class UpdatesCard extends StatelessWidget {
  const UpdatesCard({super.key});

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: panelLetters,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const PopupHead('Updates'),
        const SizedBox(height: 8),
        SizedBox(
          height: 136 * blockScale(context),
          child: const UpdatesBlock(),
        ),
      ],
    ),
  );
}

/// Out of the way of the terminal, unless something else opened meanwhile.
void _leave(BuildContext context) {
  if (context.mounted) barPopup.close();
}

/// How much higher a block is with larger letters.
double blockScale(BuildContext context) =>
    (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(1.0, panelLetters);

enum _Tone { plain, dim, error }

class UpdatesBlock extends ConsumerWidget {
  const UpdatesBlock({super.key, this.slim = false});

  /// One row, for the panel.
  final bool slim;

  Widget _button(
    String text, {
    required VoidCallback onTap,
    IconData? icon,
    bool main = false,
  }) => slim
      ? _Pill(text, icon: icon, main: main, onTap: onTap)
      : PopupButton(text, icon: icon, main: main, onTap: onTap);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    final strings = ShellServicesScope.of(context).strings(context);
    final state = ref.watch(updatesProvider);
    final updates = ref.read(updatesProvider.notifier);
    final on = ref.watch(shellSettingsProvider.select(checkUpdatesOption.read));
    final usual =
        ref.watch(shellSettingsProvider.select(updatesEveryOption.read)) ==
        updatesEveryOption.initial;
    ref.watch(updateToolsProvider);
    final when = checkedWhen(state.checkedAt, DateTime.now(), strings);
    final last = when == null ? 'Not checked yet' : 'Last checked $when';
    final checked = when == null ? 'Not checked yet' : 'Checked $when';

    final (
      IconData icon,
      _Tone tone,
      String title,
      String note,
    ) = !on && state.phase != UpdatesPhase.terminal
        ? (
            Icons.system_update_alt_rounded,
            _Tone.dim,
            'Update checks are off',
            usual
                ? 'Checking uses the internet, every 6 hours.'
                : 'Checking uses the internet.',
          )
        : switch (state.phase) {
            UpdatesPhase.checking => (
              Icons.sync_rounded,
              _Tone.plain,
              'Checking for updates',
              last,
            ),
            UpdatesPhase.terminal => (
              Icons.terminal_rounded,
              _Tone.plain,
              'Open in the terminal',
              'This checks again when the terminal closes.',
            ),
            UpdatesPhase.idle => switch (state.problem) {
              UpdatesProblem.offline => (
                Icons.cloud_off_rounded,
                _Tone.dim,
                'You are offline',
                last,
              ),
              UpdatesProblem.busy => (
                Icons.sync_problem_rounded,
                _Tone.error,
                'Could not check',
                'Another program is using the package list.',
              ),
              UpdatesProblem.server => (
                Icons.sync_problem_rounded,
                _Tone.error,
                'Could not check',
                'The package servers did not answer.',
              ),
              UpdatesProblem.terminal => (
                Icons.sync_problem_rounded,
                _Tone.error,
                'Could not update',
                'No terminal opened. Choose one in the panel options.',
              ),
              UpdatesProblem.tool => (
                Icons.extension_off_rounded,
                _Tone.dim,
                'A tool is missing',
                'Install pacman-contrib to check here.',
              ),
              null => switch (state.total) {
                null => (
                  Icons.system_update_alt_rounded,
                  _Tone.dim,
                  'Not checked yet',
                  'Checking uses the internet.',
                ),
                _ when state.upToDate => (
                  Icons.check_circle_outline_rounded,
                  _Tone.plain,
                  'Up to date',
                  checked,
                ),
                0 => (
                  Icons.sync_problem_rounded,
                  _Tone.error,
                  'Not everything was checked',
                  checked,
                ),
                final count => (
                  Icons.system_update_alt_rounded,
                  _Tone.plain,
                  updateCount(count),
                  checked,
                ),
              },
            },
          };
    final idle = on && state.phase == UpdatesPhase.idle;
    final answered = idle && state.problem == null && state.total != null;
    void check() => unawaited(updates.check());
    final Widget? button = !on && state.phase != UpdatesPhase.terminal
        ? _button('Turn on', onTap: () => checkUpdatesOption.save(ref, true))
        : !idle
        ? null
        : answered
        ? state.total! > 0 && updates.canUpdate
              ? Tooltip(
                  message:
                      'Opens a terminal with the command. It starts when you '
                      'press Enter there.',
                  child: _button(
                    'Update',
                    icon: Icons.terminal_rounded,
                    main: true,
                    onTap: () => unawaited(
                      updates.update(onOpen: () => _leave(context)),
                    ),
                  ),
                )
              : null
        : _button(
            state.problem == UpdatesProblem.tool
                ? 'Check again'
                : state.problem == null
                ? 'Check now'
                : 'Try again',
            onTap: () => unawaited(updates.checkAgain()),
          );

    // For the ear, all of it at once.
    final words = !answered
        ? 'Updates. $title. $note'
        : 'Updates, ${state.upToDate ? 'up to date' : '${state.total} available'}'
              ', ${checked[0].toLowerCase()}${checked.substring(1)}';
    final color = switch (tone) {
      // An icon needs less contrast than text, and keeps more of the accent.
      _Tone.plain => slim ? colors.mark : colors.ink,
      _Tone.dim => colors.dim,
      _Tone.error => colors.error,
    };
    final turning = state.phase == UpdatesPhase.checking && on;
    if (slim) {
      String part(String name, int? count) =>
          count == null ? '$name could not be checked' : '$name $count';
      final parts = [
        part('System', state.system),
        if (state.aurAsked) part('AUR', state.aur),
      ].join(', ');
      return ConstrainedBox(
        constraints: BoxConstraints(minHeight: 40 * blockScale(context)),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                container: true,
                liveRegion: true,
                label: answered && !state.upToDate ? '$words. $parts' : words,
                excludeSemantics: true,
                child: Row(
                  children: [
                    _Icon(icon, color: color, turning: turning),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: look.title.copyWith(fontSize: 15),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            answered && !state.upToDate ? parts : note,
                            style: look.note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (answered)
              PopupIconButton(
                Icons.refresh_rounded,
                'Check for updates',
                size: 36,
                onTap: check,
              ),
            if (button != null) ...[const SizedBox(width: 4), button],
          ],
        ),
      );
    }

    Widget source(String name, int? count) => DecoratedBox(
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(look.theme.scaledRadius(13)),
        color: colors.card,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (count == null) ...[
              Icon(Icons.error_outline_rounded, size: 14, color: colors.error),
              const SizedBox(width: 5),
            ],
            Text(name, style: look.note),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                count == null ? 'could not check' : '$count',
                style: look.note.copyWith(
                  color: colors.text,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );

    return PopupPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: words,
                  excludeSemantics: true,
                  child: Row(
                    children: [
                      _Icon(icon, color: color, turning: turning),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: look.title.copyWith(fontSize: 15),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              note,
                              style: look.note,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (answered)
                PopupIconButton(
                  Icons.refresh_rounded,
                  'Check for updates',
                  size: 36,
                  onTap: check,
                ),
            ],
          ),
          const Spacer(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (answered) ...[
                      source('System', state.system),
                      if (state.aurAsked) source('AUR', state.aur),
                    ],
                  ],
                ),
              ),
              if (button != null) ...[const SizedBox(width: 8), button],
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.icon, required this.main, required this.onTap});
  final String text;
  final IconData? icon;
  final bool main;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final color = main ? colors.onMark : colors.text;
    return Press(
      onTap: onTap,
      radius: 20 * blockScale(context),
      color: main ? colors.mark : colors.block,
      child: SizedBox(
        height: 40 * blockScale(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: color),
                const SizedBox(width: 8),
              ],
              Text(
                text,
                style: look.body.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// It turns only while something is asked.
class _Icon extends StatefulWidget {
  const _Icon(this.icon, {required this.color, required this.turning});
  final IconData icon;
  final Color color;
  final bool turning;
  @override
  State<_Icon> createState() => _IconState();
}

class _IconState extends State<_Icon> with SingleTickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  void _follow() {
    final turning = widget.turning && motion(context, 1) > Duration.zero;
    if (turning == _turn.isAnimating) return;
    if (turning) {
      unawaited(_turn.repeat());
    } else {
      _turn
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(_Icon old) {
    super.didUpdateWidget(old);
    _follow();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RotationTransition(
    // The arrows of the icon point against the clock.
    turns: ReverseAnimation(_turn),
    child: Icon(widget.icon, size: 24, color: widget.color),
  );
}
