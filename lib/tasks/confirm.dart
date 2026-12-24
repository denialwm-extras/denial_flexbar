// SPDX-License-Identifier: GPL-3.0-only
/// What opens over the Task Manager: a menu, and the question before
/// something ends. SPEC 23.6.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/parts.dart';
import '../smooth.dart';
import 'ending.dart';
import 'model.dart';
import 'parts.dart';

/// A surface for a menu. It has the keyboard, and the arrows go through it.
class MenuBox extends StatelessWidget {
  const MenuBox({super.key, required this.child});
  final WidgetBuilder child;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    void go({required bool next}) {
      final node = FocusManager.instance.primaryFocus;
      next ? node?.nextFocus() : node?.previousFocus();
    }

    return PopupFocus(
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              go(next: true),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              go(next: false),
        },
        child: DecoratedBox(
          decoration: SmoothBox(
            borderRadius: BorderRadius.circular(look.card),
            color: Color.alphaBlend(colors.block, colors.surface),
            border: Border.all(color: colors.line),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(6),
            child: Builder(builder: child),
          ),
        ),
      ),
    );
  }
}

/// A line of a menu.
class MenuItem extends StatelessWidget {
  const MenuItem(
    this.label, {
    super.key,
    required this.onTap,
    this.icon,
    this.note,
    this.hint,
    this.end,
    this.on = false,
    this.autofocus = false,
  });
  final String label;

  /// Below the label, and at the end of the line.
  final String? note, hint;
  final IconData? icon, end;
  final VoidCallback? onTap;
  final bool on, autofocus;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final ink = onTap == null
        ? colors.text.withValues(alpha: 0.38)
        : colors.text;
    return Press(
      onTap: onTap,
      autofocus: autofocus,
      color: on ? colors.tint : null,
      selected: on ? true : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: note == null ? 36 : 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: ink),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: look.body.copyWith(color: ink)),
                    if (note != null) Text(note!, style: look.note),
                  ],
                ),
              ),
              if (hint != null) Text(hint!, style: look.note),
              if (end ?? (on ? Icons.check_rounded : null) case final mark?)
                Icon(mark, size: 18, color: on ? colors.ink : colors.dim),
            ],
          ),
        ),
      ),
    );
  }
}

class MenuLine extends StatelessWidget {
  const MenuLine({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
    child: SizedBox(
      height: 1,
      child: ColoredBox(color: PopupLook.of(context).colors.line),
    ),
  );
}

class ConfirmBox extends StatefulWidget {
  const ConfirmBox({super.key, required this.request, required this.onAnswer});
  final EndRequest request;
  final void Function({required bool yes, bool never}) onAnswer;

  @override
  State<ConfirmBox> createState() => _ConfirmBoxState();
}

class _ConfirmBoxState extends State<ConfirmBox> {
  bool _never = false;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final request = widget.request;
    // The desktop and its services are always asked for.
    final canStop = request.ends && request.care == Care.none;
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: request.title,
      child: PopupFocus(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: DecoratedBox(
              decoration: SmoothBox(
                borderRadius: BorderRadius.circular(
                  look.theme.scaledRadius(19),
                ),
                color: Color.alphaBlend(colors.card, colors.surface),
                border: Border.all(color: colors.line),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(request.title, style: look.head),
                    const SizedBox(height: 6),
                    Text(
                      request.text,
                      style: look.body.copyWith(color: colors.dim),
                    ),
                    const SizedBox(height: 14),
                    PopupPanel(
                      padding: EdgeInsets.zero,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 200),
                        child: ListView.builder(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          itemCount: request.targets.length,
                          itemExtent: 40,
                          itemBuilder: (context, i) =>
                              _target(look, request.targets[i]),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (request.left case final left?) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            size: 16,
                            color: colors.dim,
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(left, style: look.note)),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (canStop) ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Press(
                          onTap: () => setState(() => _never = !_never),
                          toggled: _never,
                          label: 'Do not ask again',
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(0, 6, 8, 6),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _never
                                      ? Icons.check_box_rounded
                                      : Icons.check_box_outline_blank_rounded,
                                  size: 22,
                                  color: _never ? colors.ink : colors.dim,
                                ),
                                const SizedBox(width: 10),
                                Text('Do not ask again', style: look.body),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        PopupButton(
                          'Cancel',
                          autofocus: true,
                          onTap: () => widget.onAnswer(yes: false),
                        ),
                        DangerButton(
                          request.button,
                          onTap: () =>
                              widget.onAnswer(yes: true, never: _never),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _target(PopupLook look, EndTarget target) {
    final careful = target.processes.any((proc) => proc.care != Care.none);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          AppPicture(
            target.icon,
            size: 18,
            other: careful ? Icons.warning_amber_rounded : Icons.memory_rounded,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              target.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: look.body,
            ),
          ),
          Text(target.note, style: look.note),
        ],
      ),
    );
  }
}
