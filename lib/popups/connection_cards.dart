// SPDX-License-Identifier: GPL-3.0-only
import 'dart:async';

import 'package:denial_flutter_sdk/services.dart';
import 'package:denial_flutter_sdk/state.dart';
import 'package:denial_flutter_sdk/system_services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../state/popup.dart';
import 'parts.dart';

/// Wi-Fi on and off, and the networks around. A saved or open network
/// connects with one click, and another one asks for its password here.
class NetworkCard extends ConsumerStatefulWidget {
  const NetworkCard({super.key});
  @override
  ConsumerState<NetworkCard> createState() => _NetworkCardState();
}

class _NetworkCardState extends ConsumerState<NetworkCard> {
  final _password = TextEditingController();

  /// The network that asks for a password.
  String? _asking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = ref.read(networkConnectivityProvider);
      if (state.snapshot.wirelessEnabled && !state.scanning) {
        unawaited(ref.read(networkConnectivityProvider.notifier).scan());
      }
    });
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _connect(WifiNetwork network) {
    final text = _password.text;
    unawaited(
      ref
          .read(networkConnectivityProvider.notifier)
          .connect(network, password: text.isEmpty ? null : text),
    );
    _password.clear();
    setState(() => _asking = null);
  }

  void _press(WifiNetwork network) {
    final controller = ref.read(networkConnectivityProvider.notifier);
    if (network.connected) {
      unawaited(controller.disconnect(network));
    } else if (network.security.requiresPassword && !network.saved) {
      _password.clear();
      setState(
        () => _asking = _asking == network.identity ? null : network.identity,
      );
    } else {
      _connect(network);
    }
  }

  static String? _note(WifiNetwork network, bool busy) => busy
      ? (network.connected ? 'Disconnecting' : 'Connecting')
      : network.connected
      ? 'Connected'
      : !network.supported
      ? 'This kind of network is not supported here'
      : network.saved
      ? 'Saved'
      : network.security.requiresPassword
      ? 'Needs a password'
      : null;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(networkConnectivityProvider);
    final controller = ref.read(networkConnectivityProvider.notifier);
    final snapshot = state.snapshot, look = PopupLook.of(context);
    final networks =
        [
          for (final network in snapshot.networks)
            if (network.ssid.isNotEmpty) network,
        ]..sort(
          (a, b) => a.connected == b.connected
              ? b.strength.compareTo(a.strength)
              : (a.connected ? -1 : 1),
        );
    final wifi = snapshot.wifiDeviceAvailable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupHead(
          wifi ? 'Wi-Fi' : 'Network',
          actions: [
            if (wifi && snapshot.wirelessEnabled)
              PopupIconButton(
                Icons.refresh_rounded,
                state.scanning ? 'Looking for networks' : 'Look again',
                onTap: state.scanning
                    ? null
                    : () => unawaited(controller.scan()),
              ),
            if (wifi)
              PopupSwitch(
                value: snapshot.wirelessEnabled,
                label: 'Wi-Fi',
                onChanged: state.radioChanging
                    ? null
                    : (on) => unawaited(controller.setWirelessEnabled(on)),
              ),
          ],
        ),
        if (!wifi)
          PopupRow(
            icon: Icons.lan_rounded,
            label: 'Wired network',
            value: switch (snapshot.status) {
              NetworkConnectivityStatus.online => 'Connected',
              NetworkConnectivityStatus.connecting => 'Connecting',
              NetworkConnectivityStatus.local ||
              NetworkConnectivityStatus.limited ||
              NetworkConnectivityStatus.captivePortal => 'No internet',
              _ => 'Not connected',
            },
          )
        else if (!snapshot.wirelessEnabled)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('Wi-Fi is off', style: look.note),
          )
        else if (networks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              state.scanning ? 'Looking for networks' : 'No networks found',
              style: look.note,
            ),
          )
        else
          for (final network in networks) ...[
            PopupRow(
              key: ValueKey(network.identity),
              icon: network.strength >= 65
                  ? Icons.network_wifi_rounded
                  : network.strength >= 35
                  ? Icons.network_wifi_2_bar_rounded
                  : Icons.network_wifi_1_bar_rounded,
              label: network.ssid,
              note: _note(
                network,
                state.busyNetworks.contains(network.identity),
              ),
              selected: network.connected,
              trailing: network.security.requiresPassword
                  ? Icon(
                      Icons.lock_outline_rounded,
                      size: 14,
                      color: look.colors.dim,
                      semanticLabel: 'Secured',
                    )
                  : null,
              onTap:
                  state.busyNetworks.isNotEmpty ||
                      !network.supported ||
                      !network.connected && !network.available
                  ? null
                  : () => _press(network),
            ),
            if (_asking == network.identity)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 0, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: PopupField(
                        controller: _password,
                        label: 'Password',
                        secret: true,
                        onSubmitted: (_) => _connect(network),
                      ),
                    ),
                    const SizedBox(width: 8),
                    PopupButton(
                      'Connect',
                      main: true,
                      onTap: () => _connect(network),
                    ),
                  ],
                ),
              ),
          ],
        if (state.error case final error?)
          PopupError(error, onClose: controller.clearError),
      ],
    );
  }
}

/// Bluetooth on and off, and the devices that are paired. A new device needs
/// a code to compare, which Denial's dashboard shows.
class BluetoothCard extends ConsumerWidget {
  const BluetoothCard({super.key});

  static IconData _icon(String name) => switch (name) {
    _ when name.contains('head') || name.contains('audio') =>
      Icons.headphones_rounded,
    _ when name.contains('keyboard') => Icons.keyboard_rounded,
    _ when name.contains('mouse') => Icons.mouse_rounded,
    _ when name.contains('gaming') => Icons.sports_esports_rounded,
    _ when name.contains('phone') => Icons.smartphone_rounded,
    _ => Icons.bluetooth_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(bluetoothProvider);
    final controller = ref.read(bluetoothProvider.notifier);
    final look = PopupLook.of(context);
    final devices =
        [
          for (final device in state.devices)
            if (device.paired || device.connected) device,
        ]..sort(
          (a, b) => a.connected == b.connected
              ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
              : (a.connected ? -1 : 1),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        PopupHead(
          'Bluetooth',
          actions: [
            PopupSwitch(
              value: state.powered,
              label: 'Bluetooth',
              onChanged: state.powerChanging || !state.available
                  ? null
                  : (on) => unawaited(controller.setPowered(on)),
            ),
          ],
        ),
        if (!state.powered || devices.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              state.powered ? 'No paired devices' : 'Bluetooth is off',
              style: look.note,
            ),
          )
        else
          for (final device in devices)
            PopupRow(
              key: ValueKey(device.objectPath),
              icon: _icon(device.icon),
              label: device.name,
              note: state.busyDevices.contains(device.objectPath)
                  ? (device.connected ? 'Disconnecting' : 'Connecting')
                  : device.connected
                  ? 'Connected'
                  : 'Paired',
              selected: device.connected,
              onTap: state.busyDevices.contains(device.objectPath)
                  ? null
                  : () => unawaited(controller.toggleConnection(device)),
            ),
        const SizedBox(height: 6),
        PopupRow(
          icon: Icons.add_rounded,
          label: 'Add a device in the dashboard',
          height: 40,
          onTap: () {
            final services = ShellServicesScope.of(context);
            barPopup.close();
            services.openDashboard();
          },
        ),
        if (state.error case final error?)
          PopupError(error, onClose: controller.clearError),
      ],
    );
  }
}
