// SPDX-License-Identifier: GPL-3.0-only
/// The windows of an app with their pictures, and its menu. SPEC 19.1.
library;

import 'dart:async';
import 'dart:math';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../smooth.dart';
import '../state/open_apps.dart';
import '../state/popup.dart';
import 'menu_cards.dart' show CustomizeRow, MenuLine;
import 'parts.dart';

/// The app of a popup, or null when it is not on the bar any more. Then the
/// popup has nothing to say and closes.
OpenApp? _appOf(
  WidgetRef ref,
  ShellServices services,
  BarPopup popup, {
  required bool open,
}) {
  final app = watchApps(
    ref,
    services,
    popup.monitorId!,
  ).where((app) => app.key == popup.item).firstOrNull;
  if (app != null && !(open && app.closed)) return app;
  scheduleMicrotask(() {
    if (identical(barPopup.popup, popup)) barPopup.close();
  });
  return null;
}

class WindowsCard extends ConsumerWidget {
  const WindowsCard({super.key, required this.popup});
  final BarPopup popup;

  static const picture = Size(200, 110);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final app = _appOf(ref, services, popup, open: true);
    if (app == null) return const SizedBox.shrink();
    final monitors = watchMonitors(ref);
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '${app.name}, windows',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, window) in app.windows.indexed)
            _WindowCard(
              key: ValueKey(window.id),
              app: app,
              window: window,
              place: window.here
                  ? null
                  : placeTitle(window, popup.monitorId!, monitors),
              first: i == 0 && !popup.passing,
            ),
        ],
      ),
    );
  }
}

class _WindowCard extends ConsumerStatefulWidget {
  const _WindowCard({
    super.key,
    required this.app,
    required this.window,
    required this.place,
    required this.first,
  });
  final OpenApp app;
  final AppWindow window;

  /// Where it is, when it is not here.
  final String? place;
  final bool first;

  @override
  ConsumerState<_WindowCard> createState() => _WindowCardState();
}

class _WindowCardState extends ConsumerState<_WindowCard> {
  bool _hovered = false, _focused = false;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final services = ShellServicesScope.of(context);
    final id = widget.window.id, place = widget.place;
    final (:title, :size) = ref.watch(
      userAppWindowsProvider.select((windows) {
        for (final window in windows) {
          if (window.objectId != id) continue;
          return (
            title: window.title,
            size: window.presentationCoordinateRect.size,
          );
        }
        return (title: '', size: Size.zero);
      }),
    );
    final name = title.isEmpty ? widget.app.name : title;
    final marked = _hovered || _focused;
    const picture = WindowsCard.picture;
    // As large as fits, in the shape of the window.
    final shape = size.isEmpty
        ? picture
        : applyBoxFit(BoxFit.contain, size, picture).destination;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (value) => setState(() => _focused = value),
        child: Stack(
          children: [
            Press(
              onTap: () {
                barPopup.close();
                goToWindow(services, widget.window);
              },
              label: [name, ?place].join(', '),
              autofocus: widget.first,
              radius: look.theme.scaledRadius(13),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: SizedBox(
                  width: picture.width,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 28,
                        child: Row(
                          children: [
                            SizedBox.square(
                              dimension: 16,
                              child: services.buildApplicationIcon(
                                context,
                                widget.app.icon,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                name,
                                style: look.body,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (place != null)
                              Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: picture.width * 0.4,
                                  ),
                                  child: Text(
                                    place,
                                    style: look.note,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            // The room of the button that closes it.
                            if (marked) const SizedBox(width: 28),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox.fromSize(
                        size: picture,
                        child: Center(
                          child: SizedBox(
                            width: max(48, shape.width),
                            height: max(48, shape.height),
                            child: DecoratedBox(
                              // The live picture can only be cut hard. The
                              // line over it hides the steps.
                              position: DecorationPosition.foreground,
                              decoration: SmoothBox(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Color.alphaBlend(
                                    colors.line,
                                    colors.card.withValues(alpha: 1),
                                  ),
                                  width: 1.5,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: size.isEmpty
                                    ? ColoredBox(
                                        color: colors.card,
                                        child: Center(
                                          child: SizedBox.square(
                                            dimension: 40,
                                            child: services
                                                .buildApplicationIcon(
                                                  context,
                                                  widget.app.icon,
                                                ),
                                          ),
                                        ),
                                      )
                                    : services.buildWindowPreview(context, id),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IgnorePointer(
                ignoring: !marked,
                child: Opacity(
                  opacity: marked ? 1 : 0,
                  child: PopupIconButton(
                    Icons.close_rounded,
                    'Close $name',
                    size: 28,
                    onTap: () => closeWindows(ref, [id]),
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

class AppMenuCard extends ConsumerWidget {
  const AppMenuCard({super.key, required this.popup});
  final BarPopup popup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final app = _appOf(ref, services, popup, open: false);
    if (app == null) return const SizedBox.shrink();
    final launch = app.launch;
    final closes = closeChoices(app, popup.monitorId!, watchMonitors(ref));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (launch != null)
          PopupRow(
            icon: Icons.add_rounded,
            label: 'New window',
            height: 40,
            autofocus: true,
            onTap: () {
              barPopup.close();
              unawaited(
                services.launchApplication(launch, monitorId: popup.monitorId),
              );
            },
          ),
        // An app that nothing can open would be a dead button.
        if (launch != null || app.pinned)
          PopupRow(
            icon: Icons.push_pin_outlined,
            label: app.pinned ? 'Unpin' : 'Pin',
            height: 40,
            onTap: () {
              barPopup.close();
              setPinned(ref, app, pinned: !app.pinned);
            },
          ),
        for (final (i, close) in closes.indexed)
          PopupRow(
            icon: close.all ? Icons.clear_all_rounded : Icons.close_rounded,
            label: close.label,
            height: 40,
            autofocus: launch == null && !app.pinned && i == 0,
            onTap: () {
              barPopup.close();
              closeWindows(ref, close.windows);
            },
          ),
        const MenuLine(),
        CustomizeRow(popup: popup),
      ],
    );
  }
}

/// An app without room on the bar, as a row of More.
class AppRow extends ConsumerWidget {
  const AppRow({super.key, required this.popup, required this.id});
  final BarPopup popup;

  /// The key of the app.
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final monitorId = popup.monitorId!;
    final app = watchApps(
      ref,
      services,
      monitorId,
    ).where((app) => app.key == id).firstOrNull;
    if (app == null) return const SizedBox.shrink();
    final windows = app.windows;
    return PopupRow(
      leading: SizedBox.square(
        dimension: 18,
        child: services.buildApplicationIcon(context, app.icon),
      ),
      label: app.name,
      value: windows.isEmpty ? null : countWords(windows.length),
      onTap: () {
        if (windows.length > 1) {
          return barPopup.open(popup.to(BarPopupKind.windows, item: id));
        }
        barPopup.close();
        if (windows.isNotEmpty) return goToWindow(services, windows.single);
        if (app.launch case final launch?) {
          unawaited(services.launchApplication(launch, monitorId: monitorId));
        }
      },
    );
  }
}
