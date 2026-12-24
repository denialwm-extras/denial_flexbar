// SPDX-License-Identifier: GPL-3.0-only
/// The name and the phrase under it in the Media panel, which is written right
/// there.
library;

import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../panel_model.dart';
import '../smooth.dart';
import '../state/history.dart';
import '../state/popup.dart';
import 'parts.dart';
import 'updates_card.dart' show blockScale;

class PhraseLine extends ConsumerStatefulWidget {
  const PhraseLine({super.key, this.name});

  /// Above the phrase.
  final String? name;
  @override
  ConsumerState<PhraseLine> createState() => _PhraseLineState();
}

class _PhraseLineState extends ConsumerState<PhraseLine> {
  final _text = TextEditingController();
  final _field = FocusNode(debugLabel: 'Phrase'),
      _line = FocusNode(debugLabel: 'Edit phrase');
  bool _editing = false;

  String get _saved => phraseOption.read(ref.read(shellSettingsProvider));

  @override
  void initState() {
    super.initState();
    _field.addListener(_left);
    barPopup.addListener(_closing);
  }

  @override
  void dispose() {
    barPopup.removeListener(_closing);
    _text.dispose();
    _field.dispose();
    _line.dispose();
    super.dispose();
  }

  void _left() {
    if (!_field.hasFocus) _save();
  }

  /// A press outside of the panel closes it, and what was written stays.
  void _closing() {
    if (barPopup.popup?.kind != BarPopupKind.panel) _save();
  }

  void _edit() {
    _text.text = _saved;
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    setState(() => _editing = true);
    _field.requestFocus();
  }

  void _save() {
    if (!_editing) return;
    final words = _text.text.trim();
    _stop();
    if (words != _saved) {
      barHistory.change(ref, () => phraseOption.save(ref, words));
    }
  }

  void _stop() => setState(() => _editing = false);

  /// With the keyboard, one goes back to the line.
  void _done(VoidCallback end) {
    end();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_editing) _line.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final look = PopupLook.of(context), name = widget.name;
    final phrase = ref.watch(shellSettingsProvider.select(phraseOption.read));
    final empty = phrase.isEmpty;
    final words = empty ? 'Add a phrase' : phrase;
    final above = name == null
        ? null
        : Text(
            name,
            style: look.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    if (_editing) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (above != null) ...[
            // The name stays where it is.
            Padding(padding: const EdgeInsets.only(left: 4), child: above),
            const SizedBox(height: 4),
          ],
          _writing(context),
        ],
      );
    }
    final pencil = Icon(Icons.edit_rounded, size: 14, color: look.colors.mark);
    final text = Text(
      words,
      style: look.body.copyWith(
        color: empty ? look.colors.ink : look.colors.dim,
      ),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    );
    return Semantics(
      container: name != null,
      label: name,
      child: Press(
        focusNode: _line,
        onTap: _edit,
        label: empty ? words : '$phrase, edit phrase',
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: above == null
              ? Row(
                  children: [
                    Expanded(child: text),
                    const SizedBox(width: 8),
                    pencil,
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: above),
                        const SizedBox(width: 8),
                        pencil,
                      ],
                    ),
                    const SizedBox(height: 2),
                    text,
                  ],
                ),
        ),
      ),
    );
  }

  Widget _writing(BuildContext context) {
    final look = PopupLook.of(context), colors = look.colors;
    final ink = colors.ink, style = look.body;
    return CallbackShortcuts(
      // Before the panel, which would close.
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => _done(_stop),
      },
      child: DecoratedBox(
        decoration: SmoothBox(
          borderRadius: BorderRadius.circular(look.row),
          border: Border.all(color: ink, width: 1.5),
        ),
        child: SizedBox(
          height: 40 * blockScale(context),
          child: Row(
            children: [
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _text,
                  focusNode: _field,
                  style: style,
                  cursorColor: ink,
                  inputFormatters: [
                    FilteringTextInputFormatter.singleLineFormatter,
                    LengthLimitingTextInputFormatter(phraseLimit),
                  ],
                  onTapOutside: (_) => _field.unfocus(),
                  onEditingComplete: () => _done(_save),
                  decoration: InputDecoration.collapsed(
                    hintText: 'A few words',
                    hintStyle: style.copyWith(color: colors.dim),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: _text,
                builder: (context, _) {
                  final used = _text.text.characters.length;
                  return Text(
                    '$used/$phraseLimit',
                    semanticsLabel: '$used of $phraseLimit characters',
                    style: look.note,
                  );
                },
              ),
              const SizedBox(width: 10),
            ],
          ),
        ),
      ),
    );
  }
}
