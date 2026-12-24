// SPDX-License-Identifier: GPL-3.0-only
/// The round photo of the Media panel.
library;

import 'dart:io';

import 'package:denial_flutter_sdk/environment.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../panel_model.dart';
import '../pictures.dart';
import '../smooth.dart';
import '../state/denial_profile.dart';
import 'parts.dart';

/// The name in the Denial profile, or that of the account.
String panelName(WidgetRef ref) => shownName(
  '',
  ref.watch(denialProfileProvider),
  ref.watch(startupEnvironmentProvider).values,
);

/// The file that was chosen here, then the photo of the profile, then the
/// first letter of the name.
class ProfilePhoto extends ConsumerWidget {
  const ProfilePhoto({super.key, required this.size, required this.name});
  final double size;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = PopupLook.of(context), colors = look.colors;
    final own = ref.watch(
      shellSettingsProvider.select(profilePhotoOption.read),
    );
    final theirs = ref.watch(denialProfileProvider).value?.photo ?? '';
    final letter = ColoredBox(
      color: colors.tint,
      child: Center(
        child: Text(
          name.isEmpty ? '' : name.characters.first.toUpperCase(),
          style: look.head.copyWith(
            fontSize: size * 0.42,
            color: colors.ink,
            height: 1,
          ),
        ),
      ),
    );
    // Twice what is drawn: it is made smaller only once, with care.
    final pixels = (2 * size * MediaQuery.devicePixelRatioOf(context)).ceil();
    Widget file(String path, Widget otherwise) => path.startsWith('/')
        ? Image(
            image: SquareImage(FileImage(File(path)), pixels),
            width: size,
            height: size,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => otherwise,
          )
        : otherwise;
    return SmoothClip(
      radius: BorderRadius.circular(size / 2),
      child: SizedBox.square(
        dimension: size,
        child: PastEdge(size: size, child: file(own, file(theirs, letter))),
      ),
    );
  }
}
