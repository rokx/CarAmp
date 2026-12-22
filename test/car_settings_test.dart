import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:finamp/hive_registrar.g.dart';
import 'package:finamp/models/finamp_models.dart';
import 'package:finamp/models/jellyfin_models.dart' show BaseItemId;
import 'package:finamp/models/locale_adapter.dart';
import 'package:finamp/models/theme_mode_adapter.dart';
import 'package:finamp/services/car_settings.dart';
import 'package:finamp/services/queue_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/adapters.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late FinampSettings settings;
  late CarSettings car;
  late List<String> vpn;
  const ip = '10.7.0.2';

  Future<void> open() async {
    final box = await Hive.openBox<FinampSettings>('FinampSettings');
    settings =
        box.get('FinampSettings') ??
        FinampSettings(
          downloadLocations: [],
          downloadLocationsMap: {},
          tabSortBy: {},
          tabSortOrder: {},
          homeScreenConfiguration: const FinampHomeScreenConfiguration(actions: [], sections: []),
          gridImageSize: 160,
          homeScreenImageSize: 160,
          deviceId: 'test',
        );
    await box.put('FinampSettings', settings);
    car = CarSettings(addresses: () async => vpn);
    car.initialize(await Hive.openBox<dynamic>('CarAmp'));
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('caramp-test-');
    Hive.init(directory.path);
    if (!Hive.isAdapterRegistered(28)) {
      Hive.registerAdapters();
      Hive.registerAdapter(ThemeModeAdapter());
      Hive.registerAdapter(ColorAdapter());
      Hive.registerAdapter(LocaleAdapter());
    }
    vpn = [];
    await open();
  });

  tearDown(() async {
    car.dispose();
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('ten-second ticks save during playback, with normal Finamp cadence when disabled', () {
    bool tick({bool paused = false, bool dirty = false, int ticks = 0}) =>
        shouldSaveQueueTick(checkpoints: car.checkpoints, paused: paused, dirty: dirty, elapsedTicks: ticks);
    expect(tick(), isTrue);
    expect(tick(paused: true), isFalse);
    car.setCheckpoints(false);
    expect(tick(), isFalse);
    expect(tick(ticks: 5), isTrue);
    expect(tick(paused: true, dirty: true), isTrue);
  });

  test('local queue retains track identity and seek time across a reopen', () async {
    const id = '00112233445566778899aabbccddeeff';
    const source = QueueService.savedQueueSource;
    final queue = FinampQueueInfo(
      id: 'fixture',
      previousTracks: [],
      nextUp: [],
      queue: [],
      source: source,
      currentTrack: FinampQueueItem(
        item: const MediaItem(
          id: 'media',
          title: 'Track',
          extras: {
            'itemJson': {'Id': id},
          },
        ),
        source: source,
      ),
      saveState: SavedQueueState.saving,
      sourceLibrary: null,
    );
    final box = await Hive.openBox<FinampStorableQueueInfo>('Queues');
    await box.put('latest', FinampStorableQueueInfo.fromQueueInfo(queue, 12345, FinampPlaybackOrder.linear, [0]));
    await box.flush();
    await box.close();
    final saved = (await Hive.openBox<FinampStorableQueueInfo>('Queues')).get('latest')!;
    expect(saved.currentTrack, const BaseItemId(id));
    expect(saved.currentTrackSeek, 12345);
  });

  test('wrong VPN does not ping, correct VPN waits for Jellyfin, loss re-enters offline mode', () async {
    int probes = 0;
    bool reachable = false;
    car.start(() async {
      probes++;
      return reachable;
    });
    vpn = ['10.0.0.1'];
    car.configure(enabled: true, address: ip);
    await Future<void>.delayed(Duration.zero);
    expect(car.status, TunnelStatus.waitingForVpn);
    expect(settings.isOffline, isTrue);
    expect(probes, 0);
    vpn = [ip];
    await car.check();
    expect(car.status, TunnelStatus.waitingForServer);
    expect(settings.isOffline, isTrue);
    reachable = true;
    await car.check();
    expect(car.status, TunnelStatus.connected);
    expect(settings.isOffline, isFalse);
    vpn = [];
    await car.check();
    expect(car.waiting, isTrue);
    expect(settings.isOffline, isTrue);
    car.configure(enabled: false, address: ip);
    expect(settings.isOffline, isFalse);
  });

  test('restart during a tunnel outage preserves settings and permits recovery', () async {
    car.setCheckpoints(false);
    car.configure(enabled: true, address: ip);
    car.dispose();
    await Hive.close();
    await open();
    expect(car.waiting, isTrue);
    expect(car.checkpoints, isFalse);
    expect(settings.isOffline, isTrue);
    vpn = [ip];
    car.start(() async => true);
    await Future<void>.delayed(Duration.zero);
    expect(settings.isOffline, isFalse);
  });

  test('manual offline survives reconnection without probing the server', () async {
    settings.autoOfflineListenerActive = false;
    settings.isOffline = true;
    car.configure(enabled: true, address: ip);
    vpn = [ip];
    car.start(() async => fail('manual offline should not ping'));
    await Future<void>.delayed(Duration.zero);
    expect(car.waiting, isFalse);
    expect(settings.isOffline, isTrue);
  });

  test('a late successful probe cannot re-enable a disabled monitor', () async {
    vpn = [ip];
    final result = Completer<bool>();
    car.configure(enabled: true, address: ip);
    car.start(() => result.future);
    await Future<void>.delayed(Duration.zero);
    car.configure(enabled: false, address: ip);
    result.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(car.status, TunnelStatus.disabled);
    expect(settings.isOffline, isFalse);
  });
}
