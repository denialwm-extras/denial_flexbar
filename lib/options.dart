// SPDX-License-Identifier: GPL-3.0-only
/// What the bar saves. The side, the thickness, the monitors and the number
/// of desktops are not here: they are Denial's own settings.
library;

import 'package:denial_flutter_sdk/plugin_settings.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'layout_model.dart';
import 'state/bars.dart';

/// How the bar sits on its edge.
enum BarStyle {
  /// Flush with the edge, with a round corner toward the desktop.
  attached('Attached'),

  /// One rounded bar with a gap around it.
  floating('Floating'),

  /// One rounded bar per zone.
  islands('Islands'),

  /// Flush with the edge and straight, with a line toward the desktop.
  taskbar('Taskbar');

  const BarStyle(this.label);
  final String label;

  /// Whether it goes from one edge of the screen to the other.
  bool get straight => this == attached || this == taskbar;
}

/// The corners of the desktops, of the items or of the bar. Each has its own;
/// the popups and the panels keep the ones of the theme.
enum CornerShape {
  /// The roundness of the theme.
  system('System'),
  pill('Pill'),
  circle('Circle'),
  square('Square'),

  /// A square with small corners.
  soft('Rounded square'),

  /// Any radius.
  rounded('Rounded');

  const CornerShape(this.label);
  final String label;

  static const ofDesktops = values;
  static const ofItems = [system, pill, square, soft, rounded];
  static const ofBar = ofItems;
}

/// A shape, and the radius that [CornerShape.rounded] uses.
typedef Corners = ({CornerShape shape, double radius});
const systemCorners = (shape: CornerShape.system, radius: 0.0);

/// What is behind the items.
enum BarBackground {
  system('System'),
  own('Custom'),
  none('Content only');

  const BarBackground(this.label);
  final String label;
}

/// The color of the text and the icons when nothing is behind them.
enum BarInk {
  auto('Automatic'),
  light('Light'),
  dark('Dark');

  const BarInk(this.label);
  final String label;
}

/// The layout as JSON. Empty is the default layout.
const layoutOption = TextOption('licorice_flexbar.layout');

/// The last layout text that this version could not read, or that an older
/// one wrote. It is kept before the layout is written over.
const layoutBackup = TextOption('licorice_flexbar.layout_backup');

const styleOption = ChoiceOption('licorice_flexbar.style', initial: 'attached');
const backgroundOption = ChoiceOption(
  'licorice_flexbar.background',
  initial: 'system',
);
const opacityOption = SliderOption(
  'licorice_flexbar.background_opacity',
  initial: 100,
  min: 0,
  max: 100,
  step: 5,
  unit: '%',
);
const groupsOption = SwitchOption(
  'licorice_flexbar.group_backgrounds',
  initial: true,
);
const separatorsOption = SwitchOption('licorice_flexbar.separators');
const seeThroughOption = SwitchOption(
  'licorice_flexbar.see_through_popups',
  initial: true,
);
const inkOption = ChoiceOption('licorice_flexbar.ink', initial: 'auto');
const itemShapeOption = ChoiceOption(
  'licorice_flexbar.item_shape',
  initial: 'system',
);

/// Half of the largest item is a full pill.
const itemRadiusOption = SliderOption(
  'licorice_flexbar.item_radius',
  initial: 10,
  min: 0,
  max: 28,
  step: 1,
  unit: ' px',
);
const barShapeOption = ChoiceOption(
  'licorice_flexbar.bar_shape',
  initial: 'system',
);
const barRadiusOption = SliderOption(
  'licorice_flexbar.bar_radius',
  initial: 14,
  min: 0,
  max: 56,
  step: 1,
  unit: ' px',
);

/// The corners of [CornerShape.soft]. The ones inside the bar grow with the
/// size of the content.
const softItem = 6.0, softBar = 10.0;
const contentSizeOption = SliderOption(
  'licorice_flexbar.content_size',
  initial: 100,
  min: 80,
  max: 130,
  step: 5,
  unit: '%',
);

/// The look and the items of one bar.
const lookOptions = <PluginOption<Object>>[
  layoutOption,
  styleOption,
  backgroundOption,
  opacityOption,
  groupsOption,
  itemShapeOption,
  itemRadiusOption,
  barShapeOption,
  barRadiusOption,
  separatorsOption,
  inkOption,
  contentSizeOption,
];

/// The apps that somebody pinned, as a JSON list. All bars share them.
const pinnedAppsOption = TextOption('licorice_flexbar.pinned_apps');

/// With the choice that is the same for all bars.
const barOptions = <PluginOption<Object>>[...lookOptions, seeThroughOption];

/// The background before Content only, to have it back.
const lastBackgroundOption = ChoiceOption(
  'licorice_flexbar.last_background',
  initial: 'system',
);

/// What the bar was before Restore defaults, for an undo after a restart.
const beforeDefaultsOption = TextOption('licorice_flexbar.before_defaults');

/// Denial has one thickness. A bar at the side needs more of it than one at
/// the top, so each direction keeps its own.
const wideOption = SliderOption(
  'licorice_flexbar.thickness_horizontal',
  initial: 40,
  min: 24,
  max: 112,
  step: 1,
  unit: ' px',
);
const tallOption = SliderOption(
  'licorice_flexbar.thickness_vertical',
  initial: 48,
  min: 24,
  max: 112,
  step: 1,
  unit: ' px',
);
SliderOption thicknessOption({required bool horizontal}) =>
    horizontal ? wideOption : tallOption;

T _named<T extends Enum>(List<T> values, String name) =>
    values.where((v) => v.name == name).firstOrNull ?? values.first;

BarStyle readStyle(ShellSettings s) =>
    _named(BarStyle.values, styleOption.read(s));
BarBackground readBackground(ShellSettings s) =>
    _named(BarBackground.values, backgroundOption.read(s));
Corners readItemCorners(ShellSettings s) => (
  shape: _named(CornerShape.ofItems, itemShapeOption.read(s)),
  radius: itemRadiusOption.read(s),
);
Corners readBarCorners(ShellSettings s) => (
  shape: _named(CornerShape.ofBar, barShapeOption.read(s)),
  radius: barRadiusOption.read(s),
);
BarInk readInk(ShellSettings s) => _named(BarInk.values, inkOption.read(s));

/// Turns the background off, or back to the one that was there.
void showBackground(WidgetRef ref, bool show) => setBackground(
  ref,
  show
      ? _named(
          BarBackground.values,
          lastBackgroundOption.read(ref.read(barSettingsProvider)),
        )
      : BarBackground.none,
);

void setBackground(WidgetRef ref, BarBackground background) {
  if (background != BarBackground.none) {
    lastBackgroundOption.keepForBar(ref, background.name);
  }
  backgroundOption.keepForBar(ref, background.name);
}

/// The layout of a bar. It is read from the text once per change.
final barLayoutProvider = Provider<BarLayout>(
  (ref) => BarLayout.decode(
    ref.watch(barSettingsProvider.select(layoutOption.read)),
  ),
  dependencies: [barSettingsProvider],
);

/// Whether the saved layout is there but this version cannot show it.
bool layoutIsUnreadable(ShellSettings settings) {
  final text = layoutOption.read(settings);
  return text.isNotEmpty && BarLayout.tryDecode(text) == null;
}

void saveLayout(WidgetRef ref, BarLayout layout) {
  final saved = layoutWrites(ref.read(barSettingsProvider), layout);
  for (final MapEntry(key: option, :value) in saved.entries) {
    option.keepForBar(ref, value);
  }
}

/// What to save for a [layout]. A saved one that this version cannot read is
/// kept beside it.
Map<TextOption, String> layoutWrites(ShellSettings own, BarLayout layout) {
  final saved = layoutOption.read(own);
  return {
    if (saved.isNotEmpty && !BarLayout.isCurrent(saved)) layoutBackup: saved,
    layoutOption: layout == BarLayout.initial ? '' : layout.encode(),
  };
}
