// SPDX-License-Identifier: GPL-3.0-only
/// The small popups: the tray, what has no room, and the menu of an item.
library;

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../modules/apps.dart' show appPiece;
import '../modules/items.dart';
import '../modules/module.dart';
import '../options.dart';
import '../state/bar_setup.dart';
import '../state/bars.dart';
import '../state/history.dart';
import '../state/popup.dart';
import '../state/updates.dart';
import '../tasks/buddy.dart';
import '../tasks/manager.dart';
import 'apps_cards.dart';
import 'options_card.dart';
import 'parts.dart';

/// Opens the screen to change the bar, by the name that fits this bar.
class CustomizeRow extends ConsumerWidget {
  const CustomizeRow({
    super.key,
    required this.popup,
    this.height = 40,
    this.autofocus = false,
  });
  final BarPopup popup;
  final double height;
  final bool autofocus;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PopupRow(
    icon: Icons.tune_rounded,
    label: ref.watch(shellSettingsProvider.select((s) => _isTaskbar(s, popup)))
        ? taskbarSettings
        : 'Customize bar',
    height: height,
    autofocus: autofocus,
    onTap: () => barPopup.open(popup.customize()),
  );

  static bool _isTaskbar(ShellSettings settings, BarPopup popup) =>
      switch (readBar(settings, popup.bar)) {
        final bar? => isTaskbar(settings, bar),
        null => false,
      };
}

/// Every icon of the tray. Denial draws them and their menus.
class TrayCard extends StatelessWidget {
  const TrayCard({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      const PopupHead('System tray'),
      const SizedBox(height: 4),
      ShellServicesScope.of(context)
          .buildSystemTray(context, horizontal: true, wrap: true),
    ],
  );
}

/// What has no room on the bar, and always the way to change the bar.
class MoreCard extends ConsumerWidget {
  const MoreCard({super.key, required this.popup});
  final BarPopup popup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final services = ShellServicesScope.of(context);
    final strings = services.strings(context);
    return ListenableBuilder(
      listenable: barHidden,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final id in barHidden.of(popup.monitorId, popup.bar))
            if (id.startsWith(appPiece))
              AppRow(
                key: ValueKey(id),
                popup: popup,
                id: id.substring(appPiece.length),
              )
            else if (barModule(id) case final module?)
              Consumer(
                key: ValueKey(id),
                builder: (context, ref, _) {
                  final row = module.row(ref, services, strings);
                  return PopupRow(
                    leading: module.picture(
                      18,
                      PopupLook.of(context).colors.text,
                    ),
                    label: module.name,
                    value: row.value,
                    onTap: switch ((module.popup, row.open)) {
                      (final kind?, _) => () => barPopup.open(
                        popup.to(kind, item: 'more'),
                      ),
                      (_, _?) => () {
                        final entry = ref.read(barLayoutProvider).entry(id);
                        barPopup.close();
                        module.openRow(row, services, entry, popup.monitorId);
                      },
                      _ => null,
                    },
                  );
                },
              ),
          CustomizeRow(popup: popup, height: 48),
        ],
      ),
    );
  }
}

/// Between what is about an item and what is about the bar.
class MenuLine extends StatelessWidget {
  const MenuLine({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
    child: SizedBox(
      height: 1,
      child: ColoredBox(color: PopupLook.of(context).colors.line),
    ),
  );
}

/// The menu of one item, or of the bar when there is none. This is the way
/// back when nothing is on the bar.
class MenuCard extends ConsumerStatefulWidget {
  const MenuCard({super.key, required this.popup});
  final BarPopup popup;
  @override
  ConsumerState<MenuCard> createState() => _MenuCardState();
}

enum _MenuPage { main, add, restore }

class _MenuCardState extends ConsumerState<MenuCard> {
  _MenuPage _page = _MenuPage.main;

  void _go(_MenuPage page) => setState(() => _page = page);

  @override
  Widget build(BuildContext context) {
    final id = widget.popup.item;
    final module = id == null || id == 'more' ? null : barModule(id);
    return Column(
      key: ValueKey(_page),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: switch (_page) {
        _MenuPage.main when module != null => _item(module),
        _MenuPage.main => _bar(),
        _MenuPage.add => _add(),
        _MenuPage.restore => _restore(),
      },
    );
  }

  Widget _customizeRow({bool first = false}) =>
      CustomizeRow(popup: widget.popup, autofocus: first);

  List<Widget> _item(BarModule module) => [
    PopupRow(
      icon: Icons.checklist_rounded,
      label: '${module.name} options',
      height: 40,
      autofocus: true,
      onTap: () => barPopup.open(
        module.id == 'panel'
            ? widget.popup.customize(item: module.id)
            : widget.popup.to(BarPopupKind.options, item: widget.popup.item),
      ),
    ),
    PopupRow(
      icon: Icons.remove_circle_outline_rounded,
      label: 'Remove from bar',
      height: 40,
      onTap: () {
        barPopup.close();
        changeLayout(ref, (layout) => layout.remove(widget.popup.item!));
      },
    ),
    const MenuLine(),
    _customizeRow(),
  ];

  List<Widget> _bar() {
    final look = PopupLook.of(context);
    final nothing = !ref.watch(
      barLayoutProvider.select(
        (layout) =>
            layout.entries.any((e) => e.enabled && barModule(e.id) != null),
      ),
    );
    final shown = ref.watch(
      barSettingsProvider.select(
        (s) => readBackground(s) != BarBackground.none,
      ),
    );
    return [
      if (nothing)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          child: Text(
            'The bar is here, but nothing is on it.',
            style: look.title,
          ),
        ),
      _customizeRow(first: true),
      PopupRow(
        icon: Icons.add_rounded,
        label: 'Add item',
        height: 40,
        trailing: Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: look.colors.dim,
        ),
        onTap: () => _go(_MenuPage.add),
      ),
      MergeSemantics(
        child: Semantics(
          checked: shown,
          child: PopupRow(
            icon: shown
                ? Icons.check_box_rounded
                : Icons.check_box_outline_blank_rounded,
            label: 'Show background',
            height: 40,
            onTap: () =>
                barHistory.change(ref, () => showBackground(ref, !shown)),
          ),
        ),
      ),
      const MenuLine(),
      PopupRow(
        leading: BuddyIcon(size: 18, color: look.colors.text),
        label: 'Task Manager',
        height: 40,
        onTap: () {
          barPopup.close();
          taskManager.open(widget.popup.monitorId);
        },
      ),
      PopupRow(
        icon: Icons.restart_alt_rounded,
        label: 'Restore defaults',
        height: 40,
        onTap: () => _go(_MenuPage.restore),
      ),
    ];
  }

  Widget _back(String title) => Row(
    children: [
      PopupIconButton(
        Icons.arrow_back_rounded,
        'Back',
        onTap: () => _go(_MenuPage.main),
      ),
      const SizedBox(width: 4),
      Expanded(child: Text(title, style: PopupLook.of(context).title)),
    ],
  );

  List<Widget> _add() {
    final off = itemsOff(
      ref.watch(barLayoutProvider),
      canUpdate: canUpdateSystem(ref),
    );
    return [
      _back('Add item'),
      for (final (i, id) in off.indexed)
        PopupRow(
          key: ValueKey(id),
          leading: barModule(id)!
              .picture(18, PopupLook.of(context).colors.text),
          label: barModule(id)!.name,
          height: 40,
          autofocus: i == 0,
          onTap: () => changeLayout(ref, (layout) => layout.add(id)),
        ),
    ];
  }

  List<Widget> _restore() {
    final look = PopupLook.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
        child: Text('Restore defaults?', style: look.title),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
        child: Text(
          readBars(ref.watch(shellSettingsProvider)).length > 1
              ? 'Items, looks and sizes of this bar go back to how they came. '
                    'Its side and monitors, the other bars and the number of '
                    'desktops stay. Undo in Customize bar brings your layout '
                    'back.'
              : 'Items, looks and sizes go back to how they came. Side, '
                    'monitors and number of desktops stay. Undo in Customize '
                    'bar brings your layout back.',
          style: look.note,
        ),
      ),
      Row(
        children: [
          Expanded(
            child: PopupButton(
              'Cancel',
              autofocus: true,
              onTap: () => _go(_MenuPage.main),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: PopupButton(
              'Restore',
              main: true,
              onTap: () {
                barPopup.close();
                barHistory.restoreDefaults(ref);
              },
            ),
          ),
        ],
      ),
    ];
  }
}

/// The items that are not on the bar, as they can be added. There can always
/// be one more spacer. Updates needs a system that has them.
List<String> itemsOff(BarLayout layout, {required bool canUpdate}) => [
  for (final entry in layout.entries)
    if (!entry.enabled &&
        !entry.id.startsWith(spacerPrefix) &&
        (canUpdate || entry.id != 'updates') &&
        barModule(entry.id) != null)
      entry.id,
  spacerPrefix,
];
