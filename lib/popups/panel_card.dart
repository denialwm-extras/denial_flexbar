// SPDX-License-Identifier: GPL-3.0-only
/// The Media panel: the music on one background, and under it a shelf with the
/// person, the time, the signature and the updates.
///
/// Which parts there are follows the Dashboard of minflair (see
/// PROVENANCE.md).
library;

import 'dart:math';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../panel_model.dart';
import '../smooth.dart';
import '../state/popup.dart';
import '../state/updates.dart';
import 'branding.dart';
import 'calendar.dart';
import 'media_block.dart';
import 'parts.dart';
import 'phrase.dart';
import 'profile_photo.dart';
import 'updates_card.dart';

class PanelCard extends ConsumerWidget {
  const PanelCard({super.key, required this.popup});
  final BarPopup popup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canUpdate = canUpdateSystem(ref);
    final content = ref.watch(
      shellSettingsProvider.select(
        (s) => PanelContent.of(s, canUpdate: canUpdate),
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTap: () => barPopup.open(popup.customize(item: 'panel')),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: panelLetters,
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= panelWide;
            return SizedBox(
              width: wide && content.blocks.isNotEmpty
                  ? panelWide
                  : min(panelNarrow, box.maxWidth),
              child: PanelGround(
                child: content.blocks.isEmpty
                    ? _Nothing(popup)
                    : _Page(content, wide),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.popup);
  final BarPopup popup;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Nothing to show here', style: look.title),
        const SizedBox(height: 2),
        Text('Every block is off.', style: look.note),
        const SizedBox(height: 10),
        PopupButton(
          'Choose blocks',
          main: true,
          onTap: () => barPopup.open(popup.customize(item: 'panel')),
        ),
      ],
    );
  }
}

class _Page extends ConsumerStatefulWidget {
  const _Page(this.content, this.wide);
  final PanelContent content;

  /// Two columns, or one on a small screen.
  final bool wide;
  @override
  ConsumerState<_Page> createState() => _PageState();
}

class _PageState extends ConsumerState<_Page> {
  /// The month is in the place of the player.
  bool _month = false;

  @override
  Widget build(BuildContext context) {
    final content = widget.content, on = content.blocks, wide = widget.wide;
    final media = on.contains(PanelBlock.media);
    final calendar = on.contains(PanelBlock.date) && content.calendar;
    if (!calendar) _month = false;
    // Without a song the month has the place of the player all the time.
    final silent =
        media &&
        !(ref.watch(
              ShellServicesScope.of(context).media
                  .select((state) => state.value?.available),
            ) ??
            false);
    final scale = blockScale(context);
    final person = on.contains(PanelBlock.profile)
        ? _Piece(height: 92, child: _Person(content))
        : null;
    final time = on.contains(PanelBlock.date)
        ? _Piece(
            height: 92,
            child: TimeBlock(
              content: content,
              narrow: !wide,
              open: calendar && (_month || silent),
              onMonth: calendar && !silent
                  ? () => setState(() => _month = !_month)
                  : null,
            ),
          )
        : null;
    final updates = on.contains(PanelBlock.updates)
        ? const _Piece(height: 76, child: UpdatesBlock(slim: true))
        : null;
    final logo = on.contains(PanelBlock.extras)
        ? SizedBox(
            height: 76 * scale,
            child: Center(
              child: SizedBox(
                // In one column it is as wide as the others.
                width: wide ? panelLeft : double.infinity,
                height: 76,
                child: const ExtrasBlock(),
              ),
            ),
          )
        : null;
    final stage = media
        ? MediaBlock(wide: wide, month: _month, calendar: calendar)
        : null;
    final rows = [
      if (wide) ...[
        if (person != null || time != null) _pair(person, time),
        if (logo != null || updates != null) _pair(logo, updates),
      ] else ...[
        ?person,
        ?time,
        ?updates,
        ?logo,
      ],
    ];
    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (stage != null)
            stage
          else
            PopupSwap(
              child: _month
                  ? SizedBox(
                      key: const ValueKey('month'),
                      height: stageHeight * scale + (rows.isEmpty ? 0 : 10),
                      child: const Center(
                        child: SizedBox(
                          width: MonthView.width,
                          child: MonthView(row: 34),
                        ),
                      ),
                    )
                  : const SizedBox(key: ValueKey('none'), width: panelNarrow),
            ),
          for (final (i, row) in rows.indexed) ...[
            if (i > 0 || media) const SizedBox(height: panelGap),
            row,
          ],
        ],
      ),
    );
  }

  /// One row of the shelf. A piece without a neighbor has all of it.
  Widget _pair(Widget? left, Widget? right) => left == null || right == null
      ? (left ?? right)!
      : Row(
          children: [
            SizedBox(width: panelLeft, child: left),
            const SizedBox(width: panelGap),
            Expanded(child: right),
          ],
        );
}

/// A piece of the shelf.
class _Piece extends StatelessWidget {
  const _Piece({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    return SizedBox(
      height: height * blockScale(context),
      child: DecoratedBox(
        decoration: SmoothBox(
          borderRadius: BorderRadius.circular(look.card),
          color: look.colors.block,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: child,
        ),
      ),
    );
  }
}

/// The photo, the name and the phrase.
class _Person extends ConsumerWidget {
  const _Person(this.content);
  final PanelContent content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), name = panelName(ref);
    return Row(
      children: [
        if (content.photo) ...[
          DecoratedBox(
            decoration: SmoothBox(
              shape: BoxShape.circle,
              border: Border.all(color: look.colors.mark, width: 1.5),
            ),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: ExcludeSemantics(
                child: ProfilePhoto(size: 52, name: name),
              ),
            ),
          ),
          SizedBox(width: content.phrase ? 8 : 12),
        ],
        Expanded(
          child: content.phrase
              ? PhraseLine(name: content.name ? name : null)
              : content.name
              ? Text(
                  name,
                  style: look.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
