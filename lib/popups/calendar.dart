// SPDX-License-Identifier: GPL-3.0-only
/// The time with the week, and the month, for the Media panel. They read no
/// agenda, and the days only inform.
library;

import 'package:denial_flutter_sdk/environment.dart';
import 'package:denial_flutter_sdk/localization.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../modules/button.dart';
import '../panel_model.dart';
import '../smooth.dart';
import 'parts.dart';
import 'updates_card.dart' show blockScale;

/// The day, the month and the year in the language of the system.
String dateWithYear(BuildContext context, DateTime date) {
  final l10n = context.l10n;
  final day = localizedLongDate(context, date)
      .replaceFirst(localizedWeekday(l10n, date.weekday), '')
      .replaceAll(RegExp(r'^[\s,،、.]+|[\s,،、.]+$'), '');
  final language = l10n.localeName.split('_').first;
  return switch (language) {
    // "December 23, 2026", but "23 December 2026".
    'en' when !day.startsWith(RegExp('[0-9]')) => '$day, ${date.year}',
    'zh' || 'ja' => '${date.year}年$day',
    'ko' => '${date.year}년 $day',
    _ => '$day ${date.year}',
  };
}

/// The first day of the week here.
int _first(WidgetRef ref) => firstWeekday(
  ref.watch(shellSettingsProvider.select(weekStartOption.read)),
  ref.watch(startupEnvironmentProvider).values,
);

/// The time, with the days around today or with the date in words.
class TimeBlock extends ConsumerWidget {
  const TimeBlock({
    super.key,
    required this.content,
    required this.open,
    required this.onMonth,
    this.narrow = false,
  });
  final PanelContent content;

  /// The month shows, so the week has nothing to add.
  final bool open;
  final bool narrow;

  /// Null when the month cannot be opened or closed here.
  final VoidCallback? onMonth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    final services = ShellServicesScope.of(context);
    final now = ref.watch(services.clock).value ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final week = content.calendar && !(open && (content.date || content.time));
    final arrow = open ? 'Show the week' : 'Show the month';
    return Row(
      children: [
        if (content.time) ...[
          Text(
            services.strings(context).time(now),
            style: look.head.copyWith(
              fontSize: narrow ? 28 : 38,
              fontWeight: FontWeight.w500,
              height: 1,
            ),
            maxLines: 1,
          ),
          const SizedBox(width: 14),
        ],
        Expanded(
          child: AnimatedSwitcher(
            duration: motion(context, 240),
            layoutBuilder: (now, before) => Stack(
              alignment: AlignmentDirectional.centerStart,
              children: [
                for (final old in before) ExcludeSemantics(child: old),
                ?now,
              ],
            ),
            child: week
                ? _Week(today: today, first: _first(ref))
                : content.date
                ? Column(
                    key: const ValueKey('date'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        localizedWeekday(context.l10n, now.weekday),
                        style: look.title.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        dateWithYear(context, now),
                        style: look.body.copyWith(color: colors.dim),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ),
        if (onMonth != null)
          Tooltip(
            message: arrow,
            excludeFromSemantics: true,
            waitDuration: const Duration(milliseconds: 500),
            child: Press(
              onTap: onMonth,
              label: arrow,
              child: SizedBox.square(
                dimension: 32,
                child: Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 22,
                  color: colors.text,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

String _short(BuildContext context, int weekday) =>
    localizedShortWeekday(context.l10n, weekday).replaceAll('.', '');

class _Week extends StatelessWidget {
  const _Week({required this.today, required this.first});
  final DateTime today;
  final int first;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final scale = blockScale(context);
    Widget cell(DateTime day) {
      final now = day == today;
      return Center(
        child: SizedBox(
          width: 40 * scale,
          height: 56 * scale,
          child: DecoratedBox(
            decoration: SmoothBox(
              borderRadius: BorderRadius.circular(look.theme.scaledRadius(14)),
              color: now ? colors.mark : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _short(context, day.weekday),
                    style: look.note.copyWith(
                      fontSize: 11,
                      color: now ? colors.onMark : null,
                    ),
                    maxLines: 1,
                  ),
                ),
                Text(
                  '${day.day}',
                  style: look.title.copyWith(
                    fontSize: 16,
                    color: now ? colors.onMark : null,
                    fontWeight: now ? FontWeight.w700 : FontWeight.w500,
                  ),
                  maxLines: 1,
                  softWrap: false,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      label: 'Today is ${dateWithYear(context, today)}',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (final day in weekDays(today, first))
              Expanded(child: cell(day)),
          ],
        ),
      ),
    );
  }
}

/// A month, with [row] as the height of a week.
class MonthView extends ConsumerWidget {
  const MonthView({super.key, required this.row});
  final double row;

  /// As wide as it gets.
  static const width = 490.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Month(
    row: row,
    today: ref.watch(
      ShellServicesScope.of(context).clock.select((now) {
        final time = now.value ?? DateTime.now();
        return DateTime(time.year, time.month, time.day);
      }),
    ),
    first: _first(ref),
  );
}

class _Month extends StatefulWidget {
  const _Month({required this.today, required this.first, required this.row});
  final DateTime today;
  final int first;
  final double row;
  @override
  State<_Month> createState() => _MonthState();
}

class _MonthState extends State<_Month> {
  /// Months from this one.
  var _away = 0;

  void _go(int months) => setState(() => _away += months);

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), l10n = context.l10n;
    final scale = blockScale(context);
    final month = DateTime(widget.today.year, widget.today.month + _away);
    final name = '${localizedMonth(l10n, month.month)} ${month.year}';
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _go(1),
      },
      child: StepArea(
        // Down is later, as in a list.
        onStep: (step) => _go(-step),
        onePerSwipe: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 34 * scale,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Press(
                        onTap: _away == 0 ? null : () => _go(-_away),
                        label: _away == 0 ? name : '$name. Back to today',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: Text(
                            name,
                            style: look.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ),
                  PopupIconButton(
                    Icons.chevron_left_rounded,
                    'Previous month',
                    size: 32,
                    iconSize: 22,
                    onTap: () => _go(-1),
                  ),
                  PopupIconButton(
                    Icons.chevron_right_rounded,
                    'Next month',
                    size: 32,
                    iconSize: 22,
                    onTap: () => _go(1),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 26 * scale,
              child: Row(
                children: [
                  for (var day = 0; day < 7; day++)
                    Expanded(
                      child: Center(
                        child: Text(
                          _short(context, (widget.first + day - 1) % 7 + 1),
                          style: look.note.copyWith(fontSize: 11),
                          maxLines: 1,
                          softWrap: false,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            AnimatedSwitcher(
              duration: motion(context, 150),
              child: _Days(
                key: ValueKey(month),
                month: month,
                today: widget.today,
                first: widget.first,
                row: widget.row,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Days extends StatelessWidget {
  const _Days({
    super.key,
    required this.month,
    required this.today,
    required this.first,
    required this.row,
  });
  final DateTime month, today;
  final int first;
  final double row;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final scale = blockScale(context);
    final days = calendarDays(month, first);
    final style = look.body.copyWith(height: 1);
    Widget cell(DateTime day) {
      final now = day == today;
      return Center(
        child: SizedBox.square(
          dimension: 28 * scale,
          child: DecoratedBox(
            decoration: SmoothBox(
              shape: BoxShape.circle,
              color: now ? colors.mark : null,
            ),
            child: Center(
              child: Text(
                '${day.day}',
                style: style.copyWith(
                  color: now
                      ? colors.onMark
                      : day.month == month.month
                      ? colors.text
                      : colors.dim.withValues(alpha: 0.55),
                  fontWeight: now ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      label: month.year == today.year && month.month == today.month
          ? 'Today is ${dateWithYear(context, today)}'
          : null,
      child: ExcludeSemantics(
        child: Column(
          children: [
            for (var week = 0; week < 6; week++)
              SizedBox(
                height: row * scale,
                child: Row(
                  children: [
                    for (final day in days.skip(week * 7).take(7))
                      Expanded(child: cell(day)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
