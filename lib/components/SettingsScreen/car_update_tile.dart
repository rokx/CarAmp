import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:finamp/services/finamp_settings_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

typedef _Update = ({int build, String tag, int bytes, String digest, Uri url});

Future<_Update?> _latest(http.Client client, int installed) async {
  final response = await client
      .get(
        Uri.https('api.github.com', '/repos/rokx/CarAmp/releases', {'per_page': '100'}),
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'CarAmp-Android'},
      )
      .timeout(const Duration(seconds: 20));
  if (response.statusCode != 200) {
    throw HttpException('GitHub returned ${response.statusCode}. Try again later.');
  }
  // GitHub's /latest excludes prereleases. Use Android build numbers for both channels.
  _Update? newest;
  var recognized = false;
  for (final release in jsonDecode(utf8.decode(response.bodyBytes)) as List) {
    if (release['draft'] == true) continue;
    for (final asset in release['assets'] as List) {
      final name = asset['name'] as String;
      if (name == 'CarAmp-preview-1.apk') recognized = true; // Legacy build 204.
      final match = RegExp(r'^CarAmp-build-([0-9]+)\.apk$').firstMatch(name);
      if (match == null || asset['state'] != 'uploaded') continue;
      recognized = true;
      final build = int.parse(match[1]!);
      if (build <= (newest?.build ?? installed)) continue;
      final url = Uri.parse(asset['browser_download_url'] as String);
      final digest = asset['digest'] as String? ?? '';
      if (url.origin != 'https://github.com' ||
          !url.path.startsWith('/rokx/CarAmp/releases/download/') ||
          !RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest)) {
        throw const FormatException('Missing or invalid GitHub asset information.');
      }
      newest = (
        build: build,
        tag: release['tag_name'] as String,
        bytes: asset['size'] as int,
        digest: digest.substring(7),
        url: url,
      );
    }
  }
  if (!recognized) throw const FormatException('No CarAmp APK found in GitHub releases.');
  return newest;
}

class CarUpdateTile extends ConsumerStatefulWidget {
  const CarUpdateTile({super.key});
  @override
  ConsumerState<CarUpdateTile> createState() => _CarUpdateTileState();
}

class _CarUpdateTileState extends ConsumerState<CarUpdateTile> {
  static const channel = MethodChannel('dev.caramp/updates');
  http.Client? client;
  _Update? pending;
  String status = 'GitHub • rokx/CarAmp • Includes prereleases';
  bool busy = false;

  @override
  void dispose() {
    client?.close();
    super.dispose();
  }

  Future<void> download(http.Client connection, _Update update) async {
    final folder = Directory('${(await getTemporaryDirectory()).path}/car-updates');
    await folder.create(recursive: true);
    final partial = File('${folder.path}/update.part');
    try {
      final stream = await connection.send(http.Request('GET', update.url)).timeout(const Duration(seconds: 30));
      if (stream.statusCode != 200 || update.bytes <= 0) throw const HttpException('GitHub download failed.');
      var received = 0;
      var last = -1;
      await stream.stream
          .timeout(const Duration(seconds: 30))
          .map((chunk) {
            received += chunk.length;
            if (received > update.bytes) throw const FormatException('APK size mismatch.');
            final percent = received * 100 ~/ update.bytes;
            if (mounted && percent != last) setState(() => status = 'Downloading ${update.tag} • $percent%');
            last = percent;
            return chunk;
          })
          .pipe(partial.openWrite());
      if (received != update.bytes) throw const FormatException('Incomplete APK. Retry the download.');
      await partial.rename('${folder.path}/update.apk');
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }

  Future<void> check() async {
    if (busy) return;
    setState(() {
      busy = true;
      status = 'Checking GitHub…';
    });
    final connection = client = http.Client();
    try {
      if (pending == null) {
        final installed = int.parse((await PackageInfo.fromPlatform()).buildNumber);
        final update = await _latest(connection, installed);
        if (!mounted) return;
        if (update == null) {
          status = 'No newer build available • Installed build $installed';
          return;
        }
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('CarAmp ${update.tag}'),
            content: Text(
              'Build $installed → ${update.build} • ${(update.bytes / 1048576).ceil()} MB\n\nInstall while parked. Android will ask for confirmation and playback may stop.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Later')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Download update')),
            ],
          ),
        );
        if (!mounted || accepted != true) {
          status = 'Build ${update.build} available';
          return;
        }
        if (ref.read(finampSettingsProvider.isOffline)) {
          status = 'Offline • Try again when online';
          return;
        }
        setState(() => status = 'Starting download…');
        await download(connection, update);
        if (!mounted) return;
        pending = update;
      }
      final update = pending!;
      setState(() => status = 'Verifying APK…');
      final launched = await channel.invokeMethod<bool>('install', {'build': update.build, 'digest': update.digest});
      if (launched == true) {
        pending = null;
        status = 'Installer opened for build ${update.build}';
      } else {
        status = 'Allow installs from CarAmp in Android settings, then tap here again.';
      }
    } catch (error) {
      pending = null;
      status = switch (error) {
        PlatformException() => error.message ?? 'Android installer unavailable.',
        FormatException() => error.message,
        HttpException() => error.message,
        FileSystemException() => 'Could not save update. Check free space.',
        _ => 'Update failed. Check your connection and try again.',
      };
    } finally {
      connection.close();
      client = null;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final offline = ref.watch(finampSettingsProvider.isOffline) && pending == null;
    ref.listen(finampSettingsProvider.isOffline, (_, value) {
      if (value) client?.close();
    });
    return ListTile(
      leading: busy
          ? const SizedBox.square(dimension: 26, child: CircularProgressIndicator())
          : const Icon(Icons.system_update_rounded),
      title: Text(pending == null ? 'Check for updates' : 'Install downloaded update'),
      subtitle: Text(offline ? 'Offline • Connect to check GitHub' : status),
      onTap: busy || offline ? null : check,
    );
  }
}
