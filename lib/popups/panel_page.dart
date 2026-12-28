// SPDX-License-Identifier: GPL-3.0-only
/// The page of the Media panel in Customize bar. A block that is off hides
/// its settings.
library;

import 'dart:async';

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../layout_model.dart';
import '../modules/items.dart';
import '../options.dart';
import '../panel_model.dart';
import '../state/history.dart';
import '../state/photo_picker.dart';
import '../state/sound_levels.dart';
import '../state/updates.dart';
import 'options_card.dart';
import 'parts.dart';
import 'profile_photo.dart';

class PanelPage extends ConsumerWidget {
  const PanelPage({super.key, required this.onBack});
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context);
    final settings = ref.watch(shellSettingsProvider);
    void change(VoidCallback apply, {Object? key}) =>
        barHistory.change(ref, apply, key: key);
    Widget toggle(SwitchOption option, String label, {String? note}) =>
        PopupSetting(
          key: ValueKey(option.id),
          label: label,
          note: note,
          value: option.read(settings),
          onChanged: (value) => change(() => option.save(ref, value)),
        );
    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Text(text, style: look.note.copyWith(color: look.colors.text)),
    );
    Widget block(
      SwitchOption option,
      String name,
      List<Widget> Function() children,
    ) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PopupPanel(
        padding: const EdgeInsets.fromLTRB(14, 4, 10, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: ExcludeSemantics(child: Text(name, style: look.title)),
                ),
                PopupSwitch(
                  value: option.read(settings),
                  label: '$name block',
                  onChanged: (value) => change(() => option.save(ref, value)),
                ),
              ],
            ),
            if (option.read(settings)) ...children(),
          ],
        ),
      ),
    );

    final tools = ref.watch(updateToolsProvider);
    final checks = checkUpdatesOption.read(settings);
    final terminal = updatesTerminalOption.read(settings);
    final layout = ref.watch(barLayoutProvider);
    final clock = layout.entry('clock'), own = layout.entry('panel');
    final shown = own != null && own.enabled;
    final opens = ClockModule.opens;
    final changed = panelOptions.any(
      (option) =>
          option != phraseOption && option.read(settings) != option.initial,
    );

    final hears = ref.watch(soundSourceProvider) != null;
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        (ref.watch(savingPowerProvider).value ?? false);

    final left = [
      block(
        profileBlockOption,
        'Profile',
        () => [
          const _PhotoRow(),
          toggle(showPhotoOption, 'Photo'),
          toggle(showNameOption, 'Name'),
          toggle(showPhraseOption, 'Phrase'),
          if (showPhraseOption.read(settings)) const _Phrase(),
        ],
      ),
      block(
        dateBlockOption,
        'Date and calendar',
        () => [
          toggle(showTimeOption, 'Time'),
          toggle(showDateOption, 'Date'),
          toggle(showCalendarOption, 'Calendar'),
          if (showCalendarOption.read(settings)) ...[
            title('Week starts on'),
            PopupChoice(
              columns: 2,
              values: weekStarts,
              value: weekStartOption.read(settings),
              onChanged: (value) =>
                  change(() => weekStartOption.save(ref, value)),
            ),
            const SizedBox(height: 6),
          ],
        ],
      ),
    ];
    final right = [
      if (shown) _MediaClock(own, alsoClock: clock?.enabled ?? false),
      block(
        mediaBlockOption,
        'Media',
        () => [
          toggle(
            movingRopesOption,
            'Moving ropes',
            note: still && movingRopesOption.read(settings)
                ? 'Hidden for now: reduced motion or power saver is on.'
                : hears
                ? 'Sway around the cover and follow the sound your computer '
                      'plays. Turn off to use less power.'
                : 'Sway around the cover. Turn off to use less power.',
          ),
        ],
      ),
      if (tools.pacman)
        block(
          updatesBlockOption,
          'Updates',
          () => [
            toggle(
              checkUpdatesOption,
              'Check for updates',
              note: 'Uses the internet',
            ),
            if (checks) ...[
              title('Check'),
              PopupChoice(
                columns: 2,
                values: updatesEvery,
                value:
                    updatesEvery.containsKey(updatesEveryOption.read(settings))
                    ? updatesEveryOption.read(settings)
                    : updatesEveryOption.initial,
                onChanged: (value) =>
                    change(() => updatesEveryOption.save(ref, value)),
              ),
              if (tools.helper != null) toggle(updatesAurOption, 'AUR'),
              title('Terminal'),
              PopupChoice(
                columns: 2,
                values: {
                  '': 'System',
                  for (final name in tools.terminals)
                    name: terminals[name]!.name,
                },
                value: tools.terminals.contains(terminal) ? terminal : '',
                onChanged: (value) =>
                    change(() => updatesTerminalOption.save(ref, value)),
              ),
              const SizedBox(height: 8),
              Text(
                'You always type your password in the terminal, never here.',
                style: look.note,
              ),
              const SizedBox(height: 6),
            ],
          ],
        ),
      block(extrasBlockOption, 'Licorice Plugins', () => const []),
      if (clock != null)
        PopupPanel(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Clock opens', style: look.title),
              const SizedBox(height: 4),
              NameList(
                values: opens.values,
                value: opens.of(clock),
                onChanged: (value) => changeLayout(
                  ref,
                  (layout) => switch (layout.entry('clock')) {
                    final now? => layout.withEntry(
                      now.withOption(opens.id, value),
                    ),
                    null => layout,
                  },
                ),
              ),
            ],
          ),
        ),
    ];

    // The keyboard starts here, so Esc goes back to the items.
    return Focus(
      autofocus: true,
      skipTraversal: true,
      includeSemantics: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PopupIconButton(
                Icons.arrow_back_rounded,
                'Back to items',
                onTap: onBack,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('Media panel', style: look.head),
                ),
              ),
              PopupLink(
                'Reset',
                onTap: !changed
                    ? null
                    : () => change(() {
                        for (final option in panelOptions) {
                          if (option == phraseOption) continue;
                          if (option.read(settings) != option.initial) {
                            ref
                                .read(shellSettingsProvider.notifier)
                                .setPluginOption(option.id, option.initial);
                          }
                        }
                      }),
              ),
              if (shown)
                PopupLink(
                  'Remove from bar',
                  onTap: () {
                    changeLayout(ref, (layout) => layout.remove('panel'));
                    onBack();
                  },
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
            child: Text(
              'Everything here is optional. The panel closes up around what is '
              'off.',
              style: look.note,
            ),
          ),
          LayoutBuilder(
            builder: (context, box) {
              Widget column(List<Widget> children) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              );
              return box.maxWidth < 560
                  ? column([...left, ...right])
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: column(left)),
                        const SizedBox(width: 8),
                        Expanded(child: column(right)),
                      ],
                    );
            },
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

/// What the clock on the bar shows that opens this panel.
class _MediaClock extends ConsumerWidget {
  const _MediaClock(this.entry, {required this.alsoClock});
  final BarEntry entry;
  final bool alsoClock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), module = barModule('panel')!;
    final options = module.options(
      context,
      ref,
      ShellServicesScope.of(context),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PopupPanel(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(module.name, style: look.title),
            if (alsoClock) Text('Clock is also on this bar.', style: look.note),
            OptionRows(id: module.id, entry: entry, options: options),
          ],
        ),
      ),
    );
  }
}

/// The photo and where it comes from.
class _PhotoRow extends ConsumerStatefulWidget {
  const _PhotoRow();
  @override
  ConsumerState<_PhotoRow> createState() => _PhotoRowState();
}

class _PhotoRowState extends ConsumerState<_PhotoRow> {
  bool _choosing = false, _asking = false, _failed = false;
  late final _picker = ref.read(photoPickerProvider);

  @override
  void dispose() {
    if (_asking) _picker.cancel();
    super.dispose();
  }

  void _save(String value) {
    setState(() => _choosing = false);
    barHistory.change(ref, () => profilePhotoOption.save(ref, value));
  }

  Future<void> _file() async {
    setState(() {
      _asking = true;
      _failed = false;
    });
    String? path;
    var failed = false;
    try {
      path = await _picker.pick(onAsked: () {});
    } on Object {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _asking = false;
      _failed = failed;
    });
    if (path != null) _save(path);
  }

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context);
    final photo = ref.watch(
      shellSettingsProvider.select(profilePhotoOption.read),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (photo == noPhoto)
              Icon(Icons.no_photography_outlined, color: look.colors.dim)
            else
              ProfilePhoto(size: 40, name: panelName(ref)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(switch (photo) {
                    '' => 'From your Denial profile',
                    noPhoto => 'No photo',
                    _ => 'Your own photo',
                  }, style: look.body),
                  Text('A new one stays here only', style: look.note),
                ],
              ),
            ),
            const SizedBox(width: 8),
            PopupButton(
              _choosing ? 'Close' : 'Choose',
              onTap: () => setState(() => _choosing = !_choosing),
            ),
          ],
        ),
        if (_choosing) ...[
          PopupRow(
            icon: Icons.account_circle_outlined,
            label: 'Denial profile',
            height: 40,
            selected: photo.isEmpty,
            onTap: () => _save(''),
          ),
          PopupRow(
            icon: Icons.folder_open_rounded,
            label: _asking ? 'Waiting for the file…' : 'Choose a file…',
            height: 40,
            onTap: _asking ? null : () => unawaited(_file()),
          ),
          PopupRow(
            icon: Icons.no_photography_outlined,
            label: 'No photo',
            height: 40,
            selected: photo == noPhoto,
            onTap: () => _save(noPhoto),
          ),
        ],
        if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: PopupError(
              'No window to choose a file opened.',
              onClose: () => setState(() => _failed = false),
            ),
          ),
      ],
    );
  }
}

class _Phrase extends ConsumerStatefulWidget {
  const _Phrase();
  @override
  ConsumerState<_Phrase> createState() => _PhraseState();
}

class _PhraseState extends ConsumerState<_Phrase> {
  late final _text = TextEditingController(
    text: phraseOption.read(ref.read(shellSettingsProvider)),
  );
  late final FocusNode _focus = FocusNode()
    ..addListener(() {
      if (!_focus.hasFocus) barHistory.endStep();
    });

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    // Undo changes it from outside.
    ref.listen(shellSettingsProvider.select(phraseOption.read), (_, now) {
      if (_text.text.trim() != now) _text.text = now;
    });
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(look.row),
      borderSide: BorderSide(color: color, width: width),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6, right: 4),
      child: TextField(
        controller: _text,
        focusNode: _focus,
        style: look.body,
        cursorColor: colors.ink,
        maxLength: phraseLimit,
        inputFormatters: [FilteringTextInputFormatter.singleLineFormatter],
        onChanged: (value) => barHistory.change(
          ref,
          () => phraseOption.save(ref, value.trim()),
          key: phraseOption.id,
        ),
        decoration: InputDecoration(
          labelText: 'A few words under your name',
          labelStyle: look.note,
          counterStyle: look.note,
          isDense: true,
          enabledBorder: border(colors.dim, 1),
          focusedBorder: border(colors.ink, 1.5),
        ),
      ),
    );
  }
}
