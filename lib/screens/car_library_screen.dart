import 'package:finamp/components/car_mark.dart';
import 'package:finamp/services/car_audio_cache.dart';
import 'package:finamp/components/MusicScreen/sort_and_filter_row.dart';
import 'package:finamp/components/album_image.dart';
import 'package:finamp/components/now_playing_bar.dart';
import 'package:finamp/components/global_snackbar.dart';
import 'package:finamp/extensions/localizations.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart';
import 'package:finamp/models/music_models.dart';
import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:finamp/services/music_providers.dart';
import 'package:finamp/services/music_screen_provider.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';

import 'settings_screen.dart';

class CarLibraryScreen extends ConsumerStatefulWidget {
  const CarLibraryScreen({super.key, this.collection});
  final FinampPlayableDto? collection;

  @override
  ConsumerState<CarLibraryScreen> createState() => _CarLibraryScreenState();
}

class _CarLibraryScreenState extends ConsumerState<CarLibraryScreen> {
  ContentType tab = ContentType.albums;
  bool busy = false;

  void drive() => Navigator.of(context).popUntil((route) => route.isFirst);

  Future<void> play(Future<void> Function(QueueService) start) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await start(GetIt.I<QueueService>());
      if (mounted && ModalRoute.isCurrentOf(context) == true) drive();
    } catch (error) {
      GlobalSnackbar.error(error);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parent = widget.collection;
    final offline = ref.watch(finampSettingsProvider.isOffline);
    return Scaffold(
      bottomNavigationBar: NowPlayingBar(onDrive: drive),
      body: SafeArea(
        minimum: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = (box.maxHeight / 460).clamp(1.0, 1.35);
            final bar = (box.maxHeight * .16).clamp(58.0, 90.0);
            final wide = box.maxWidth >= 700;
            return Column(
              spacing: 10,
              children: [
                SizedBox(
                  height: bar,
                  child: Row(
                    spacing: 10,
                    children: [
                      SizedBox(
                        width: box.maxWidth * .24,
                        child: _button('Drive', Icons.directions_car_rounded, drive, active: true),
                      ),
                      if (parent != null)
                        SizedBox(
                          width: box.maxWidth * .19,
                          child: _button('Back', Icons.arrow_back_rounded, () => Navigator.pop(context)),
                        ),
                      Expanded(
                        child: Text(
                          parent?.item.name ?? (offline ? 'Downloaded music' : 'All music • Jellyfin'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 26 * scale, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (parent == null)
                        SizedBox(
                          width: box.maxWidth * .26,
                          child: _button(
                            context.l10n.settings,
                            Icons.settings_rounded,
                            () => Navigator.pushNamed(context, SettingsScreen.routeName),
                          ),
                        ),
                    ],
                  ),
                ),
                if (busy) const LinearProgressIndicator(),
                Expanded(
                  child: AbsorbPointer(
                    absorbing: busy,
                    child: Consumer(
                      builder: (_, ref, _) =>
                          parent == null ? _browse(ref, bar, scale, wide) : _tracks(ref, parent, bar, scale),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _browse(WidgetRef ref, double bar, double scale, bool wide) {
    const tabs = {
      ContentType.albums: Icons.album_rounded,
      ContentType.albumArtists: Icons.people_alt_rounded,
      ContentType.playlists: Icons.queue_music_rounded,
      ContentType.tracks: Icons.music_note_rounded,
    };
    final request = MusicScreenPlayable<FinampPlayableDto>(
      tab: tab,
      library: allLibraryPlaceholder,
      sortConfig: ResolvedSortConfig.defaultSort,
      source: QueueItemSource.rawId(
        type: QueueItemSourceType.filteredList,
        name: QueueItemSourceName(
          type: QueueItemSourceNameType.preTranslated,
          pretranslatedName: tab.toLocalisedString(context.l10n),
        ),
        id: 'car-${tab.name}',
      ),
    );
    final provider = pagedContentProvider(request);
    final state = ref.watch(provider);
    final pager = ref.read(provider.notifier);
    return Column(
      spacing: 10,
      children: [
        SizedBox(
          height: bar,
          child: Row(
            spacing: 8,
            children: [
              for (final entry in tabs.entries)
                Expanded(
                  child: _button(
                    entry.key == ContentType.albumArtists ? 'Artists' : entry.key.toLocalisedString(context.l10n),
                    wide ? entry.value : null,
                    () => setState(() => tab = entry.key),
                    active: tab == entry.key,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: PagedGridView<int, FinampDisplayableOrPlayable>(
            key: ValueKey((tab, ref.watch(finampSettingsProvider.isOffline))),
            state: state,
            fetchNextPage: () => pager.newPage(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: wide ? 2 : 1,
              mainAxisExtent: 92 * scale,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            builderDelegate: PagedChildBuilderDelegate<FinampDisplayableOrPlayable>(
              noItemsFoundIndicatorBuilder: (_) => _empty(),
              firstPageErrorIndicatorBuilder: (_) => _retry(pager.retry),
              itemBuilder: (context, entry, index) {
                final child = entry as FinampPlayableDto;
                return _row(child, scale, () {
                  if (child is Track) {
                    final container = GetIt.I<ProviderContainer>();
                    play(
                      (queue) => queue.startDrivingQueue(request.source, (offset, limit, _) async {
                        final page = await container.read(
                          loadHomeSectionItemsProvider(request: request, startIndex: offset, limit: limit).future,
                        );
                        return page ?? [];
                      }, offset: index),
                    );
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => CarLibraryScreen(
                          collection: child is Artist
                              ? Artist<Track>(
                                  child.item,
                                  source: child.source,
                                  sortConfig: child.sortConfig,
                                  type: ArtistChildType.tracks,
                                  library: allLibraryPlaceholder,
                                )
                              : child,
                        ),
                      ),
                    );
                  }
                });
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _tracks(WidgetRef ref, FinampPlayableDto parent, double bar, double scale) {
    final provider = getChildTracksProvider(item: parent as FinampUnpagedDisplayable<Track>);
    return ref
        .watch(provider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _retry(() => ref.invalidate(provider)),
          data: (tracks) {
            if (tracks.isEmpty) return _empty();
            final marked =
                parent is Album && ref.watch(cacheRevisionProvider.select((cache) => cache.marked(parent.item)));
            void start({int index = 0, bool shuffle = false}) {
              final ordered = shuffle ? (tracks.toList()..shuffle()) : tracks;
              play(
                (queue) => queue.startDrivingQueue(
                  parent.source,
                  (offset, limit, _) async => ordered.skip(offset).take(limit).map((track) => track.item).toList(),
                  offset: index,
                ),
              );
            }

            final scope = parent is Album
                ? 'album'
                : parent is Playlist
                ? 'playlist'
                : 'artist';
            return Column(
              spacing: 10,
              children: [
                SizedBox(
                  height: bar,
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(child: _button('Play $scope', Icons.play_arrow_rounded, () => start(), active: true)),
                      if (parent is Album)
                        Expanded(
                          child: _button(
                            marked ? 'Unmark album' : 'Mark album',
                            Icons.flag_outlined,
                            () => changeCarMark(parent.item, !marked),
                            active: marked,
                          ),
                        ),
                      Expanded(child: _button('Shuffle $scope', Icons.shuffle_rounded, () => start(shuffle: true))),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView.separated(
                    itemCount: tracks.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => SizedBox(
                      height: 86 * scale,
                      child: _row(tracks[i], scale, () => start(index: i)),
                    ),
                  ),
                ),
              ],
            );
          },
        );
  }

  Widget _empty() => Center(child: Text(context.l10n.noItemsAvailable, style: const TextStyle(fontSize: 22)));
  Widget _retry(VoidCallback retry) =>
      Center(child: SizedBox(width: 220, height: 70, child: _button(context.l10n.retry, Icons.refresh, retry)));

  Widget _button(String label, IconData? icon, VoidCallback tap, {bool active = false}) {
    return FilledButton(
      onPressed: tap,
      style: FilledButton.styleFrom(
        backgroundColor: active ? null : ColorScheme.of(context).surfaceContainerHigh,
        foregroundColor: active ? null : ColorScheme.of(context).onSurface,
        minimumSize: Size.zero,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 9,
            children: [
              if (icon != null) Icon(icon, size: 32),
              Text(label, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(FinampPlayableDto child, double scale, VoidCallback tap) {
    final item = child.item;
    final artist = item.artists?.join(', ') ?? item.albumArtist ?? '';
    return Material(
      color: ColorScheme.of(context).surfaceContainerHigh,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            spacing: 12,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: AlbumImage(item: item, borderRadius: BorderRadius.circular(12)),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Text(
                        item.name ?? 'Untitled',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 23 * scale, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (artist.isNotEmpty)
                      Flexible(
                        child: Text(
                          artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 18 * scale, color: ColorScheme.of(context).onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                child is Track ? Icons.play_arrow_rounded : Icons.chevron_right_rounded,
                size: 36 * scale,
                color: ColorScheme.of(context).primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
