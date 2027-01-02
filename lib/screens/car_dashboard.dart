import 'package:finamp/services/queue_service.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/components/car_mark.dart';
import 'package:finamp/services/car_audio_cache.dart';
import 'package:finamp/services/theme_provider.dart' show PlayerScreenTheme;
import 'package:finamp/services/car_settings.dart';
import 'package:finamp/components/MusicScreen/offline_mode_switch_list_tile.dart';
import 'package:finamp/components/album_image.dart';
import 'package:finamp/components/car_controls.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/components/print_duration.dart';
import 'package:finamp/services/audio_service_helper.dart';
import 'package:finamp/services/current_album_image_provider.dart' show currentAlbumImageProvider;
import 'package:finamp/services/current_track_metadata_provider.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/media_state_stream.dart';
import 'package:finamp/services/music_player_background_task.dart';
import 'package:finamp/services/network_manager.dart';
import 'package:finamp/services/process_artist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:audio_service/audio_service.dart';

import 'car_library_screen.dart';

final _loopMode = StreamProvider((ref) => GetIt.I<QueueService>().getLoopModeStream());

List<String> _upNext(FinampQueueInfo? queue, FinampLoopMode? repeat) {
  if (queue == null || queue.currentTrack == null) return [];
  final current = queue.currentTrack!;
  final songs = switch (repeat) {
    FinampLoopMode.one => [current],
    FinampLoopMode.all => [...queue.nextUp, ...queue.queue, ...queue.previousTracks, current],
    _ => queue.nextUp.followedBy(queue.queue),
  };
  final next = songs.where((song) => !carAudioCache.marked(song.baseItem)).take(3).map((song) {
    final artist = song.item.artist;
    return artist == null || artist.isEmpty ? song.item.title : '${song.item.title}  ·  $artist';
  }).toList();
  if (next.isNotEmpty && (repeat == FinampLoopMode.one || repeat == FinampLoopMode.all)) {
    return List.generate(3, (i) => next[i % next.length]);
  }
  return next;
}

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
      await GetIt.I<AudioServiceHelper>().shuffleAll(
        onlyShowFavorites: favorites,
        allLibraries: true,
        onStarted: (items) {
          final albums = items.map((item) => item.albumId).nonNulls.toSet();
          final count = items.length;
          final label = count == 1 ? '1 track' : '$count tracks';
          final albumCount = albums.length == 1 ? '1 album' : '${albums.length} albums';
          GlobalSnackbar.message(
            (_) => items.any((item) => item.albumId == null) ? 'Shuffling $label' : 'Shuffling $label from $albumCount',
          );
        },
      );
    } catch (error) {
      GlobalSnackbar.error(error);
    } finally {
      if (mounted) setState(() => starting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final audio = GetIt.I<MusicPlayerBackgroundTask>();
    final offline = ref.watch(finampSettingsProvider.isOffline);
    final current = ref.watch(currentTrackProvider).valueOrNull;
    final track = current?.item;
    final cache = ref.watch(cacheRevisionProvider);
    final marked = current != null && cache.marked(current.baseItem);
    final upcoming = _upNext(ref.watch(QueueService.queueProvider), ref.watch(_loopMode).valueOrNull);
    ref.listen(currentTrackMetadataProvider, (_, _) {});
    final playing = ref.watch(
      mediaStateProvider.select((state) => state.playbackState.playing && state.fadeDirection != FadeDirection.fadeOut),
    );

    final waitingFor = switch (ref.watch(tunnelStatusProvider)) {
      TunnelStatus.waitingForVpn => 'Waiting for VPN',
      TunnelStatus.waitingForServer => 'Waiting for Jellyfin',
      _ => null,
    };
    return ListenableBuilder(
      listenable: carSettings,
      builder: (context, _) {
        final selected = carSettings.waiting ? carSettings.manuallyOffline : offline;
        return PlayerScreenTheme(
          child: CarControls(
            waitingFor: waitingFor,
            upcoming: upcoming,
            title: track?.title,
            subtitle: track == null
                ? (offline ? 'Downloaded music' : 'All music • Jellyfin')
                : processArtist(track.artist, context),
            artwork: AlbumImage(imageListenable: currentAlbumImageProvider, borderRadius: BorderRadius.circular(20)),
            progress: _Progress(duration: track?.duration),
            playing: playing,
            offline: selected,
            onLibrary: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CarLibraryScreen())),
            onOffline: () => setManualOfflineMode(!selected),
            onShuffle: starting ? null : shuffle,
            onPrevious: audio.skipToPrevious,
            onToggle: audio.togglePlayback,
            onNext: audio.skipToNext,
            onMark: current == null || marked ? null : () => changeCarMark(current.baseItem, true),
          ),
        );
      },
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
