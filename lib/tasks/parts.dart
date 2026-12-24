// SPDX-License-Identifier: GPL-3.0-only
/// Small parts that the pages of the Task Manager share.
library;

import 'package:denial_flutter_sdk/services.dart';
import 'package:material_ui/material_ui.dart';

import '../popups/parts.dart';
import '../smooth.dart';

/// The icon of an app, or [other] for what is none.
class AppPicture extends StatelessWidget {
  const AppPicture(
    this.icon, {
    super.key,
    this.size = 20,
    this.other = Icons.settings_suggest_rounded,
  });
  final String? icon;
  final double size;
  final IconData other;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: icon == null
        ? Icon(other, size: size, color: PopupLook.of(context).colors.dim)
        : ShellServicesScope.of(context).buildApplicationIcon(context, icon!),
  );
}

/// A button for what cannot be taken back.
class DangerButton extends StatelessWidget {
  const DangerButton(this.text, {super.key, required this.onTap});
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    return Press(
      onTap: onTap,
      color: colors.error,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              text,
              style: look.body.copyWith(
                color: colors.surface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TaskCard extends StatelessWidget {
  const TaskCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius,
  });
  final Widget child;
  final EdgeInsets padding;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return DecoratedBox(
      decoration: SmoothBox(
        borderRadius: BorderRadius.circular(radius ?? look.card),
        color: look.colors.card,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A button of the tools above a table. Without its text, a tooltip has it.
class ToolButton extends StatelessWidget {
  const ToolButton(
    this.icon,
    this.label, {
    super.key,
    required this.onTap,
    this.text,
    this.end,
    this.on,
  });
  final IconData icon;
  final IconData? end;

  /// What it does, and the words on it when there is room.
  final String label;
  final String? text;
  final VoidCallback? onTap;

  /// Whether it is on, or null when it is no switch.
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final lit = on ?? false;
    final ink = onTap == null
        ? colors.text.withValues(alpha: 0.38)
        : lit
        ? colors.ink
        : colors.text;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Tooltip(
        message: text == label ? '' : label,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 500),
        child: Press(
          onTap: onTap,
          label: label,
          toggled: on,
          outlined: lit,
          color: lit ? colors.tint : colors.card,
          child: SizedBox(
            height: 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: ink),
                  if (text != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      text!,
                      style: look.body.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (end != null) Icon(end, size: 18, color: colors.dim),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
