import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import '../components/car_mark.dart';
import '../models/jellyfin_models.dart';
import '../services/car_audio_cache.dart';
import '../services/downloads_service.dart';
import 'downloads_screen.dart';

typedef _Audio = ({BaseItemDto item, int bytes});

enum _View { largest, songs, albums, skipped, marked }

String _size(int bytes) {
  if (bytes >= 1000000000) return '${(bytes / 1e9).toStringAsFixed(2)} GB';
  return '${(bytes / 1e6).toStringAsFixed(1)} MB';
}

int _sum(Iterable<_Audio> files) => files.fold<int>(0, (n, file) => n + file.bytes);

class CarStorageScreen extends StatefulWidget {
  const CarStorageScreen({super.key});
  @override
  State<CarStorageScreen> createState() => _CarStorageScreenState();
}

class _CarStorageScreenState extends State<CarStorageScreen> {
  _View view = _View.largest;
  List<_Audio>? downloads;
  ({int free, int total})? disk;
  bool scanning = false, clearing = false, failed = false;

  @override
  void initState() {
    super.initState();
    carAudioCache.addListener(_refreshDisk);
    _scan();
  }

  @override
  void dispose() {
    carAudioCache.removeListener(_refreshDisk);
    super.dispose();
  }

  Future<void> _refreshDisk() async {
    final stats = await carAudioCache.storage();
    if (mounted) setState(() => disk = stats);
  }

  Future<void> _scan() async {
    if (scanning) return;
    setState(() => scanning = true);
    await _refreshDisk();
    try {
      final result = await GetIt.I<DownloadsService>().localAudioFiles();
      if (mounted) {
        setState(() {
          downloads = result;
          failed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => scanning = false);
    }
  }

  Future<void> _manage() async {
    await Navigator.pushNamed(context, DownloadsScreen.routeName);
    if (mounted) await _scan();
  }

  Future<void> _clear(String title, List<_Audio> files, {bool all = false, String? albumId}) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(all ? 'Clear playback cache?' : 'Clear “$title” from cache?'),
        content: Text(
          'Remove ${files.length} cached ${files.length == 1 ? 'file' : 'files'} • ${_size(_sum(files))}? '
          'These copies will be unavailable offline. Manual downloads, marks and Jellyfin stay unchanged.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clear cache')),
        ],
      ),
    );
    if (!mounted || confirm != true) return;
    setState(() => clearing = true);
    final kept = await carAudioCache.clearFiles(
      albumId: albumId,
      ids: all ? null : files.map((e) => e.item.id.raw).toSet(),
    );
    if (!mounted) return;
    setState(() => clearing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          kept == 0 ? 'Cache cleared' : '$kept files were in use or unavailable. Try again after playback.',
        ),
      ),
    );
  }

  Widget _metric(String label, String value, IconData icon, Color background) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(child: Text(value, style: Theme.of(context).textTheme.titleLarge)),
        ],
      ),
    ),
  );

  Widget _row(BaseItemDto item, List<_Audio> files, {bool manual = false, bool review = false, int? skips}) {
    final album = item.type == 'MusicAlbum';
    final name = item.name ?? 'Untitled';
    final marked = carAudioCache.marks.any((e) => e.id == item.id);
    final inherited = !marked && carAudioCache.marked(item);
    final details = [
      if (skips != null) '$skips ${skips == 1 ? "skip" : "skips"}',
      if (skips != null && files.isEmpty)
        'Not cached'
      else if (review)
        album ? 'Album' : 'Song'
      else if (album)
        '${files.length} cached songs'
      else
        manual ? 'Download' : 'Cache',
      if (!album && item.album != null) item.album!,
      if (item.albumArtist != null) item.albumArtist!,
      if (inherited) 'Album marked',
    ];
    return ListTile(
      minTileHeight: 76,
      leading: Icon(
        album
            ? Icons.album_rounded
            : manual
            ? Icons.download_done
            : Icons.music_note,
      ),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details.join(' • '), maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!review && files.isNotEmpty) Text(_size(_sum(files))),
          const SizedBox(width: 12),
          if (review)
            OutlinedButton.icon(
              onPressed: () => changeCarMark(item, false),
              icon: const Icon(Icons.undo),
              label: const Text('Unmark'),
            )
          else ...[
            IconButton(
              tooltip: marked ? 'Unmark' : 'Mark for deletion and skip',
              onPressed: inherited ? null : () => changeCarMark(item, !marked),
              icon: Icon(marked || inherited ? Icons.flag : Icons.flag_outlined),
            ),
            if (files.isNotEmpty)
              IconButton(
                tooltip: manual ? 'Manage downloads' : 'Clear from cache',
                onPressed: manual
                    ? _manage
                    : clearing
                    ? null
                    : () => _clear(name, files, albumId: album ? item.id.raw : null),
                icon: Icon(manual ? Icons.open_in_new : Icons.delete_outline),
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cached = carAudioCache.files.toList();
    final saved = downloads ?? <_Audio>[];
    final stats = disk;
    final reserve = carAudioCache.reserveBytes;
    final rows = <Widget Function()>[];
    switch (view) {
      case _View.largest:
        final files = [for (final f in cached) (f, false), for (final f in saved) (f, true)]
          ..sort((a, b) => b.$1.bytes.compareTo(a.$1.bytes));
        for (final (file, manual) in files) {
          rows.add(() => _row(file.item, [file], manual: manual));
        }
      case _View.songs:
        cached.sort((a, b) => (a.item.name ?? '').compareTo(b.item.name ?? ''));
        for (final file in cached) {
          rows.add(() => _row(file.item, [file]));
        }
      case _View.albums:
        final groups = <String, List<_Audio>>{};
        for (final f in cached) {
          final id = f.item.albumId;
          if (id != null) (groups[id.raw] ??= []).add(f);
        }
        final albums = groups.values.toList()..sort((a, b) => _sum(b).compareTo(_sum(a)));
        for (final files in albums) {
          final song = files.first.item;
          rows.add(
            () => _row(
              BaseItemDto(id: song.albumId!, name: song.album, albumArtist: song.albumArtist, type: 'MusicAlbum'),
              files,
            ),
          );
        }
      case _View.skipped:
        final byId = {for (final f in saved) f.item.id: f, for (final f in cached) f.item.id: f};
        final cachedIds = cached.map((f) => f.item.id).toSet();
        final ranked = carAudioCache.skips.toList()..sort((a, b) => b.count.compareTo(a.count));
        for (final stat in ranked) {
          final file = byId[stat.item.id];
          rows.add(
            () => _row(
              file?.item ?? stat.item,
              [?file],
              skips: stat.count,
              manual: file != null && !cachedIds.contains(stat.item.id),
            ),
          );
        }
      case _View.marked:
        for (final item in carAudioCache.marks) {
          rows.add(() => _row(item, [], review: true));
        }
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Storage'),
        actions: [
          IconButton(tooltip: 'Refresh', onPressed: scanning ? null : _scan, icon: const Icon(Icons.refresh)),
          TextButton.icon(onPressed: _manage, icon: const Icon(Icons.download_done), label: const Text('Downloads')),
          TextButton.icon(
            onPressed: clearing || cached.isEmpty ? null : () => _clear('', cached, all: true),
            icon: const Icon(Icons.delete_sweep_outlined),
            label: const Text('Clear cache'),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: ListView.builder(
          key: ValueKey(view),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          itemCount: 1 + (rows.isEmpty ? 1 : rows.length),
          itemBuilder: (context, i) {
            if (i > 0) {
              if (rows.isNotEmpty) return rows[i - 1]();
              return Padding(
                padding: const EdgeInsets.all(28),
                child: Center(
                  child: Text(switch (view) {
                    _View.skipped => 'No songs skipped with Next yet',
                    _View.marked => 'No songs or albums marked',
                    _View.largest => scanning ? 'Checking files…' : 'No audio files found',
                    _ => 'No cached ${view.name}',
                  }),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    _metric(
                      'Audio files',
                      downloads == null
                          ? '—'
                          : '${saved.length + cached.length} • ${_size(_sum(saved) + carAudioCache.bytes)}',
                      Icons.library_music,
                      colors.secondaryContainer,
                    ),
                    _metric(
                      'Playback cache',
                      '${cached.length} • ${_size(carAudioCache.bytes)}',
                      Icons.cached,
                      colors.surfaceContainerHigh,
                    ),
                    _metric(
                      'Manual downloads',
                      downloads == null ? '—' : '${saved.length} • ${_size(_sum(saved))}',
                      Icons.download_done,
                      colors.surfaceContainerHigh,
                    ),
                  ],
                ),
                if (stats != null && stats.total > 0) ...[
                  LinearProgressIndicator(
                    value: (stats.total - stats.free) / stats.total,
                    minHeight: 9,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  Text(
                    '${_size(stats.free)} free of ${_size(stats.total)} on device   •   ${_size(reserve ?? 0)} reserved for the system',
                  ),
                ],
                if (failed) const Text('Could not scan manual downloads. Refresh to retry.'),
                if (scanning || clearing) const LinearProgressIndicator(),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SegmentedButton<_View>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(value: _View.largest, label: Text('Largest files')),
                      const ButtonSegment(value: _View.songs, label: Text('Cached songs')),
                      const ButtonSegment(value: _View.albums, label: Text('Cached albums')),
                      const ButtonSegment(value: _View.skipped, label: Text('Most skipped')),
                      ButtonSegment(value: _View.marked, label: Text('Marked (${carAudioCache.marks.length})')),
                    ],
                    selected: {view},
                    onSelectionChanged: (value) => setState(() => view = value.single),
                  ),
                ),
                if (view == _View.skipped)
                  const Text('Manual skips on this device. Flag a song for review or remove its cached copy.'),
                if (view == _View.marked)
                  const Text(
                    'Marked for deletion on this device. Playback skips these items. No files are deleted from Jellyfin or local storage.',
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
