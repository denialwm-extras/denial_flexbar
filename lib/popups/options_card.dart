// SPDX-License-Identifier: GPL-3.0-only
/// What can be chosen for one item. The same card stands beside the bar and
/// inside Customize bar.
library;

import 'dart:math';

import 'package:denial_flutter_sdk/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../modules/items.dart';
import '../modules/module.dart';
import '../modules/workspaces.dart';
import '../options.dart';
import '../smooth.dart';
import '../state/history.dart';
import 'parts.dart';

/// Changes the layout as one step that Undo takes back.
void changeLayout(
  WidgetRef ref,
  BarLayout Function(BarLayout now) change, {
  Object? key,
}) => barHistory.change(
  ref,
  () => saveLayout(ref, change(ref.read(barLayoutProvider))),
  key: key,
);

class OptionsCard extends ConsumerWidget {
  const OptionsCard({super.key, required this.id, required this.onClose});
  final String id;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final module = barModule(id);
    final entry = ref.watch(barLayoutProvider.select((l) => l.entry(id)));
    if (module == null || entry == null) return const SizedBox.shrink();
    final look = PopupLook.of(context);
    final options = module.options(
      context,
      ref,
      ShellServicesScope.of(context),
    );
    final empty = module.isEmpty(entry, options);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupHead(
          module.name,
          actions: [
            PopupIconButton(Icons.close_rounded, 'Close', onTap: onClose),
          ],
        ),
        if (empty)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: PopupPanel(
                child: Text(
                  'Everything is off, so ${module.name} takes no space on the '
                  'bar. Find it again in Customize bar.',
                  style: look.body,
                ),
              ),
            ),
          ),
        OptionRows(
          id: id,
          entry: entry,
          options: options,
          size: !id.startsWith(spacerPrefix),
        ),
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            PopupLink(
              'Reset',
              onTap: entry.options.isEmpty
                  ? null
                  : () => changeLayout(ref, (l) => l.withoutOptions(id)),
            ),
            PopupLink(
              'Remove from bar',
              onTap: () {
                onClose();
                changeLayout(ref, (l) => l.remove(id));
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// What can be chosen for one item, without a title and without buttons.
class OptionRows extends ConsumerWidget {
  const OptionRows({
    super.key,
    required this.id,
    required this.entry,
    required this.options,
    this.size = false,
  });
  final String id;
  final BarEntry entry;
  final List<ItemOption> options;

  /// Also how large its content is, which every item can have.
  final bool size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), module = barModule(id)!;
    void save(String option, Object value, {bool slides = false}) =>
        changeLayout(
          ref,
          (layout) => switch (layout.entry(id)) {
            final now? => layout.withEntry(
              module.tidy(now.withOption(option, value), options),
            ),
            null => layout,
          },
          key: slides ? '$id.$option' : null,
        );

    // The word is there only once, and not over one or two switches.
    final short = options.every((o) => o is BarPart) && options.length < 3;
    final shows = options.any((o) => o is ItemChoice && o.label == 'Show');
    var heading = '';
    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(text, style: look.note.copyWith(color: look.colors.text)),
      ),
    );
    final rows = <Widget>[];
    for (final option in options) {
      if (option is BarPart && heading.isEmpty) {
        heading = 'Show';
        rows.add(shows || short ? const SizedBox(height: 6) : title(heading));
      }
      switch (option) {
        case ItemHeading():
          heading = option.label;
          rows.add(title(heading));
        case BarPart():
          rows.add(
            PopupSetting(
              key: ValueKey(option.id),
              label: option.label,
              note: option.note,
              value: option.of(entry),
              onChanged: (value) => save(option.id, value),
            ),
          );
        case ItemChoice():
          rows
            ..add(title(option.label))
            ..add(
              id == 'workspaces' && option.values.length > 3
                  ? _Looks(
                      entry: entry,
                      option: option,
                      onChanged: (value) => save(option.id, value),
                    )
                  : option.values.length > 1 &&
                        option.values.values.any((name) => name.length > 14)
                  ? NameList(
                      values: option.values,
                      value: option.of(entry),
                      onChanged: (value) => save(option.id, value),
                    )
                  : PopupSegments(
                      values: option.values,
                      value: option.of(entry),
                      onChanged: (value) => save(option.id, value),
                    ),
            );
          if (option.note case final note?) {
            rows.add(
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(note, style: look.note),
              ),
            );
          }
        case ItemLevel():
          rows.add(
            PopupLevel(
              key: ValueKey(option.id),
              label: option.label,
              value: option.of(entry),
              min: option.min,
              max: option.max,
              step: option.step,
              text: (value) => '${value.round()}${option.unit}',
              onChanged: (value) => save(option.id, value, slides: true),
              onDone: (_) => barHistory.endStep(),
            ),
          );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ...rows,
        if (size) ...[
          title(sizeOption.label),
          PopupSegments(
            values: sizeOption.values,
            value: sizeOption.of(entry),
            onChanged: (value) => save(sizeOption.id, value),
          ),
        ],
      ],
    );
  }
}

/// Names that are too long to stand beside each other.
class NameList extends StatelessWidget {
  const NameList({
    super.key,
    required this.values,
    required this.value,
    required this.onChanged,
  });
  final Map<String, String> values;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final MapEntry(:key, value: name) in values.entries)
        PopupRow(
          icon: key == value
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_off_rounded,
          label: name,
          height: 40,
          selected: key == value,
          onTap: () => onChanged(key),
        ),
    ],
  );
}

/// The looks or the shapes of the desktops, each with a small drawing.
class _Looks extends StatelessWidget {
  const _Looks({
    required this.entry,
    required this.option,
    required this.onChanged,
  });
  final BarEntry entry;
  final ItemChoice option;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final all = option.values.entries, looks = option == DesktopLook.option;
    final across = looks ? 2 : 3;
    return Column(
      children: [
        for (var row = 0; row < all.length; row += across)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 4),
            child: PopupChoice<String>(
              values: Map.fromEntries(all.skip(row).take(across)),
              value: option.of(entry),
              onChanged: onChanged,
              mark: (name, color) => SizedBox(
                height: 24,
                child: _LookDrawing(
                  looks ? DesktopLook.values.byName(name) : .of(entry),
                  looks
                      ? desktopCorners(entry)
                      : (
                          shape: CornerShape.values.byName(name),
                          radius: desktopRadius.of(entry),
                        ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// An occupied, the current and an empty desktop.
class _LookDrawing extends StatelessWidget {
  const _LookDrawing(this.look, this.corners);
  final DesktopLook look;
  final Corners corners;

  @override
  Widget build(BuildContext context) {
    final style = PopupLook.of(context), colors = style.colors;
    // The bar is a little larger than this.
    double round(double across) => min(
      across / 2,
      cornerOf(look, corners, 24, style.theme) *
          (look == DesktopLook.marks ? 1 : 0.75),
    );
    final circle = corners.shape == CornerShape.circle;
    final wide = corners.shape == CornerShape.pill;
    Widget shape(
      double width,
      double height,
      double radius, {
      Color? color,
      Color? ring,
      Widget? child,
    }) => Container(
      width: width,
      height: height,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: SmoothBox(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: ring == null ? null : Border.all(color: ring, width: 1.5),
      ),
      child: child == null ? null : Center(child: child),
    );
    Text number(int n, {Color? color, bool bold = true}) => Text(
      '$n',
      textScaler: TextScaler.noScaling,
      style: style.note.copyWith(
        fontSize: 10,
        height: 1,
        color: color ?? colors.text,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      ),
    );
    Widget app(Color color) =>
        Icon(Icons.web_asset_rounded, size: 13, color: color);
    final full = Color.alphaBlend(
      colors.text.withValues(alpha: 0.22),
      colors.surface,
    );
    final apps = look == DesktopLook.apps;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: switch (look) {
        DesktopLook.numbers || DesktopLook.apps => [
          shape(
            17,
            17,
            round(17),
            color: full,
            child: apps ? app(colors.text) : number(1),
          ),
          shape(
            circle ? 21 : 26,
            circle ? 21 : 17,
            round(circle ? 21 : 17),
            color: colors.mark,
            child: apps ? app(colors.onMark) : number(2, color: colors.onMark),
          ),
          shape(12, 17, 0, child: number(3, bold: false)),
        ],
        DesktopLook.outlined => [
          for (final (i, size) in const [16.0, 19.0, 16.0].indexed)
            shape(
              i == 1 && wide ? 26 : size,
              size,
              round(size),
              color: switch (i) {
                0 => full,
                1 => colors.mark,
                _ => null,
              },
              ring: i == 2 ? colors.dim : null,
              child: number(
                i + 1,
                color: i == 1 ? colors.onMark : null,
                bold: i < 2,
              ),
            ),
        ],
        DesktopLook.marks => [
          for (final (i, size) in [8.0, circle ? 12.0 : 8.0, 8.0].indexed)
            shape(
              i == 1 && !circle ? 20 : size,
              size,
              round(size),
              color: switch (i) {
                0 => colors.text,
                1 => colors.mark,
                _ => null,
              },
              ring: i == 2 ? colors.dim : null,
            ),
        ],
      },
    );
  }
}
