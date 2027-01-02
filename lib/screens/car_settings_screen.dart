import 'dart:io';

import 'package:finamp/services/car_audio_cache.dart';
import 'package:finamp/components/AudioServiceSettingsScreen/load_queue_on_startup_selector.dart';
import 'package:finamp/services/car_settings.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class CarSettingsScreen extends ConsumerWidget {
  const CarSettingsScreen({super.key});

  static void open(BuildContext context) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CarSettingsScreen()));
  }

  Future<void> _editAddress(BuildContext context) async {
    final active = await activeVpnAddresses();
    if (!context.mounted) return;
    final result = await showDialog<String>(context: context, builder: (_) => _AddressDialog(active));
    if (result != null) carSettings.configure(enabled: carSettings.enabled, address: result);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final restore = ref.watch(finampSettingsProvider.autoloadLastQueueOnStartup);
    final autoplay = ref.watch(finampSettingsProvider.autoplayRestoredQueue);
    return Scaffold(
      appBar: AppBar(title: const Text('CarAmp • Playback & WireGuard')),
      body: ListenableBuilder(
        listenable: carSettings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          children: [
            SwitchListTile(
              title: const Text('Save playback every 10 seconds'),
              subtitle: const Text(
                'Save the current song and position locally while playing and on pause. Turn off for normal Finamp saves.',
              ),
              value: carSettings.checkpoints,
              onChanged: carSettings.setCheckpoints,
            ),
            ListenableBuilder(
              listenable: carAudioCache,
              builder: (context, _) {
                final cache = carAudioCache;
                return SwitchListTile(
                  title: const Text('Cache music while playing'),
                  subtitle: Text(
                    [
                      '${cache.count} saved tracks • ${(cache.bytes / 1000000).toStringAsFixed(1)} MB',
                      'Keeps 10% or 1 GB free, whichever is larger. Removes least-played songs first. Favorites, favorite albums and manual downloads are protected.',
                      if (cache.reserveBytes != null)
                        'Storage reserve • ${(cache.reserveBytes! / 1000000000).toStringAsFixed(1)} GB',
                      if (cache.warning != null) cache.warning!,
                    ].join('\n'),
                  ),
                  value: cache.enabled,
                  onChanged: cache.setEnabled,
                );
              },
            ),
            const LoadQueueOnStartupSelector(),
            SwitchListTile(
              title: const Text('Play automatically after restore'),
              subtitle: const Text('Leave off to come back to the saved position paused.'),
              value: autoplay,
              onChanged: restore ? FinampSetters.setAutoplayRestoredQueue : null,
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.vpn_key_rounded),
              title: const Text('WireGuard tunnel IP'),
              subtitle: Text(
                carSettings.address.isEmpty
                    ? 'Choose the connected VPN address or enter it manually'
                    : carSettings.address,
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () => _editAddress(context),
            ),
            SwitchListTile(
              title: const Text('Wait for WireGuard'),
              subtitle: Text(switch (carSettings.status) {
                TunnelStatus.disabled =>
                  'Wait for this VPN address and Jellyfin before streaming. Downloads stay playable.',
                TunnelStatus.waitingForVpn => 'Waiting for the configured VPN address',
                TunnelStatus.waitingForServer => 'VPN detected • Waiting for Jellyfin',
                TunnelStatus.connected => 'Configured VPN detected',
              }),
              value: carSettings.enabled,
              onChanged: (value) async {
                if (value && carSettings.address.isEmpty) await _editAddress(context);
                if (carSettings.address.isNotEmpty) carSettings.configure(enabled: value, address: carSettings.address);
              },
            ),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Connect WireGuard separately. CarAmp checks the VPN address and Jellyfin access. It cannot verify the WireGuard handshake or block all device traffic.',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddressDialog extends StatefulWidget {
  const _AddressDialog(this.active);
  final List<String> active;

  @override
  State<_AddressDialog> createState() => _AddressDialogState();
}

class _AddressDialogState extends State<_AddressDialog> {
  final controller = TextEditingController(text: carSettings.address);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('WireGuard tunnel IP'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Use this head unit’s interface address from WireGuard. Omit the prefix length.'),
          for (final ip in widget.active)
            TextButton.icon(
              icon: const Icon(Icons.vpn_key),
              label: Text(ip),
              onPressed: () => Navigator.pop(context, ip),
            ),
          TextField(
            controller: controller,
            autocorrect: false,
            decoration: const InputDecoration(hintText: '10.7.0.2'),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: InternetAddress.tryParse(controller.text.trim()) == null
              ? null
              : () => Navigator.pop(context, controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
