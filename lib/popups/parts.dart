// SPDX-License-Identifier: GPL-3.0-only
/// The parts that the popups share. All colors, the font and the round
/// corners come from Denial's theme.
library;

import 'package:denial_flutter_sdk/theme.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../colors.dart';
import '../modules/button.dart' show motion;
import '../smooth.dart';

class PopupLook {
  PopupLook._(this.theme, this.panel) : colors = panel?.ink ?? BarColors(theme);

  /// Inside of a [PanelGround] these are the colors of the Media panel.
  factory PopupLook.of(BuildContext context) {
    final theme = ShellTheme.of(context);
    return context.dependOnInheritedWidgetOfExactType<PanelGround>() == null
        ? _last[theme] ??= PopupLook._(theme, null)
        : PopupLook.ofPanel(theme);
  }

  factory PopupLook.ofPanel(ShellThemeData theme) =>
      _panel[theme] ??= PopupLook._(theme, PanelColors(theme));

  /// A popup asks many times for the same theme.
  static final _last = Expando<PopupLook>(), _panel = Expando<PopupLook>();

  /// Only in the Media panel.
  final PanelColors? panel;

  final ShellThemeData theme;
  final BarColors colors;

  TextStyle _style(double size, FontWeight weight, Color color) =>
      theme.text.base.copyWith(
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: 1.25,
        letterSpacing: 0,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
  late final TextStyle head = _style(17, FontWeight.w600, colors.text),
      title = _style(14, FontWeight.w600, colors.text),
      body = _style(13, FontWeight.w400, colors.text),
      note = _style(12, FontWeight.w400, colors.dim);

  double get card => theme.scaledRadius(17);
  double get row => theme.scaledRadius(13);
}

/// What is in it stands on the background of the Media panel.
class PanelGround extends InheritedWidget {
  const PanelGround({super.key, required super.child});

  @override
  bool updateShouldNotify(PanelGround old) => false;
}

/// Something to press, with the mouse, touch or the keyboard.
class Press extends StatefulWidget {
  const Press({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.radius,
    this.color,
    this.outlined = false,
    this.selected,
    this.toggled,
    this.expanded,
    this.autofocus = false,
    this.focusNode,
    this.change = 100,
  });
  final VoidCallback? onTap;
  final Widget child;

  /// In words, in place of the text inside.
  final String? label;
  final double? radius;
  final Color? color;

  /// A line in the accent around it.
  final bool outlined;
  final bool? selected, toggled, expanded;
  final bool autofocus;
  final FocusNode? focusNode;

  /// The milliseconds for another color or shape.
  final int change;

  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final on = widget.onTap != null;
    final base = widget.color;
    final label = widget.label;
    return Semantics(
      container: true,
      button: true,
      enabled: on,
      label: label,
      selected: widget.selected,
      toggled: widget.toggled,
      expanded: widget.expanded,
      child: FocusableActionDetector(
        enabled: on,
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: motion(context, widget.change),
            decoration: SmoothBox(
              borderRadius: BorderRadius.circular(widget.radius ?? look.row),
              color: on && _hovered
                  ? base == null
                        ? colors.hover
                        : Color.alphaBlend(colors.hover, base)
                  : base,
            ),
            // In front, so that the line takes no room and moves nothing.
            foregroundDecoration: SmoothBox(
              borderRadius: BorderRadius.circular(widget.radius ?? look.row),
              border: _focused || widget.outlined
                  ? Border.all(color: colors.ink, width: _focused ? 2 : 1)
                  : null,
            ),
            child: ExcludeSemantics(
              excluding: label != null,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of a popup, with what turns all of it on or off.
class PopupHead extends StatelessWidget {
  const PopupHead(this.title, {super.key, this.actions = const []});
  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 40,
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: PopupLook.of(context).head,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        ...actions,
      ],
    ),
  );
}

/// The name of a part of a popup.
class PopupLabel extends StatelessWidget {
  const PopupLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
    child: Text(text, style: PopupLook.of(context).note),
  );
}

class PopupPanel extends StatelessWidget {
  const PopupPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return DecoratedBox(
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(look.card),
        color: look.colors.card,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// One content in the place of another: it fades, and the room follows.
class PopupSwap extends StatelessWidget {
  const PopupSwap({super.key, required this.child});

  /// Another key is another content.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = motion(context, 240);
    if (time == Duration.zero) return child;
    return AnimatedSize(
      duration: time,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: time,
        switchInCurve: const Interval(0.2, 1),
        switchOutCurve: const Interval(0.5, 1),
        layoutBuilder: (now, before) => Stack(
          clipBehavior: Clip.none,
          children: [
            // The room is that of the new one from the start.
            for (final old in before)
              Positioned(
                key: old.key,
                left: 0,
                right: 0,
                top: 0,
                child: ExcludeFocus(
                  child: IgnorePointer(child: ExcludeSemantics(child: old)),
                ),
              ),
            ?now,
          ],
        ),
        child: child,
      ),
    );
  }
}

/// Takes the keyboard when it comes. The child with autofocus has it, and
/// without one it is on the whole, so that Escape and Tab work from there.
/// With [leave], Tab also goes on to what is around it.
class PopupFocus extends StatefulWidget {
  const PopupFocus({super.key, required this.child, this.leave = false});
  final Widget child;
  final bool leave;
  @override
  State<PopupFocus> createState() => _PopupFocusState();
}

class _PopupFocusState extends State<PopupFocus> {
  late final _scope = FocusScopeNode(
    debugLabel: 'Flex bar popup',
    traversalEdgeBehavior: widget.leave
        ? TraversalEdgeBehavior.parentScope
        : TraversalEdgeBehavior.closedLoop,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_scope.hasFocus) _scope.requestFocus();
    });
  }

  @override
  void dispose() {
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FocusScope(node: _scope, child: widget.child);
}

/// A row that acts as a button.
class PopupRow extends StatelessWidget {
  const PopupRow({
    super.key,
    required this.label,
    this.icon,
    this.leading,
    this.note,
    this.value,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.danger = false,
    this.height = 48,
    this.autofocus = false,
  });

  final IconData? icon;
  final Widget? leading, trailing;
  final String label;
  final String? note, value;
  final VoidCallback? onTap;
  final bool selected, danger, autofocus;
  final double height;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final off = onTap == null && trailing == null && value == null;
    final color = danger
        ? colors.error
        : off
        ? colors.dim
        : colors.text;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          children: [
            if (leading != null || icon != null) ...[
              if (leading != null)
                leading!
              else
                Icon(icon, size: 18, color: selected ? colors.ink : color),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: look.body.copyWith(
                      color: color,
                      fontWeight: selected ? FontWeight.w600 : null,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (note != null) Text(note!, style: look.note),
                ],
              ),
            ),
            if (value != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: Text(
                    value!,
                    style: look.note,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            if (trailing != null)
              Padding(padding: const EdgeInsets.only(left: 8), child: trailing),
          ],
        ),
      ),
    );
    final background = selected ? colors.tint : null;
    if (onTap == null) {
      return DecoratedBox(
        decoration: SmoothBox(
          borderRadius: BorderRadius.circular(look.row),
          color: background,
        ),
        child: row,
      );
    }
    return Press(
      onTap: onTap,
      color: background,
      autofocus: autofocus,
      selected: selected ? true : null,
      child: row,
    );
  }
}

/// A button with a text. The [main] one has the accent color.
class PopupButton extends StatelessWidget {
  const PopupButton(
    this.text, {
    super.key,
    required this.onTap,
    this.icon,
    this.main = false,
    this.autofocus = false,
  });
  final String text;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool main, autofocus;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final on = onTap != null;
    final ink = main && on ? colors.onMark : (on ? colors.text : colors.dim);
    return Press(
      onTap: onTap,
      autofocus: autofocus,
      color: main && on ? colors.mark : colors.block,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: ink),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  text,
                  style: look.body.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PopupIconButton extends StatelessWidget {
  const PopupIconButton(
    this.icon,
    this.label, {
    super.key,
    required this.onTap,
    this.size = 40,
    this.iconSize = 18,
    this.main = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size, iconSize;
  final bool main;

  @override
  Widget build(BuildContext context) {
    final colors = PopupLook.of(context).colors, on = onTap != null;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 500),
      child: Press(
        onTap: onTap,
        label: label,
        color: main ? colors.mark : null,
        radius: main ? size / 2 : null,
        child: SizedBox.square(
          dimension: size,
          child: Icon(
            icon,
            size: iconSize,
            color: main
                ? colors.onMark
                : on
                ? colors.text
                : colors.text.withValues(alpha: 0.38),
          ),
        ),
      ),
    );
  }
}

/// A switch. The knob also moves and changes size, so that color is not the
/// only sign.
class PopupSwitch extends StatelessWidget {
  const PopupSwitch({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
  });
  final bool value;
  final String label;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = PopupLook.of(context).colors;
    return Press(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      label: label,
      toggled: value,
      child: Opacity(
        opacity: onChanged == null ? 0.5 : 1,
        child: SizedBox(
          width: 52,
          height: 40,
          child: Center(
            child: AnimatedContainer(
              duration: motion(context, 150),
              width: 40,
              height: 24,
              padding: EdgeInsets.all(value ? 3 : 5),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              decoration: SmoothBox(
                borderRadius: BorderRadius.circular(12),
                color: value ? colors.mark : null,
                border: value
                    ? null
                    : Border.all(color: colors.dim, width: 1.5),
              ),
              child: AspectRatio(
                aspectRatio: 1,
                child: DecoratedBox(
                  decoration: SmoothBox(
                    borderRadius: BorderRadius.circular(9),
                    color: value ? colors.onMark : colors.dim,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class PopupSlider extends StatelessWidget {
  const PopupSlider({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.onDone,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.text,
    this.ticks = false,
  });

  /// Marks each value.
  final bool ticks;
  final double value, min, max;
  final int? divisions;
  final String label;
  final String Function(double)? text;
  final ValueChanged<double>? onChanged, onDone;

  @override
  Widget build(BuildContext context) {
    final colors = PopupLook.of(context).colors;
    return SizedBox(
      height: 40,
      child: SliderTheme(
        data: SliderThemeData(
          trackHeight: 6,
          activeTrackColor: colors.ink,
          inactiveTrackColor: colors.text.withValues(alpha: 0.2),
          thumbColor: colors.ink,
          disabledActiveTrackColor: colors.dim,
          disabledInactiveTrackColor: colors.text.withValues(alpha: 0.12),
          disabledThumbColor: colors.dim,
          overlayColor: colors.open,
          activeTickMarkColor: ticks ? colors.onMark : Colors.transparent,
          inactiveTickMarkColor: ticks ? colors.dim : Colors.transparent,
          thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: 8,
            elevation: 0,
            pressedElevation: 0,
          ),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: MergeSemantics(
          child: Semantics(
            label: label,
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
              onChangeEnd: onDone,
              semanticFormatterCallback:
                  text ?? (value) => '${(value * 100).round()}%',
            ),
          ),
        ),
      ),
    );
  }
}

/// One of a few choices.
class PopupChoice<T> extends StatelessWidget {
  const PopupChoice({
    super.key,
    required this.values,
    required this.value,
    required this.onChanged,
    this.mark,
    this.lead,
    this.columns = 0,
  });

  /// Each value with its name.
  final Map<T, String> values;
  final T value;
  final ValueChanged<T> onChanged;

  /// A small drawing over the name.
  final Widget Function(T value, Color color)? mark;

  /// A small icon before the name, for some of them.
  final Widget? Function(T value, Color color)? lead;

  /// The most in a row, each name on one line. With less of them the rest of
  /// the row is empty. Zero is one row for all.
  final int columns;

  Widget _name(PopupLook look, String name, bool chosen) => Text(
    name,
    textAlign: TextAlign.center,
    maxLines: columns > 0 ? 1 : 2,
    style: look.note.copyWith(
      color: mark != null && chosen ? look.colors.ink : look.colors.text,
      fontWeight: chosen ? FontWeight.w600 : null,
    ),
  );

  Widget _label(PopupLook look, T key, String name) {
    final chosen = key == value, text = _name(look, name, chosen);
    final icon = lead?.call(key, chosen ? look.colors.ink : look.colors.text);
    final line = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[icon, const SizedBox(width: 4)],
        columns > 0 ? text : Flexible(child: text),
      ],
    );
    // A long name keeps to its line.
    return columns > 0 ? FittedBox(fit: BoxFit.scaleDown, child: line) : line;
  }

  @override
  Widget build(BuildContext context) {
    if (columns > 0 && values.length > columns) {
      final all = values.entries.toList();
      return Column(
        children: [
          for (var i = 0; i < all.length; i += columns) ...[
            if (i > 0) const SizedBox(height: 4),
            PopupChoice(
              values: Map.fromEntries(all.skip(i).take(columns)),
              value: value,
              onChanged: onChanged,
              mark: mark,
              lead: lead,
              columns: columns,
            ),
          ],
        ],
      );
    }
    final look = PopupLook.of(context), colors = look.colors;
    // All as high as the one with the longest name.
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, MapEntry(:key, value: name)) in values.entries.indexed)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 4),
                child: Press(
                  onTap: () => onChanged(key),
                  label: name,
                  selected: key == value,
                  color: key == value ? colors.tint : colors.card,
                  outlined: mark != null && key == value,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 40),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 7,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (mark != null) ...[
                            mark!(key, key == value ? colors.ink : colors.dim),
                            const SizedBox(height: 5),
                          ],
                          _label(look, key, name),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          for (var i = values.length; i < columns; i++)
            const Expanded(child: Padding(padding: EdgeInsets.only(left: 4))),
        ],
      ),
    );
  }
}

/// A few short words in one line, of which one is chosen.
class PopupSegments<T> extends StatelessWidget {
  const PopupSegments({
    super.key,
    required this.values,
    required this.value,
    required this.onChanged,
  });
  final Map<T, String> values;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    return DecoratedBox(
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(look.row),
        color: colors.card,
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            for (final MapEntry(:key, value: name) in values.entries)
              Expanded(
                // Longer words get more of the line.
                flex: 6 + name.length,
                child: Press(
                  onTap: () => onChanged(key),
                  label: name,
                  selected: key == value,
                  color: key == value ? colors.mark : null,
                  radius: look.row - 3,
                  child: SizedBox(
                    height: 34,
                    child: Center(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: look.body.copyWith(
                          color: key == value ? colors.onMark : null,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Words to press, without a background.
class PopupLink extends StatelessWidget {
  const PopupLink(
    this.text, {
    super.key,
    required this.onTap,
    this.icon,
    this.trailing,
  });
  final String text;
  final IconData? icon, trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), on = onTap != null;
    final color = on
        ? look.colors.ink
        : look.colors.text.withValues(alpha: 0.38);
    return Press(
      onTap: onTap,
      child: SizedBox(
        height: 40,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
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
              if (trailing != null) ...[
                const SizedBox(width: 6),
                Icon(trailing, size: 18, color: color),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A name with a switch. A press on the name turns it too.
class PopupSetting extends StatelessWidget {
  const PopupSetting({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.note,
  });
  final String label;
  final String? note;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), onChanged = this.onChanged;
    return Row(
      children: [
        Expanded(
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onChanged == null ? null : () => onChanged(!value),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 40),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: look.body),
                    if (note != null) Text(note!, style: look.note),
                  ],
                ),
              ),
            ),
          ),
        ),
        PopupSwitch(
          value: value,
          label: note == null ? label : '$label, $note',
          onChanged: onChanged,
        ),
      ],
    );
  }
}

/// A name, a slider and its value.
class PopupLevel extends StatelessWidget {
  const PopupLevel({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.text,
    required this.onChanged,
    this.onDone,
    this.ticks = false,
  });
  final String label;
  final double value, min, max, step;
  final String Function(double) text;
  final ValueChanged<double>? onChanged, onDone;
  final bool ticks;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 92,
        child: ExcludeSemantics(
          child: Text(label, style: PopupLook.of(context).body),
        ),
      ),
      Expanded(
        child: PopupSlider(
          value: value,
          min: min,
          max: max,
          divisions: ((max - min) / step).round(),
          label: label,
          text: text,
          ticks: ticks,
          onChanged: onChanged,
          onDone: onDone,
        ),
      ),
      SizedBox(
        width: 50,
        child: ExcludeSemantics(
          child: Text(
            text(value),
            textAlign: TextAlign.end,
            style: PopupLook.of(context).body,
          ),
        ),
      ),
    ],
  );
}

/// Something that went wrong, in words.
class PopupError extends StatelessWidget {
  const PopupError(this.text, {super.key, this.onClose});
  final String text;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: look.colors.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: look.note.copyWith(color: look.colors.error),
              ),
            ),
            if (onClose != null)
              PopupIconButton(Icons.close_rounded, 'Dismiss', onTap: onClose),
          ],
        ),
      ),
    );
  }
}

/// A text field with the look of the popups.
class PopupField extends StatelessWidget {
  const PopupField({
    super.key,
    required this.controller,
    required this.label,
    required this.onSubmitted,
    this.secret = false,
  });
  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onSubmitted;
  final bool secret;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(look.row),
      borderSide: BorderSide(color: color, width: width),
    );
    return TextField(
      controller: controller,
      autofocus: true,
      obscureText: secret,
      enableSuggestions: !secret,
      autocorrect: false,
      style: look.body,
      cursorColor: colors.ink,
      inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: look.note,
        isDense: true,
        enabledBorder: border(colors.dim, 1),
        focusedBorder: border(colors.ink, 1.5),
      ),
    );
  }
}
