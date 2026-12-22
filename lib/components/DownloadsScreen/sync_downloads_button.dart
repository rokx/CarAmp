import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/services/downloads_service.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';

// Both the dashboard and the download manager can initiate the same sync.
final downloadSyncRunningProvider = StateProvider<bool>((ref) => false);

Future<void> syncDownloads(WidgetRef ref) async {
  final running = ref.read(downloadSyncRunningProvider.notifier);
  if (running.state || ref.read(finampSettingsProvider.isOffline)) return;
  running.state = true;
  try {
    final service = GetIt.instance<DownloadsService>();
    await service.resyncAll();
    final failed = (service.downloadStatuses[DownloadItemState.syncFailed] ?? 0) > 0;
    GlobalSnackbar.message((context) => failed ? context.l10n.syncFailedWarningShort : context.l10n.syncComplete);
  } catch (error) {
    GlobalSnackbar.error(error);
  } finally {
    running.state = false;
  }
}

class SyncDownloadsButton extends ConsumerWidget {
  const SyncDownloadsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final disabled = ref.watch(downloadSyncRunningProvider) || ref.watch(finampSettingsProvider.isOffline);
    return IconButton(
      onPressed: disabled ? null : () => syncDownloads(ref),
      icon: const Icon(Icons.sync),
      tooltip: context.l10n.syncDownloads,
    );
  }
}
