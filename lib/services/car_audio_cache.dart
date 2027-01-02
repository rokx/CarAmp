import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get_it/get_it.dart';
import 'package:hive_ce/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/finamp_models.dart';
import '../models/jellyfin_models.dart';
import 'car_settings.dart';
import 'finamp_settings_helper.dart';
import 'finamp_user_helper.dart';
import 'jellyfin_api_helper.dart';

final carAudioCache = CarAudioCache();
final cacheRevisionProvider = ChangeNotifierProvider((ref) => carAudioCache);
final _log = Logger('CarAmp audio cache');

class _Entry {
  _Entry(this.track, this.file, this.mime, this.bytes, this.plays, this.last);
  final BaseItemDto track;
  final File file;
  final String mime;
  final int bytes;
  int plays;
  int last;
  Map<String, dynamic> get record => {
    'track': jsonEncode(track.toJson()),
    'name': file.uri.pathSegments.last,
    'mime': mime,
    'bytes': bytes,
    'plays': plays,
    'last': last,
  };
}

/// Separate from Finamp's pinned downloads. No eviction code can remove a
/// user download, including when both stores contain the same track.
class CarAudioCache extends ChangeNotifier {
  static const _channel = MethodChannel('dev.caramp/storage');
  final _entries = <String, _Entry>{};
  final _writing = <String, String?>{}; // track ID to album ID
  final _discard = <String>{};
  // Separate from the files so skips survive cache eviction and early skips
  // (before an audio file has finished downloading).
  final _skips = <String, ({BaseItemDto item, int count})>{};
  Iterable<({BaseItemDto item, int count})> get skips => _skips.values;
  int skipCount(BaseItemId id) => _skips[id.raw]?.count ?? 0;

  void skipped(BaseItemDto song) {
    final owner = account;
    final box = _index;
    if (owner == null || box == null) return;
    final count = skipCount(song.id) + 1;
    final item = BaseItemDto(
      id: song.id,
      name: song.name,
      type: 'Audio',
      album: song.album,
      albumId: song.albumId,
      albumArtist: song.albumArtist ?? song.artists?.join(', '),
    );
    _skips[item.id.raw] = (item: item, count: count);
    unawaited(
      box
          .put('skip:$owner:${item.id.raw}', [count, jsonEncode(item.toJson())])
          .catchError((Object error) => _log.warning('Could not save skip count', error)),
    );
    notifyListeners();
  }

  final _marks = <String, BaseItemDto>{};
  Iterable<BaseItemDto> get marks => _marks.values;
  bool marked(BaseItemDto item) => _marks.containsKey(item.id.raw) || _marks.containsKey(item.albumId?.raw);
  Iterable<({BaseItemDto item, int bytes})> get files => _entries.values.map((e) => (item: e.track, bytes: e.bytes));

  Future<void> setMarked(BaseItemDto item, bool value) async {
    final box = _index;
    final owner = account;
    if (box == null || owner == null) throw StateError('Storage unavailable');
    final id = item.id.raw;
    final key = 'mark:$owner:$id';
    if (value) {
      await box.put(key, jsonEncode(item.toJson()));
    } else {
      await box.delete(key);
    }
    if (owner != account) return;
    if (value) {
      _marks[id] = item;
    } else {
      _marks.remove(id);
    }
    notifyListeners();
  }

  /// Keep files that the player is still reading. Return the number left behind.
  Future<int> clearFiles({Set<String>? ids, String? albumId}) async {
    bool matches(String id, String? album) => albumId != null ? albumId == album : ids == null || ids.contains(id);
    for (final writing in _writing.entries) {
      if (matches(writing.key, writing.value)) _discard.add(writing.key);
    }
    final generation = _generation;
    int kept = 0;
    for (final entry in _entries.values.toList()) {
      if (generation != _generation) break;
      final id = entry.track.id.raw;
      if (!matches(id, entry.track.albumId?.raw) || _entries[id] != entry) continue;
      if (_readers.containsKey(id)) {
        kept++;
        continue;
      }
      try {
        // Unlink before yielding so a new reader cannot acquire a stale path.
        if (entry.file.existsSync()) entry.file.deleteSync();
        _entries.remove(id);
        await _index!.delete('audio:$id');
      } catch (_) {
        kept++;
      }
    }
    _lastBlocked = null;
    notifyListeners();
    return kept;
  }

  final _readers = <String, int>{};
  final _favorites = <String, bool>{};
  final _protectedUntil = <String, DateTime>{};
  Box<dynamic>? _index;
  Directory? _folder;
  String? _current, _queueId;
  int _generation = 0;
  bool _enabled = true;
  bool get enabled => _enabled && _index != null;
  int get count => _entries.length;
  int get bytes => _entries.values.fold(0, (n, e) => n + e.bytes);
  String? warning;
  int? reserveBytes;
  DateTime? _lastBlocked;
  String? get account {
    final user = GetIt.I<FinampUserHelper>().currentUser;
    return user == null ? null : jsonEncode([user.serverId, user.id]);
  }

  Future<void> initialize() async {
    try {
      final folder = Directory('${(await getApplicationSupportDirectory()).path}/caramp-audio');
      await folder.create(recursive: true);
      final box = await Hive.openBox<dynamic>('CarAmpAudio');
      _folder = folder;
      _enabled = box.get('enabled', defaultValue: true) as bool;
      final skipPrefix = 'skip:$account:';
      for (final key in box.keys.whereType<String>().where((k) => k.startsWith(skipPrefix)).toList()) {
        try {
          final data = box.get(key) as List<dynamic>;
          final item = BaseItemDto.fromJson(jsonDecode(data[1] as String) as Map<String, dynamic>);
          _skips[item.id.raw] = (item: item, count: data[0] as int);
        } catch (_) {
          await box.delete(key);
        }
      }
      final prefix = 'mark:$account:';
      for (final key in box.keys.whereType<String>().where((k) => k.startsWith(prefix)).toList()) {
        try {
          final item = BaseItemDto.fromJson(jsonDecode(box.get(key) as String) as Map<String, dynamic>);
          _marks[item.id.raw] = item;
        } catch (_) {
          await box.delete(key);
        }
      }
      final keep = <String>{};
      for (final key in box.keys.whereType<String>().where((k) => k.startsWith('audio:')).toList()) {
        final record = box.get(key);
        try {
          final name = record['name'] as String;
          if (!RegExp(r'^[a-f0-9-]+\.audio$').hasMatch(name) || record['account'] != account) {
            throw const FormatException();
          }
          final file = File('${folder.path}/$name');
          if (!file.existsSync() || file.lengthSync() != record['bytes']) throw const FormatException();
          final track = BaseItemDto.fromJson(jsonDecode(record['track'] as String) as Map<String, dynamic>);
          _entries[track.id.raw] = _Entry(
            track,
            file,
            record['mime'] as String,
            record['bytes'] as int,
            record['plays'] as int,
            record['last'] as int,
          );
          keep.add(file.path);
        } catch (_) {
          await box.delete(key);
        }
      }
      // A killed process may leave a partial file or an uncommitted rename.
      await for (final f in folder.list(followLinks: false)) {
        if (f is File && !keep.contains(f.path)) await f.delete();
      }
      _index = box;
      await _space();
    } catch (e) {
      _warn('Storage unavailable. Streaming without caching.');
    }
  }

  void _warn(String? value) {
    if (warning == value) return;
    warning = value;
    if (value != null) _log.warning(value);
    notifyListeners();
  }

  void setEnabled(bool value) {
    _enabled = value;
    unawaited(_index?.put('enabled', value));
    notifyListeners();
  }

  void logout() {
    _generation++;
    final old = _entries.values.toList();
    _entries.clear();
    _marks.clear();
    _skips.clear();
    _favorites.clear();
    _protectedUntil.clear();
    _lastBlocked = null;
    _queueId = _current = null;
    for (final e in old) {
      unawaited(_index?.delete('audio:${e.track.id.raw}'));
      unawaited(_remove(e.file));
    }
    notifyListeners();
  }

  Future<void> _remove(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      /* retry orphan cleanup on startup */
    }
  }

  Future<void> _save(_Entry entry) async {
    await _index!.put('audio:${entry.track.id.raw}', {...entry.record, 'account': account});
  }

  BaseItemDto? track(BaseItemId? id) => _entries[id?.raw]?.track;
  String? path(BaseItemId? id) => _entries[id?.raw]?.file.path;

  void played(FinampQueueItem? item) {
    if (_index == null || item == null || item.id == _queueId) return;
    _queueId = item.id;
    _current = item.baseItemId.raw;
    final entry = _entries[_current];
    if (entry != null) {
      entry.plays++;
      entry.last = DateTime.now().millisecondsSinceEpoch;
      unawaited(_save(entry).catchError((Object _) => _warn('Could not update cache statistics.')));
    }
  }

  void favorite(BaseItemId id, bool value) {
    if (_index == null) return;
    _lastBlocked = null;
    _favorites[id.raw] = value;
    _protectedUntil.remove(id.raw);
    final track = _entries[id.raw]?.track;
    if (track?.userData != null) {
      track!.userData!.isFavorite = value;
      unawaited(_save(_entries[id.raw]!).catchError((Object _) => _warn('Could not update cached favorite.')));
    }
  }

  Iterable<BaseItemDto> get tracks => _entries.values.map((e) => e.track);
  List<BaseItemDto> merge(Iterable<BaseItemDto> manual, Iterable<BaseItemDto> cached) {
    final known = manual.map((t) => t.id).toSet();
    return [...manual, ...cached.where((t) => known.add(t.id))];
  }

  Iterable<BaseItemDto> library(ContentType tab) sync* {
    for (final t in tracks) {
      if (tab == ContentType.tracks) yield t;
      if (tab == ContentType.albums && t.albumId != null) {
        yield BaseItemDto(
          id: t.albumId!,
          name: t.album,
          type: 'MusicAlbum',
          albumArtist: t.albumArtist,
          albumArtists: t.albumArtists,
          artists: t.artists,
          imageTags: t.albumPrimaryImageTag == null ? null : {'Primary': t.albumPrimaryImageTag!},
        );
      }
      if (tab == ContentType.albumArtists) {
        for (final a in t.albumArtists ?? <NameIdPair>[]) {
          yield BaseItemDto(id: a.id, name: a.name, type: 'MusicArtist');
        }
      }
    }
  }

  Future<int?> _space() async {
    final disk = await storage();
    return disk == null ? null : disk.free - reserveBytes!;
  }

  Future<({int free, int total})?> storage() async {
    try {
      final stats = await _channel.invokeListMethod<int>('space');
      if (stats == null) return null;
      reserveBytes = max(1000000000, (stats[0] + 9) ~/ 10);
      return (free: stats[1], total: stats[0]);
    } catch (_) {
      return null;
    }
  }

  // Account for concurrent read-ahead before reserving another chunk on disk.
  int _reserved = 0;
  static const _block = 1024 * 1024;
  Future<void>? _cleaning;
  Future<bool> _claim(int size) async {
    var space = await _space();
    if (space == null) {
      _warn('Free space unavailable. Streaming without caching.');
      return false;
    }
    if (space - _reserved < size) {
      // Avoid delaying every track for metadata if the protected set fills the disk.
      if (_lastBlocked != null && DateTime.now().difference(_lastBlocked!) < const Duration(minutes: 1)) return false;
      await (_cleaning ??= _evict(size).whenComplete(() => _cleaning = null));
      space = await _space();
      if (space == null || space - _reserved < size) {
        _lastBlocked = DateTime.now();
        _warn('Storage reserve reached. Streaming without caching.');
        return false;
      }
    }
    _reserved += size;
    return true;
  }

  Future<void> _evict(int size) async {
    final generation = _generation;
    final now = DateTime.now();
    _protectedUntil.removeWhere((_, until) => !now.isBefore(until));
    final candidates =
        _entries.values
            .where(
              (e) => !_protectedUntil.containsKey(e.track.id.raw) && !_protectedUntil.containsKey(e.track.albumId?.raw),
            )
            .toList()
          ..sort((a, b) {
            final order = a.plays.compareTo(b.plays);
            if (order != 0) return order;
            final skipped = skipCount(b.track.id).compareTo(skipCount(a.track.id));
            return skipped != 0 ? skipped : a.last.compareTo(b.last);
          });
    // Refresh both song and album flags, including edits made on other clients.
    // Unknown favorite status is protected. Only metadata is requested here.
    final budget = Stopwatch()..start();
    for (int i = 0; i < candidates.length; i += 24) {
      if (!_online || generation != _generation || !enabled) return;
      if (budget.elapsed > const Duration(seconds: 3)) {
        // Keep playback responsive even if a large number of tracks are favorites.
        return;
      }
      final batch = candidates.skip(i).take(24);
      final ids = {
        for (final e in batch) ...[e.track.id, if (e.track.albumId != null) e.track.albumId!],
      };
      final result = await GetIt.I<JellyfinApiHelper>()
          .getItems(itemIds: ids.toList(), fields: '')
          .timeout(const Duration(seconds: 5));
      if (result == null || generation != _generation) return;
      final flags = {for (final item in result) item.id: item.userData?.isFavorite};
      bool protected(BaseItemId id) => (flags[id] ?? true) || (_favorites[id.raw] ?? false);
      // Remember only protected IDs. Recheck every deletion candidate with
      // the server, and make progress past large favorite collections.
      for (final id in ids) {
        if (protected(id)) _protectedUntil[id.raw] = now.add(const Duration(minutes: 15));
      }
      for (final e in batch) {
        final id = e.track.id;
        if (generation != _generation || !_online || !enabled) return;
        if (id.raw == _current ||
            _readers.containsKey(id.raw) ||
            _writing.containsKey(id.raw) ||
            protected(id) ||
            (e.track.albumId != null && protected(e.track.albumId!))) {
          continue;
        }
        if (_entries[id.raw] != e) continue;
        e.file.deleteSync();
        _entries.remove(id.raw);
        await _index!.delete('audio:${id.raw}');
        notifyListeners();
        final space = await _space();
        if (space == null || space - _reserved >= size) return;
      }
    }
  }

  bool get _online => !carSettings.waiting && !FinampSettingsHelper.finampSettings.isOffline;

  Stream<List<int>> _read(_Entry e, int start, int end) async* {
    final id = e.track.id.raw;
    _readers[id] = (_readers[id] ?? 0) + 1;
    try {
      yield* e.file.openRead(start, end);
    } finally {
      if (_readers[id] == 1) {
        _readers.remove(id);
      } else {
        _readers[id] = _readers[id]! - 1;
      }
    }
  }

  // Tee the player's response. A seek or cancelled/failed transfer must never
  // turn a fragment into an offline track. Disk failures leave playback alive.
  Stream<List<int>> _tee(BaseItemDto track, HttpClientResponse response, String mime, int generation) async* {
    final id = track.id.raw;
    final target = File('${_folder!.path}/${const Uuid().v4()}.audio');
    final partial = File('${target.path}.part');
    RandomAccessFile? writer;
    int written = 0, credit = 0;
    bool committed = false;
    try {
      try {
        writer = await partial.open(mode: FileMode.write);
      } catch (_) {
        _warn('Cannot write cache. Streaming only.');
      }
      await for (final chunk in response) {
        if (generation != _generation || !_online) throw const HttpException('Playback connection closed');
        if (writer != null) {
          try {
            if (credit < chunk.length) {
              final size = max(_block, chunk.length);
              if (!_discard.contains(id) && enabled && await _claim(size)) credit += size;
            }
            if (_discard.contains(id) || !enabled || credit < chunk.length) {
              await writer.close();
              writer = null;
            } else {
              await writer.writeFrom(chunk);
              written += chunk.length;
              credit -= chunk.length;
              _reserved -= chunk.length;
            }
          } catch (_) {
            try {
              await writer?.close();
            } catch (_) {}
            writer = null;
            _warn('Cache write unavailable. Streaming only.');
          }
        }
        yield chunk;
      }
      if (writer == null || written == 0 || (response.contentLength >= 0 && response.contentLength != written)) return;
      try {
        await writer.close();
        writer = null;
        if (_discard.contains(id) || generation != _generation || !enabled) return;
        await partial.rename(target.path);
        if (_discard.contains(id) || generation != _generation) return;
        final entry = _Entry(
          BaseItemDto.fromJson(track.toJson()),
          target,
          mime,
          written,
          _current == id ? 1 : 0,
          DateTime.now().millisecondsSinceEpoch,
        );
        await _save(entry);
        if (_discard.contains(id)) {
          await _index!.delete('audio:$id');
          return;
        }
        if (generation != _generation) return;
        _entries[id] = entry;
        committed = true;
        warning = null;
        notifyListeners();
      } catch (_) {
        _warn('Could not finish saving the track.');
      }
    } finally {
      _reserved -= credit;
      _writing.remove(id);
      _discard.remove(id);
      try {
        await writer?.close();
      } catch (_) {}
      if (!committed) {
        await _remove(partial);
        await _remove(target);
      }
    }
  }
}

class CarStreamSource extends StreamAudioSource {
  CarStreamSource(this.queueItem, this.uri, this.headers)
    : generation = carAudioCache._generation,
      super(tag: queueItem);
  final FinampQueueItem queueItem;
  final Uri uri;
  final Map<String, String> headers;
  final int generation;

  @override
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final cache = carAudioCache;
    final track = queueItem.baseItem;
    final id = track.id.raw;
    if (generation != cache._generation) throw StateError('Account changed');
    final saved = cache._entries[id];
    if (saved != null) {
      final from = start ?? 0;
      final until = min(end ?? saved.bytes, saved.bytes);
      return StreamAudioResponse(
        sourceLength: saved.bytes,
        contentLength: until - from,
        offset: start,
        stream: cache._read(saved, from, until),
        contentType: saved.mime,
      );
    }
    if (!cache._online) throw StateError('Offline');
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(uri);
      headers.forEach((key, value) => request.headers.set(key, value));
      request.headers.set('Accept-Encoding', 'identity');
      if ((start ?? 0) > 0 || end != null) {
        request.headers.set('Range', 'bytes=${start ?? 0}-${end == null ? '' : end - 1}');
      }
      final response = await request.close().timeout(const Duration(seconds: 25));
      final partial = response.statusCode == 206;
      if (!partial && response.statusCode != 200) throw HttpException('Jellyfin returned ${response.statusCode}');
      final mime = response.headers.contentType?.mimeType ?? 'application/octet-stream';
      if (mime.startsWith('text/') || mime.contains('json') || mime.contains('mpegurl')) {
        throw const HttpException('Unexpected audio format');
      }
      final length = response.contentLength < 0 ? null : response.contentLength;
      final range = response.headers.value('content-range');
      final total = partial ? int.tryParse(range?.split('/').last ?? '') : length;
      final complete = !partial || (start == 0 && length != null && total == length);
      final store = complete && cache.enabled && (track.canDownload ?? true) && !cache._writing.containsKey(id);
      if (store) cache._writing[id] = track.albumId?.raw;
      if (track.canDownload == false) cache._warn('Jellyfin does not allow this track to be downloaded.');
      Stream<List<int>> body() async* {
        try {
          if (store) {
            yield* cache._tee(track, response, mime, generation);
          } else {
            await for (final chunk in response) {
              if (generation != cache._generation || !cache._online) throw const HttpException('Offline');
              yield chunk;
            }
          }
        } finally {
          client.close(force: true);
        }
      }

      return StreamAudioResponse(
        rangeRequestsSupported: total != null && (partial || response.headers.value('accept-ranges') == 'bytes'),
        sourceLength: total,
        contentLength: length,
        offset: partial ? start : null,
        stream: body(),
        contentType: mime,
      );
    } catch (_) {
      client.close(force: true);
      throw const HttpException('CarAmp could not open the audio stream');
    }
  }
}
