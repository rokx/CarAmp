import 'package:finamp/components/car_controls.dart';
import 'package:finamp/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final calls = <String>[];
  setUp(calls.clear);

  Widget dashboard({bool empty = false, bool offline = false, bool syncing = false, bool playing = true}) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: CarControls(
        title: empty ? null : 'A very long track name that should stay on one line even on short displays',
        subtitle: 'A very long artist name to test truncation',
        artwork: const Icon(Icons.album),
        progress: const LinearProgressIndicator(value: .4),
        playing: playing,
        offline: offline,
        syncing: syncing,
        onLibrary: () => calls.add('library'),
        onDownloads: () => calls.add('downloads'),
        onSync: () => calls.add('sync'),
        onOffline: () => calls.add('offline'),
        onShuffle: (favorites) => calls.add(favorites ? 'favorites' : 'all'),
        onPrevious: () => calls.add('previous'),
        onToggle: () => calls.add('toggle'),
        onNext: () => calls.add('next'),
      ),
    );
  }

  for (final size in [const Size(480, 240), const Size(800, 480), const Size(1024, 600), const Size(360, 720)]) {
    testWidgets('Controls fit $size with large touch targets', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final empty in [true, false]) {
        await tester.pumpWidget(dashboard(empty: empty));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final key in find.byType(InkWell).evaluate()) {
          expect(key.size!.shortestSide, greaterThanOrEqualTo(60));
        }
      }
    });
  }

  testWidgets('Transport and dock dispatch one action per tap', (tester) async {
    await tester.pumpWidget(dashboard());
    for (final icon in [
      Icons.skip_previous_rounded,
      Icons.pause_rounded,
      Icons.skip_next_rounded,
      Icons.library_music_rounded,
      Icons.shuffle_rounded,
      Icons.download_done_rounded,
      Icons.cloud_outlined,
      Icons.sync_rounded,
    ]) {
      await tester.tap(find.byIcon(icon));
    }
    expect(calls, ['previous', 'toggle', 'next', 'library', 'all', 'downloads', 'offline', 'sync']);
    await tester.pumpWidget(dashboard(playing: false));
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
  });

  testWidgets('Offline and running sync block new sync requests', (tester) async {
    await tester.pumpWidget(dashboard(offline: true, empty: true));
    await tester.tap(find.byIcon(Icons.sync_rounded));
    await tester.tap(find.byIcon(Icons.favorite_rounded));
    await tester.tap(find.byIcon(Icons.shuffle_rounded));
    await tester.pumpWidget(dashboard(syncing: true));
    await tester.tap(find.byIcon(Icons.sync_rounded));
    expect(calls, ['favorites', 'all']);
  });
}
