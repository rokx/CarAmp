import 'dart:io';

import 'package:finamp/screens/car_settings_screen.dart';
import 'package:finamp/services/car_settings.dart';
import 'package:finamp/components/toggleable_list_tile.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/network_manager.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tabler_icons/flutter_tabler_icons.dart';
import 'package:get_it/get_it.dart';

class OfflineModeSwitchListTile extends ConsumerWidget {
  const OfflineModeSwitchListTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    AutoOfflineOption automation = ref.watch(finampSettingsProvider.autoOffline);
    bool overrideActive = !ref.watch(finampSettingsProvider.autoOfflineListenerActive);
    bool reevaluating = ref.watch(networkConnectivityProvider).isLoading;

    IconData getCurrentIcon() {
      if (automation == AutoOfflineOption.disabled) {
        return TablerIcons.cloud_off;
      } else if (overrideActive) {
        return TablerIcons.robot_off;
      } else if (reevaluating) {
        return Icons.sync_sharp;
      } else {
        return TablerIcons.robot;
      }
    }

    final isOffline = ref.watch(finampSettingsProvider.isOffline);

    final tunnel = ref.watch(tunnelStatusProvider);
    if (tunnel == TunnelStatus.waitingForVpn || tunnel == TunnelStatus.waitingForServer) {
      return ListTile(
        leading: const Icon(Icons.vpn_key_rounded),
        title: Text(tunnel == TunnelStatus.waitingForVpn ? 'Waiting for WireGuard' : 'Waiting for Jellyfin'),
        onTap: () => CarSettingsScreen.open(context),
      );
    }
    return ToggleableListTile(
      leading: Padding(
        padding: const EdgeInsets.only(left: 10.0, right: 8.0, top: 8.0, bottom: 8.0),
        child: Icon(getCurrentIcon(), size: 26.0),
      ),
      title: isOffline ? AppLocalizations.of(context)!.offlineMode : AppLocalizations.of(context)!.offlineMode,
      titleStyle: TextStyle(fontSize: 15.0),
      trailing: Switch.adaptive(
        value: isOffline,
        onChanged: setManualOfflineMode,
        padding: const EdgeInsets.symmetric(horizontal: 0.0, vertical: -8.0),
      ),
      state: isOffline,
      onToggle: (bool currentState) async => setManualOfflineMode(!currentState),
    );
  }
}

void setManualOfflineMode(bool value) {
  AutoOfflineOption automationStatus = FinampSettingsHelper.finampSettings.autoOffline;

  if (automationStatus != AutoOfflineOption.disabled) {
    // On the head unit, leaving manual offline mode resumes automatic recovery.
    FinampSetters.setAutoOfflineListenerActive(Platform.isAndroid && !value);
  }
  if (carSettings.waiting) {
    carSettings.setOfflineWhileWaiting(value);
  } else {
    FinampSetters.setIsOffline(value);
  }
  GetIt.instance<MusicPlayerBackgroundTask>().refreshPlaybackStateAndMediaNotification();
}
