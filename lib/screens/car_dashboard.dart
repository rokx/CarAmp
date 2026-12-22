import 'package:finamp/services/car_settings.dart';
import 'package:finamp/components/DownloadsScreen/sync_downloads_button.dart';
import 'package:finamp/components/MusicScreen/offline_mode_switch_list_tile.dart';
import 'package:finamp/components/album_image.dart';
import 'package:finamp/components/car_controls.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/components/print_duration.dart';
import 'package:finamp/services/audio_service_helper.dart';
import 'package:finamp/services/current_album_image_provider.dart' show currentAlbumImageProvider;
import 'package:finamp/services/current_track_metadata_provider.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/finamp_user_helper.dart';
import 'package:finamp/services/media_state_stream.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/network_manager.dart';
import 'package:finamp/services/process_artist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:audio_service/audio_service.dart';

import 'car_settings_screen.dart';
import 'downloads_screen.dart';
import 'music_screen.dart';

class CarDashboard extends ConsumerStatefulWidget {
  const CarDashboard({super.key});

  @override
  ConsumerState<CarDashboard> createState() => _CarDashboardState();
}

class _CarDashboardState extends ConsumerState<CarDashboard> {
  bool starting = false;

  Future<void> shuffle(bool favorites) async {
    if (starting) return;
    setState(() => starting = true);
    try {
      await GetIt.I<AudioServiceHelper>().shuffleAll(onlyShowFavorites: favorites);
    } catch (error) {
      GlobalSnackbar.error(error);
    } finally {
      if (mounted) setState(() => starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final audio = GetIt.I<MusicPlayerBackgroundTask>();
    final syncing = ref.watch(downloadSyncRunningProvider);
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final track = ref.watch(currentTrackProvider).valueOrNull?.item;
    ref.listen(currentTrackMetadataProvider, (_, _) {});
    final playing = ref.watch(
      mediaStateProvider.select((state) => state.playbackState.playing && state.fadeDirection != FadeDirection.fadeOut),
    );

    return CarControls(
      waitingFor: switch (ref.watch(tunnelStatusProvider)) {
        TunnelStatus.waitingForVpn => 'Waiting for VPN',
        TunnelStatus.waitingForServer => 'Waiting for Jellyfin',
        _ => null,
      },
      title: track?.title,
      subtitle: track == null
          ? GetIt.I<FinampUserHelper>().currentUser?.currentView?.name ?? 'Jellyfin'
          : processArtist(track.artist, context),
      artwork: AlbumImage(imageListenable: currentAlbumImageProvider, borderRadius: BorderRadius.circular(20)),
      progress: _Progress(duration: track?.duration),
      playing: playing,
      offline: offline,
      syncing: syncing,
      onLibrary: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MusicScreen())),
      onDownloads: () => Navigator.pushNamed(context, DownloadsScreen.routeName),
      onSync: () => syncDownloads(ref),
      onOffline: () => carSettings.waiting ? CarSettingsScreen.open(context) : setManualOfflineMode(!offline),
      onShuffle: starting ? null : shuffle,
      onPrevious: audio.skipToPrevious,
      onToggle: audio.togglePlayback,
      onNext: audio.skipToNext,
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.duration});
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final total = duration?.inSeconds ?? 0;
    if (total <= 0) return const SizedBox.shrink();
    return StreamBuilder<int>(
      stream: AudioService.position.map((p) => p.inSeconds).distinct(),
      builder: (context, snapshot) {
        final seconds = (snapshot.data ?? 0).clamp(0, total);
        return Row(
          spacing: 12,
          children: [
            Text(printDuration(Duration(seconds: seconds))),
            Expanded(
              child: LinearProgressIndicator(
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
                value: seconds / total,
              ),
            ),
            Text(printDuration(duration)),
          ],
        );
      },
    );
  }
}
