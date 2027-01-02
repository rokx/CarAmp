import 'package:flutter/material.dart';
import 'package:get_it/get_it.dart';

import '../models/jellyfin_models.dart';
import '../services/car_audio_cache.dart';
import '../services/music_player_background_task.dart';
import 'global_snackbar.dart';

Future<void> changeCarMark(BaseItemDto item, bool mark) async {
  try {
    await carAudioCache.setMarked(item, mark);
    if (!mark) return;
    await GetIt.I<MusicPlayerBackgroundTask>().skipMarked();
    GlobalSnackbar.message(
      (_) => '${item.name ?? "Item"} marked for deletion on this device. Jellyfin unchanged.',
      action: (_) => SnackBarAction(label: 'Undo', onPressed: () => changeCarMark(item, false)),
    );
  } catch (error) {
    GlobalSnackbar.error(error);
  }
}
