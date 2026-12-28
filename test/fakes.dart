// SPDX-License-Identifier: GPL-3.0-only
/// An invented computer, so that a test never reaches the real one, and a
/// monitor that shows the surfaces of the plugin as Denial does.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:licorice_flexbar/licorice_flexbar.dart';
import 'package:licorice_flexbar/layout_model.dart';
import 'package:licorice_flexbar/options.dart';
import 'package:licorice_flexbar/popups/branding.dart';
import 'package:licorice_flexbar/state/bars.dart';
import 'package:licorice_flexbar/state/bars_room.dart';
import 'package:licorice_flexbar/state/meminfo.dart';
import 'package:licorice_flexbar/state/denial_profile.dart';
import 'package:licorice_flexbar/state/history.dart';
import 'package:licorice_flexbar/state/photo_picker.dart';
import 'package:licorice_flexbar/state/play_modes.dart';
import 'package:licorice_flexbar/state/popup.dart';
import 'package:licorice_flexbar/state/sound_levels.dart';
import 'package:licorice_flexbar/tasks/manager.dart';
import 'package:licorice_flexbar/tasks/model.dart';
import 'package:licorice_flexbar/tasks/worker.dart';
import 'package:licorice_flexbar/state/system_files.dart';
import 'package:licorice_flexbar/state/updates.dart';
import 'package:licorice_flexbar/state/wallpaper_ink.dart';
import 'package:denial_flutter_sdk/actions.dart';
import 'package:denial_flutter_sdk/environment.dart';
import 'package:denial_flutter_sdk/localization.dart';
import 'package:denial_flutter_sdk/models.dart';
import 'package:denial_flutter_sdk/platform.dart';
import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/settings.dart';
import 'package:denial_flutter_sdk/shell.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/surfaces.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:denial_flutter_sdk/theme.dart';
import 'package:denial_flutter_sdk/wallpaper.dart';
import 'package:denial_sdk/system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class Settings extends ShellSettingsController {
  Settings(this.layout, [this.first = const {}]);
  final ShellLayoutSettings layout;
  final Map<String, Object> first;

  /// The writes that go to Denial itself.
  final calls = <String>[];
  @override
  ShellSettings build() => ShellSettings(
    layout: layout,
    plugins: ShellPluginSettings(values: first),
  );
  void put(ShellLayoutSettings layout) =>
      state = state.copyWith(layout: layout);
  void _layout(String call, ShellLayoutSettings next) {
    calls.add(call);
    state = state.copyWith(layout: next);
  }

  @override
  void setSystemBarPlacement({
    required PanelEdge side,
    required Iterable<String> outputNames,
  }) => _layout(
    'side ${side.name} $outputNames',
    state.layout.copyWith(
      systemBarSide: side,
      systemBarOutputNames: [...outputNames],
    ),
  );
  @override
  void setSystemBarThickness(double value) => _layout(
    'thickness ${value.round()}',
    state.layout.copyWith(systemBarThickness: value.clamp(24, 112).toDouble()),
  );
  @override
  void setWorkspaceCount(double value) => _layout(
    'desktops ${value.round()}',
    state.layout.copyWith(workspaceCount: value.round().clamp(2, 9)),
  );
  @override
  void setWorkspacesEnabled(bool value) => _layout(
    'desktops $value',
    state.layout.copyWith(workspacesEnabled: value),
  );
  @override
  void setPluginOption(String id, Object value) => state = state.copyWith(
    plugins: ShellPluginSettings(values: {...state.plugins.values, id: value}),
  );
}

/// A value that a test can change.
class Cell<T> extends Notifier<T> {
  Cell(this.first);
  final T first;
  @override
  T build() => first;
  void set(T value) => state = value;
}

NotifierProvider<Cell<T>, T> cell<T>(T first) =>
    NotifierProvider<Cell<T>, T>(() => Cell(first));

class Strings implements ShellStrings {
  const Strings();
  @override
  String time(DateTime value) =>
      '${'${value.hour}'.padLeft(2, '0')}:${'${value.minute}'.padLeft(2, '0')}';
  @override
  String shortDate(DateTime value) => 'Wed, Dec ${value.day}';
  @override
  String batteryLine(String state, int capacity) => '$state $capacity%';
  @override
  String numberValue(int value) => '$value';
  @override
  String workspaceLabel(int workspace) => 'Desktop $workspace';
  @override
  String get batteryTitle => 'Battery';
  @override
  String get volumeTitle => 'Volume';
  @override
  String get wifiTitle => 'Wi-Fi';
  @override
  String get notConnected => 'Not connected';
  @override
  String get openDashboard => 'Open the dashboard';
  @override
  String get percentSign => '%';
  @override
  String get celsiusUnit => '°C';
  @override
  String get metricCpu => 'CPU';
  @override
  String get mediaControls => 'Media';
  @override
  String get mediaNowPlaying => 'Now playing';
  @override
  String get mediaPrevious => 'Previous';
  @override
  String get mediaNext => 'Next';
  @override
  String get mediaPlay => 'Play';
  @override
  String get mediaPause => 'Pause';
  @override
  String get workspaceOccupied => 'has windows';
  @override
  String get workspaceEmpty => 'empty';
  @override
  String get workspaceActive => 'current';
}

LoadSeries series(double last, {double? temperature}) {
  var all = LoadSeries.empty;
  for (var i = 0; i < 45; i++) {
    all = all.append(
      i == 44 ? last : 0.2 + 0.5 * ((i * 7) % 11) / 11,
      temperatureC: temperature,
    );
  }
  return all;
}

MprisPlaybackState track({
  String title = 'An invented song with a long name',
  bool playing = true,
  String art = '',
  bool canSeek = false,
}) => MprisPlaybackState(
  serviceName: 'org.mpris.MediaPlayer2.synthetic',
  identity: 'Test player',
  title: title,
  artists: const ['Invented Artist'],
  album: 'First Tests',
  artUrl: art,
  trackId: '/invented',
  canSeek: canSeek,
  length: const Duration(minutes: 3, seconds: 20),
  position: const Duration(minutes: 1),
  observedAt: DateTime.now(),
  status: playing ? MprisPlaybackStatus.playing : MprisPlaybackStatus.paused,
  canGoNext: true,
  canGoPrevious: true,
  canPlay: true,
  canPause: true,
);

/// The programs that look for updates. Nothing runs.
class Programs implements UpdateRunner {
  final asked = <String>[];

  /// What each program answers. Without an answer it fails.
  final answers = <String, FutureOr<ProgramResult>>{};
  bool net = true;

  /// Ends when the terminal closes.
  Future<void> Function(List<String> command)? shell;

  /// Says that the terminal stays open.
  void Function()? onOpen;

  @override
  Future<ProgramResult> read(List<String> command) async {
    asked.add(command.join(' '));
    return answers[command.first] ??
        (throw const FileSystemException('no answer'));
  }

  @override
  Future<bool> online() async => net;

  @override
  Future<void> terminal(List<String> command, {void Function()? onOpen}) async {
    asked.add(command.join(' '));
    this.onOpen = onOpen;
    await shell?.call(command);
  }
}

/// The window that chooses a file.
class Photos implements PhotoPicker {
  Completer<String?> answer = Completer();
  int asked = 0, cancelled = 0;
  @override
  Future<String?> pick({required void Function() onAsked}) {
    asked++;
    onAsked();
    return answer.future;
  }

  @override
  Future<void> cancel() async => cancelled++;
}

/// Shuffle and repeat of the player.
class Modes extends PlayModesReading {
  Modes(super.player, this.first);
  final PlayModes first;
  @override
  PlayModes build() => first;
  @override
  Future<void> toggleShuffle() async =>
      state = (shuffle: !state.shuffle!, repeat: state.repeat);
  @override
  Future<void> nextRepeat() async =>
      state = (shuffle: state.shuffle, repeat: state.repeat!.next);
}

class Media implements MediaCommands {
  final calls = <String>[];
  @override
  Future<void> previous() async => calls.add('previous');
  @override
  Future<void> playPause() async => calls.add('playPause');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> seek(Duration position) async =>
      calls.add('seek ${position.inSeconds}');
  @override
  Future<void> choosePlayer(String? serviceName) async =>
      calls.add('player $serviceName');
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected ${invocation.memberName}');
}

class Computer implements ShellServices {
  final calls = <String>[];
  final player = Media();
  final batteryCell = cell(const BatteryStatus(capacity: 100, charging: false));
  final cpuCell = cell(series(1, temperature: 62));
  final gpuCell = cell([
    GpuLoad(id: 'a', label: 'GPU', series: series(0.31, temperature: 48)),
  ]);
  final clockCell = cell(AsyncValue.data(DateTime(2026, 12, 23, 14, 32)));
  final volumeCell = cell(1.0);
  final mutedCell = cell(false);
  final mediaCell = cell<AsyncValue<MprisPlaybackState>>(
    AsyncValue.data(track()),
  );
  final trayCell = cell(const ['a', 'b', 'c', 'd']);
  final workspaceCell = cell(
    WorkspaceStatus(count: 5, active: 2, occupied: {1, 2, 4}),
  );
  final workspacesOn = cell(true);
  final windowCell = cell(const <ApplicationWindow>[]);
  final playersCell = cell<AsyncValue<List<MprisPlaybackState>>>(
    const AsyncValue.data([]),
  );

  @override
  ProviderListenable<BatteryStatus> get battery => batteryCell;
  @override
  ProviderListenable<LoadSeries> get cpu => cpuCell;
  @override
  ProviderListenable<List<GpuLoad>> get gpus => gpuCell;
  @override
  ProviderListenable<AsyncValue<DateTime>> get clock => clockCell;
  @override
  ProviderListenable<double> get volume => volumeCell;
  @override
  ProviderListenable<bool> get volumeAvailable => _yes;
  static final _yes = Provider((_) => true);
  @override
  ProviderListenable<bool> get muted => mutedCell;
  @override
  void setMuted(bool value) => calls.add('mute $value');
  @override
  void beginVolumeInteraction() => calls.add('volume begin');
  @override
  void setVolume(double value) =>
      calls.add('volume ${value.toStringAsFixed(2)}');
  @override
  void commitVolume(double value) => calls.add('volume end');
  @override
  ProviderListenable<AsyncValue<MprisPlaybackState>> get media => mediaCell;
  late final _commands = Provider<MediaCommands>((_) => player);
  @override
  ProviderListenable<MediaCommands> get mediaCommands => _commands;
  @override
  ProviderListenable<bool> get trayVisible => _yes;
  @override
  ProviderListenable<List<String>> get trayItemIds => trayCell;
  @override
  ProviderListenable<bool> get workspacesEnabled => workspacesOn;
  @override
  ProviderListenable<WorkspaceStatus> workspace(int monitorId) => workspaceCell;
  @override
  void switchWorkspace({required int monitorId, required int workspaceId}) =>
      calls.add('desktop $monitorId/$workspaceId');
  @override
  ProviderListenable<List<ApplicationWindow>> windows(int monitorId) =>
      windowCell;

  /// The files with pictures, by their path.
  final pictures = <String, Uint8List>{};
  final _read = <String, Provider<AsyncValue<Uint8List?>>>{};
  @override
  ProviderListenable<AsyncValue<Uint8List?>> imageBytes(String path) =>
      _read[path] ??= Provider((_) => AsyncValue.data(pictures[path]));
  final appCell = cell(const <LaunchableApplication>[]);
  @override
  ProviderListenable<List<LaunchableApplication>> get applications => appCell;
  @override
  Future<bool> launchApplication(String id, {int? monitorId}) async {
    calls.add('launch $id $monitorId');
    return true;
  }

  @override
  void activateWindow(int id) => calls.add('activate $id');
  @override
  void minimizeWindow(int id) => calls.add('minimize $id');
  @override
  Widget buildWindowPreview(BuildContext context, int windowId) =>
      SizedBox.expand(key: ValueKey('preview $windowId'));
  @override
  Widget buildApplicationIcon(BuildContext context, String appId) => Container(
    key: ValueKey('icon $appId'),
    color: Colors.primaries[appId.length * 3 % Colors.primaries.length],
  );
  @override
  ProviderListenable<AsyncValue<List<MprisPlaybackState>>> get mediaPlayers =>
      playersCell;
  @override
  void toggleLauncher() => calls.add('launcher');
  @override
  void openDashboard() => calls.add('dashboard');
  @override
  void openPowerSettings() => calls.add('power settings');
  @override
  MouseCursor get linkCursor => SystemMouseCursors.click;
  @override
  MouseCursor get normalCursor => SystemMouseCursors.basic;
  @override
  ShellStrings strings(BuildContext context) => const Strings();
  @override
  Widget buildSystemTray(
    BuildContext context, {
    required bool horizontal,
    bool wrap = false,
    Color? foregroundColor,
    List<String>? itemIds,
  }) => Consumer(
    builder: (context, ref, _) => Flex(
      direction: horizontal ? Axis.horizontal : Axis.vertical,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        for (final (index, id) in ref.watch(trayCell).indexed)
          if (itemIds == null || itemIds.contains(id))
            SizedBox.square(
              key: ValueKey('tray $id'),
              dimension: 22,
              child: Center(
                child: Container(
                  width: 14,
                  height: 14,
                  color: Colors.primaries[index * 3 % Colors.primaries.length],
                ),
              ),
            ),
      ],
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected ${invocation.memberName}');
}

class Network extends NetworkConnectivityController {
  /// How often a search was asked for.
  int searches = 0;

  @override
  Future<void> scan() async => searches++;

  @override
  NetworkConnectivityState build() => NetworkConnectivityState(
    snapshot: NetworkSnapshot(
      serviceAvailable: true,
      wifiDeviceAvailable: true,
      wirelessHardwareEnabled: true,
      wirelessEnabled: true,
      status: NetworkConnectivityStatus.online,
      networks: [
        WifiNetwork(
          ssid: 'Test network',
          ssidBytes: 'Test network'.codeUnits,
          security: WifiSecurity.wpaPersonal,
          strength: 70,
          frequency: 5200,
          devicePath: '/synthetic/wifi',
          networkPath: '/synthetic/network',
          savedNetworkPath: null,
          connected: true,
          available: true,
          supported: true,
        ),
      ],
      activeNetworkPath: '/synthetic/network',
      devicePath: '/synthetic/wifi',
      lastScan: 0,
      radioPermission: NetworkPermission.allowed,
      controlPermission: NetworkPermission.allowed,
      modifyPermission: NetworkPermission.allowed,
    ),
    initializing: false,
    scanning: false,
    radioChanging: false,
    busyNetworks: const {},
  );
}

class Bluetooth extends BluetoothController {
  @override
  BluetoothState build() => BluetoothState(
    serviceAvailable: true,
    available: true,
    adapterName: 'Test',
    powered: true,
    discovering: false,
    pairable: false,
    devices: const [],
    initializing: false,
    refreshing: false,
    scanning: false,
    powerChanging: false,
    busyDevices: const {},
    pairingRequest: null,
  );
}

class Notifications extends DesktopNotificationsController {
  int toggles = 0;
  @override
  DesktopNotificationsState build() => const DesktopNotificationsState();
  @override
  void toggleDoNotDisturb() => toggles++;
}

class Power extends SessionPowerController {
  final calls = <String>[];
  @override
  SessionPowerState build() => SessionPowerState.initial().copyWith(
    initialized: true,
    snapshot: LogindSnapshot(
      serviceAvailable: true,
      capabilities: {
        for (final action in LogindAction.values)
          action: LogindCapability.available,
      },
      inhibitors: const [],
    ),
  );
  @override
  Future<void> request(SessionPowerAction action) async {
    calls.add('request ${action.name}');
    if (action.requiresConfirmation) {
      state = state.copyWith(confirmationAction: action);
    }
  }

  @override
  Future<void> confirm() async {
    calls.add('confirm ${state.confirmationAction!.name}');
    state = state.copyWith(clearConfirmationAction: true);
  }

  @override
  void cancelConfirmation() {
    calls.add('cancel');
    state = state.copyWith(clearConfirmationAction: true);
  }
}

const monitor = Size(1920, 1080);

ShellSurfaceEnvironment environment({
  PanelEdge? side = PanelEdge.top,
  double thickness = 33,
  double scale = 1,
  Size size = monitor,
  bool fullscreen = false,
  bool overview = false,
  bool locked = false,
  int monitorId = 1,
  List<String> outputs = const [],
  Offset origin = Offset.zero,
  double padding = 8,
}) => ShellSurfaceEnvironment(
  output: DisplayOutput(
    monitorId: monitorId,
    name: 'TEST-$monitorId',
    logicalRect: origin & size,
    pixelSize: size * scale,
    scale: scale,
    refreshRate: 60,
  ),
  workArea: origin & size,
  isMainOutput: monitorId == 1,
  workspaceId: 1,
  fullscreen: fullscreen,
  overview: overview,
  desktopVisible: false,
  wallpaperSelectorVisible: false,
  locked: locked,
  settings: ShellSettings(
    layout: ShellLayoutSettings(
      systemBarSide: side,
      systemBarThickness: thickness,
      systemBarOutputNames: outputs,
      maximizePadding: padding,
    ),
  ),
  defaultOutputSelected: true,
);

class Wallpapers extends WallpaperController {
  Wallpapers(this.first);
  final WallpaperAssignment first;
  @override
  WallpaperExperienceState build() =>
      WallpaperExperienceState.initial(assignment: first);
  void put(WallpaperAssignment next) =>
      state = state.copyWith(assignment: next);
}

/// A window of an app on one desktop, as the core tells about it. [rect] is on
/// the screen. The content rectangle is inside of the picture of the window,
/// here behind a shadow that the app draws.
DenialWindow appWindow(
  int id, {
  int desktop = 1,
  Rect rect = const Rect.fromLTWH(0, 0, 800, 600),
  bool minimized = false,
  bool maximized = false,
  bool fullscreen = false,
  int? parent,
  String app = 'editor',
  String title = 'An invented document',
  int monitor = 1,
  bool attention = false,
}) => DenialWindow(
  contentX: 26,
  contentY: 23,
  contentWidth: rect.width,
  contentHeight: rect.height,
  minimized: minimized,
  maximized: maximized,
  fullscreen: fullscreen,
  transientParentObjectId: parent,
  objectId: id,
  objectKind: 'window',
  surfaceId: id,
  windowId: id,
  textureId: id,
  title: title,
  appId: app,
  wantsAttention: attention,
  width: 800,
  height: 600,
  surfaceX: 0,
  surfaceY: 0,
  surfaceWidth: 800,
  surfaceHeight: 600,
  textureSourceX: 0,
  textureSourceY: 0,
  textureSourceWidth: 800,
  textureSourceHeight: 600,
  geometryX: rect.left,
  geometryY: rect.top,
  geometryWidth: rect.width,
  geometryHeight: rect.height,
  monitorId: monitor,
  workspaceId: desktop,
  transform: 0,
  scale120: 120,
);

class Shell extends ShellController {
  Shell(this.first);
  final ShellState first;
  @override
  ShellState build() => first;
  void put(ShellState next) => state = next;
  final closed = <int>[];
  @override
  void closeWindow(DenialWindow window) => closed.add(window.objectId);
}

class Displays extends DisplayLayoutController {
  Displays(this.first);
  final DisplayLayout first;
  @override
  DisplayLayout? build() => first;
  void put(DisplayLayout next) => state = next;

  /// What the plugin told Denial about its room.
  final told = <String>[];
  void Function()? freed;
  @override
  void applyShellConfiguration({
    required PanelEdge? side,
    required Iterable<String> outputNames,
    required double systemBarThickness,
    required double maximizePadding,
    Map<String, double> shellScales = const {},
    bool desktopPanels = true,
    List<ShellEdgeReservation> reservations = const [],
  }) {
    told.add('${side?.name} $systemBarThickness $outputNames');
    freed?.call();
  }
}

/// What Denial places the surfaces by. It does so again only when the room of
/// the bars changes.
String roomOf(ShellSettings settings) => [
  for (final bar in readBars(settings))
    if (bar.on) '${bar.side} ${bar.thickness} ${bar.monitors}',
].join();

ShellSurfaceEnvironment withSettings(
  ShellSurfaceEnvironment now,
  ShellSettings settings,
) => ShellSurfaceEnvironment(
  output: now.output,
  workArea: now.workArea,
  isMainOutput: now.isMainOutput,
  workspaceId: now.workspaceId,
  fullscreen: now.fullscreen,
  overview: now.overview,
  desktopVisible: now.desktopVisible,
  wallpaperSelectorVisible: now.wallpaperSelectorVisible,
  locked: now.locked,
  settings: settings,
  defaultOutputSelected: now.defaultOutputSelected,
);

/// The core, as far as the plugin asks it to place windows. It never places a
/// window of [tiled], keeps a title bar of [title] above the content, and
/// keeps every window at least as large as [least].
class Core implements DenialBridge {
  final events = StreamController<DenialWindowEvent>.broadcast(sync: true);
  final tiled = <int>{};
  final placed = <(int, Rect)>[];
  double title = 0;
  Size least = Size.zero;
  int questions = 0;

  /// What the core does after a window got its place.
  void Function(int id, Rect content)? onPlaced;

  @override
  Stream<DenialWindowEvent> get windowEvents => events.stream;

  @override
  Stream<({int generation, String id, int? monitorId})> get pluginActions =>
      const Stream.empty();
  @override
  void publishPluginActions(
    int generation,
    List<Map<String, Object>> actions,
  ) {}

  @override
  Stream<DenialShortcutConfiguration> get shortcutConfigurations =>
      const Stream.empty();
  @override
  Future<DenialShortcutConfiguration> readShortcutConfiguration() async =>
      DenialShortcutConfiguration(
        revision: 1,
        shortcuts: const [],
        supportedActions: const [],
        supportedInputs: const [],
      );

  DenialWindowPlaceResult _answer(DenialWindow window, Rect frame) {
    if (tiled.contains(window.windowId)) {
      return DenialWindowPlaceResult.refused(window.windowId);
    }
    final content = Rect.fromLTWH(
      frame.left,
      frame.top + title,
      math.max(frame.width, least.width),
      math.max(frame.height - title, least.height),
    );
    final all = Rect.fromLTRB(
      content.left,
      content.top - title,
      content.right,
      content.bottom,
    );
    return DenialWindowPlaceResult(
      windowId: window.windowId,
      status: all == frame
          ? DenialWindowPlaceStatus.applied
          : DenialWindowPlaceStatus.adjusted,
      frame: all,
      contentRect: content,
      monitorId: 1,
    );
  }

  @override
  Future<DenialWindowPlaceResult> resolveWindowPlace(
    DenialWindow window,
    DenialWindowPlace place,
  ) async {
    questions++;
    return _answer(window, (place as DenialFreeWindowPlace).frame);
  }

  @override
  Future<DenialWindowPlaceResult> placeWindow(
    DenialWindow window,
    DenialWindowPlace place,
  ) async {
    final result = _answer(window, (place as DenialFreeWindowPlace).frame);
    placed.add((window.windowId, place.frame));
    if (!result.refused) onPlaced?.call(window.windowId, result.contentRect);
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected ${invocation.memberName}');
}

class AppAudio extends AppAudioController {
  @override
  AppAudioState build() => const AppAudioState(
    streams: [AppAudioStream(id: 1, name: 'Music', level: 0.6, muted: false)],
    loading: false,
    error: null,
  );
}

class AudioDevices extends AudioDevicesController {
  @override
  AudioDevicesState build() => const AudioDevicesState(
    devices: [
      AudioOutputDevice(
        name: 'a',
        description: 'Speakers',
        active: true,
        available: true,
      ),
      AudioOutputDevice(
        name: 'b',
        description: 'Headphones',
        active: false,
        available: true,
      ),
    ],
    loading: false,
    changing: false,
    error: null,
  );
}

class Microphones extends MicrophonesController {
  @override
  AudioInputState? build() => const AudioInputState(
    level: 0.5,
    muted: false,
    devices: [],
    recordings: [],
  );
}

/// The four ways a theme can look, with an accent of the user.
enum Look {
  dark(ShellTransparencyMode.blur, Brightness.dark),
  light(ShellTransparencyMode.blur, Brightness.light),
  glassDark(ShellTransparencyMode.glass, Brightness.dark),
  glassLight(ShellTransparencyMode.glass, Brightness.light);

  const Look(this.mode, this.brightness);
  final ShellTransparencyMode mode;
  final Brightness brightness;

  ShellThemeData theme({
    double opacity = 1,
    double corners = 1,
    Color? accent,
    String? font,
  }) => ShellThemeData(
    colors: brightness == Brightness.dark
        ? ShellColorScheme.dark
        : ShellColorScheme.light,
    accent: accent ?? ShellBrandColors.defaultAccent,
    fontFamily: font ?? '',
    cornerRadiusScale: corners,
    windowCornerRadiusScale: corners,
    panelOpacity: opacity,
    transparencyMode: mode,
    glass: ShellGlassConfiguration(
      appearance: brightness == Brightness.dark
          ? ShellGlassAppearance.dark
          : ShellGlassAppearance.light,
    ),
  );
}

/// The processes of an invented computer.
class Processes implements ProcessSource {
  int opened = 0, closed = 0, reads = 0;
  Wanted? wanted;
  bool overview = false, broken = false, ignores = false, tellsGpu = false;
  SignalResult result = SignalResult.sent;

  /// What never answers, as when the kernel or a driver holds the isolate up.
  bool readHangs = false, sendHangs = false, aliveHangs = false;
  final sent = <(int, Signal)>[];
  final ended = <int>{};
  SystemUse system = SystemUse(
    cpu: 0.18,
    cores: Float32List.fromList(const [0.2, 0.4, 0.1, 0.02]),
    hertz: 4.2e9,
    memoryUsed: 11 << 30,
    memoryTotal: 32 << 30,
    swapUsed: 1 << 29,
    swapTotal: 8 << 30,
    disks: const [
      DiskUse('System', 412000000000, 1000000000000, 0.41),
      DiskUse('Games', 1500000000000, 2000000000000, 0.75),
    ],
    nets: const [NetUse('Wired', 2400000, 160000)],
  );

  static Proc one(
    int pid,
    String name, {
    int parent = 1,
    String app = '',
    double cpu = 0,
    int megabytes = 10,
    Owner owner = Owner.own,
    Care care = Care.none,
  }) => Proc(
    pid: pid,
    start: pid,
    parent: parent,
    owner: owner,
    user: owner == Owner.system ? 'root' : 'somebody',
    name: name,
    command: '/usr/bin/$name',
    app: app,
    care: care,
    cpu: cpu,
    memory: megabytes << 20,
    read: 0,
    write: owner == Owner.own ? megabytes * 1000 : null,
    started: DateTime(2026, 12, 23, 9, pid % 60),
  );

  List<Proc> all = [
    one(1, 'init', parent: 0, owner: Owner.system, megabytes: 12),
    one(300, 'denial', care: Care.session, megabytes: 400, cpu: 0.03),
    one(310, 'pipewire', care: Care.service, megabytes: 20),
    one(320, 'helper', parent: 300, megabytes: 8),
    one(400, 'browser', app: 'org.example.Browser', cpu: 0.06, megabytes: 900),
    for (var i = 401; i < 412; i++)
      one(
        i,
        'tab',
        parent: 400,
        app: 'org.example.Browser',
        cpu: 0.002,
        megabytes: i - 330,
      ),
    one(500, 'editor', app: 'org.example.Editor', cpu: 0.012, megabytes: 640),
    one(510, 'player', app: 'org.example.Player', megabytes: 210),
    one(520, 'files', app: 'org.example.Files', megabytes: 96),
  ];

  @override
  Future<Reading> read(
    Wanted wanted, {
    bool overview = true,
    bool gpu = false,
  }) async {
    reads++;
    this.wanted = wanted;
    this.overview = overview;
    if (readHangs) return Completer<Reading>().future;
    return Reading(
      system: system,
      tellsGpu: tellsGpu,
      processes: wanted == Wanted.none || broken
          ? null
          : [
              for (final proc in all)
                if (!ended.contains(proc.pid) &&
                    (wanted == Wanted.all || proc.owner == Owner.own))
                  proc,
            ],
    );
  }

  @override
  Future<List<SignalResult>> send(List<ProcessKey> to, Signal signal) async {
    for (final key in to) {
      sent.add((key.pid, signal));
      if (sendHangs) continue;
      if (result == SignalResult.sent &&
          (signal == Signal.force || signal == Signal.end && !ignores)) {
        ended.add(key.pid);
      }
    }
    if (sendHangs) return Completer<List<SignalResult>>().future;
    return [for (final _ in to) result];
  }

  @override
  Future<List<ProcessKey>> alive(List<ProcessKey> those) async => aliveHangs
      ? await Completer<List<ProcessKey>>().future
      : [
          for (final key in those)
            if (!ended.contains(key.pid)) key,
        ];

  @override
  Future<void> close() async => closed++;
}

/// A monitor with an app window, and the plugin on it.
class Desk {
  Desk({
    ShellSurfaceEnvironment? first,
    Map<String, Object> options = const {},
    ShellThemeData? theme,
    this.background,
    this.wallpaper,
    this.second,
    this.actions,
    this.beside,
    ShellState? shell,
  }) : now = first ?? environment(),
       theme = theme ?? Look.dark.theme() {
    settings = Settings(now.settings.layout, options);
    this.shell = Shell(shell ?? ShellState.initial());
    now = withSettings(
      now,
      now.settings.copyWith(plugins: ShellPluginSettings(values: options)),
    );
    if (second case final other?) second = withSettings(other, now.settings);
    container.read(shellSettingsSyncStatusProvider.notifier).markReady();
    container.listen(shellSettingsProvider, (_, next) {
      if (next.layout != now.settings.layout ||
          roomOf(next) != roomOf(now.settings)) {
        Set<int> on(ShellSettings settings) => {
          for (final bar in readBars(settings))
            if (bar.on) bar.number,
        };
        if (on(now.settings).difference(on(next)).isEmpty) return _update(next);
        // A bar that slides out is there until the plugin frees its room.
        scheduleMicrotask(() {
          _waits = barsRoom.waits;
          if (!_waits) _update(settings.state);
        });
      }
    });
  }

  bool _waits = false;

  void _update(ShellSettings next) {
    now = withSettings(now, next);
    if (second case final other?) {
      second = withSettings(other, next);
      changes.add(second!);
    }
    changes.add(now);
    _news.value++;
  }

  final _news = ValueNotifier(0);

  /// What Denial gives to all plugins, and what is behind the bar.
  ShellThemeData theme;
  Widget? background;

  /// Another monitor, at the right of the first one.
  ShellSurfaceEnvironment? second;

  /// The actions of all plugins. Null is a shell without them.
  List<ShellAction>? actions;

  /// What another plugin shows on each monitor.
  final Widget Function(ShellSurfaceEnvironment environment)? beside;

  /// The bytes of the wallpaper. Without them reading it fails.
  Uint8List? wallpaper;
  int wallpaperReads = 0, batteryReads = 0, netReads = 0;
  final wallpapers = Wallpapers(
    WallpaperAssignment(all: const WallpaperResource.file('/invented.png')),
  );
  late final Shell shell;

  ShellSurfaceEnvironment now;
  late final Settings settings;
  final computer = Computer();
  final processes = Processes();
  final power = Power();
  final notifications = Notifications();
  final core = Core();
  final changes = StreamController<ShellSurfaceEnvironment>.broadcast();
  final repaint = GlobalKey();
  int windowClicks = 0, memoryReads = 0;

  /// What the computer has for updates, and what answers.
  UpdateTools tools = const UpdateTools();
  final programs = Programs();
  final photos = Photos();

  /// What hears the speakers.
  Future<Process> Function()? sound;
  bool savesPower = false;

  /// The logo in the panel. Without it, the panel shows the name.
  MarkPicture? logo;
  DenialProfile profile = (name: 'Invented Name', photo: '');

  PlayModes modes = (shuffle: false, repeat: PlayRepeat.none);

  late final container = ProviderContainer.test(
    retry: (_, _) => null,
    overrides: [
      startupEnvironmentProvider.overrideWithValue(
        StartupEnvironment(const {'USER': 'somebody'}),
      ),
      soundSourceProvider.overrideWith((_) => sound),
      savingPowerProvider.overrideWith((_) async => savesPower),
      updateToolsProvider.overrideWith((_) => tools),
      updateRunnerProvider.overrideWithValue(programs),
      photoPickerProvider.overrideWithValue(photos),
      denialProfileProvider.overrideWith((_) => Stream.value(profile)),
      playModesProvider.overrideWith2((player) => Modes(player, modes)),
      brandingProvider.overrideWith((_) async => logo),
      shellSettingsProvider.overrideWith(() => settings),
      networkConnectivityProvider.overrideWith(Network.new),
      bluetoothProvider.overrideWith(Bluetooth.new),
      desktopNotificationsProvider.overrideWith(() => notifications),
      sessionPowerProvider.overrideWith(() => power),
      processSourceProvider.overrideWithValue(() {
        processes.opened++;
        return processes;
      }),
      meminfoReaderProvider.overrideWithValue(() async {
        memoryReads++;
        return 'MemTotal: 1000 kB\nMemAvailable: 380 kB\n';
      }),
      netBytesReaderProvider.overrideWithValue(() async {
        netReads++;
        return (down: netReads * 2400000, up: netReads * 160000);
      }),
      batteryReaderProvider.overrideWithValue(() async {
        batteryReads++;
        return null;
      }),
      wallpaperReaderProvider.overrideWithValue((_) async {
        wallpaperReads++;
        return wallpaper ?? (throw const FileSystemException('none'));
      }),
      wallpaperControllerProvider.overrideWith(() => wallpapers),
      shellControllerProvider.overrideWith(() => shell),
      denialBridgeProvider.overrideWithValue(core),
      appAudioProvider.overrideWith(AppAudio.new),
      audioDevicesProvider.overrideWith(AudioDevices.new),
      microphonesProvider.overrideWith(Microphones.new),
      displayLayoutProvider.overrideWith(
        () =>
            Displays(
                DisplayLayout(
                  epoch: 1,
                  globalOrigin: Offset.zero,
                  logicalSize: now.output.logicalRect.size,
                  pixelSize: now.output.pixelSize,
                  engineScale: now.output.scale,
                  tickerMonitorId: now.output.monitorId,
                  systemBarMonitorId: now.output.monitorId,
                  systemBarSide:
                      now.settings.layout.systemBarSide ?? PanelEdge.top,
                  outputs: [now.output, ?second?.output],
                ),
              )
              ..freed = () {
                if (!_waits) return;
                _waits = false;
                _update(settings.state);
              },
      ),
    ],
  );

  BarLayout get layout => container.read(barLayoutProvider);

  static const surfaces = <ShellSurface>[
    FlexBarCorners(),
    FlexBarCorners2(),
    FlexBarCorners3(),
    FlexBarCorners4(),
    FlexBarSurface(),
    FlexBarSurface2(),
    FlexBarSurface3(),
    FlexBarSurface4(),
    FlexBarPopupSurface(),
  ];

  Widget _surface(ShellSurface surface, ShellSurfaceEnvironment now) {
    final place = surface.place(now);
    if (place == null) return const SizedBox.shrink();
    return Positioned.fromRect(
      key: ValueKey(surface.id),
      rect: place.bounds.shift(-now.output.logicalRect.topLeft),
      child: TickerMode(
        enabled: place.visible,
        child: Offstage(
          offstage: !place.visible,
          child: Builder(
            builder: (context) => surface.build(
              context,
              surface: ShellSurfaceContext(
                environment: now,
                events: changes.stream.where(
                  (e) => e.output.monitorId == now.output.monitorId,
                ),
                services: computer,
              ),
            ),
          ),
        ),
      ),
    );
  }

  double textScale = 1;

  Future<void> show(WidgetTester tester) async {
    addTearDown(barPopup.close);
    addTearDown(taskManager.close);
    addTearDown(barTip.hide);
    addTearDown(barHistory.forget);
    addTearDown(barsRoom.forget);
    addTearDown(tester.view.reset);
    final size = Size(
      now.output.logicalRect.width + (second?.output.logicalRect.width ?? 0),
      now.output.logicalRect.height,
    );
    final scale = now.output.scale;
    tester.view
      ..devicePixelRatio = scale
      ..physicalSize = size * scale;
    await tester.pumpWidget(_app());
    await tester.pump();
  }

  Future<void> change(WidgetTester tester, ShellSurfaceEnvironment next) async {
    now = next;
    settings.put(next.settings.layout);
    now = withSettings(next, settings.state);
    changes.add(now);
    await tester.pumpWidget(_app());
    await tester.pump();
  }

  /// The theme changes while everything runs.
  Future<void> wear(WidgetTester tester, ShellThemeData next) async {
    theme = next;
    await tester.pumpWidget(_app());
    await tester.pump();
  }

  Widget _app() => UncontrolledProviderScope(
    container: container,
    child: ShellTheme(
      data: theme,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.toMaterialTheme(),
        // As in Denial, where the bar gets its words and clock from here.
        builder: (context, child) => DenialLocalizationScope(
          locale: const Locale('en'),
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
        home: RepaintBoundary(
          key: repaint,
          child: Material(
            color: const Color(0xff33414f),
            child: ListenableBuilder(
              listenable: _news,
              builder: (context, _) => Stack(
                children: [
                  if (background case final background?)
                    Positioned.fill(child: background),
                  Positioned.fill(
                    child: GestureDetector(
                      key: const ValueKey('window'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => windowClicks++,
                    ),
                  ),
                  for (final surface in surfaces) _surface(surface, now),
                  ?beside?.call(now),
                  if (second case final second?)
                    Positioned.fromRect(
                      key: const ValueKey('second'),
                      rect: second.output.logicalRect,
                      child: Stack(
                        children: [
                          for (final surface in surfaces)
                            _surface(surface, second),
                          ?beside?.call(second),
                        ],
                      ),
                    ),
                  // After the bar, as in Denial.
                  if (actions case final actions?)
                    Positioned(
                      width: 0,
                      height: 0,
                      child: ShellActionsBinding(
                        actions: actions,
                        services: computer,
                        child: const SizedBox.shrink(),
                      ),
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

Finder module(String id) => find.byWidgetPredicate(
  (w) => (w is Positioned || w is AnimatedPositioned) && w.key == ValueKey(id),
  description: 'module $id',
);

Set<String> shownModules() => {
  for (final entry in BarLayout.initial.entries)
    if (module(entry.id).evaluate().isNotEmpty) entry.id,
};

Map<String, Object> layoutOf(BarLayout layout) => {
  layoutOption.id: layout.encode(),
};

/// Every item on.
BarLayout get fullLayout => BarLayout.initial.entries.fold(
  BarLayout.initial,
  (layout, entry) => layout.withEnabled(entry.id, true),
);

BarLayout get emptyLayout => BarLayout.initial.entries.fold(
  BarLayout.initial,
  (layout, entry) => layout.withEnabled(entry.id, false),
);

ApplicationWindow window({
  int id = 1,
  String app = 'editor',
  String title = 'An invented document',
  bool active = true,
  bool minimized = false,
  bool attention = false,
}) => ApplicationWindow(
  id: id,
  appId: app,
  title: title,
  active: active,
  minimized: minimized,
  wantsAttention: attention,
);

/// The real fonts, because the default one of the tests has square letters.
Future<void> loadFonts() async {
  final icons = File(
    '${Platform.environment['FLEXBAR_FONT_ROOT']}/MaterialIcons-Regular.otf',
  );
  if (!icons.existsSync()) {
    throw StateError('Set FLEXBAR_FONT_ROOT to the Material fonts of Flutter');
  }
  Future<void> load(String family, List<File> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        file.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
      );
    }
    await loader.load();
  }

  await load('MaterialIcons', [icons]);
  final roboto = File('${icons.parent.path}/Roboto-Regular.ttf');
  for (final family in ['Roboto', 'Ahem', 'Noto Sans', 'sans-serif']) {
    await load(family, [roboto]);
  }
  // `Isolate.resolvePackageUri` does not work in a widget test.
  final file = File('.dart_tool/package_config.json').absolute;
  final config = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final sdk = (config['packages'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((package) => package['name'] == 'denial_flutter_sdk');
  final root = file.uri.resolve('${sdk['rootUri']}/');
  final mono = Directory.fromUri(root.resolve('assets/fonts/'));
  await load('packages/denial_flutter_sdk/JetBrainsMono', [
    for (final weight in ['Regular', 'Medium', 'Bold'])
      File('${mono.path}JetBrainsMono-$weight.ttf'),
  ]);
}
