import 'dart:math' as math;

import 'package:finamp/extensions/localizations.dart';
import 'package:flutter/material.dart';

const _mint = Color(0xff66eac6);
const _panel = Color(0xff202d39);

/// Fixed positions for common controls. Only the artwork and secondary
/// information yield space on short or narrow head units.
class CarControls extends StatelessWidget {
  const CarControls({
    super.key,
    required this.title,
    required this.subtitle,
    required this.artwork,
    required this.progress,
    required this.playing,
    required this.offline,
    this.waitingFor,
    required this.syncing,
    required this.onLibrary,
    required this.onDownloads,
    required this.onSync,
    required this.onOffline,
    required this.onShuffle,
    required this.onPrevious,
    required this.onToggle,
    required this.onNext,
  });

  final String? title, waitingFor;
  final String subtitle;
  final Widget artwork, progress;
  final bool playing, offline, syncing;
  final VoidCallback onLibrary, onDownloads, onSync, onOffline, onPrevious, onToggle, onNext;
  final ValueChanged<bool>? onShuffle;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Theme(
      data: ThemeData(
        colorScheme: const ColorScheme.dark(primary: _mint, onPrimary: Color(0xff062920)),
        scaffoldBackgroundColor: const Color(0xff0c131c),
      ),
      child: Scaffold(
        body: SafeArea(
          minimum: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth;
              final height = box.maxHeight;
              // Android head units can expose the same 1280×720 panel at
              // different densities. Size from usable space after system bars.
              final scale = math.min(width / 880, height / 460).clamp(1.0, 1.4);
              final compact = height < 330;
              final dock = compact ? 64.0 : 84.0 * scale;
              final controls = (height * .24).clamp(72.0, 116.0 * scale);
              final cover = math.min(width * .36, height - dock - 28);
              final wide = width >= 540 && cover >= 140;
              final gap = compact ? 16.0 : 32.0 * scale;
              final empty = title == null;
              final content = Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: wide ? width - cover - gap : width,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                title ?? 'CarAmp',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: compact ? 30 : 40 * scale),
                              ),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: const Color(0xffb7cad9), fontSize: compact ? 21 : 26 * scale),
                              ),
                              if (!empty && height >= 270)
                                Padding(
                                  padding: EdgeInsets.only(top: compact ? 8 : 18 * scale),
                                  child: DefaultTextStyle.merge(
                                    style: TextStyle(fontSize: 16 * scale),
                                    child: progress,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: controls,
                    child: Row(
                      textDirection: TextDirection.ltr,
                      spacing: 12 * scale,
                      children: [
                        if (empty) ...[
                          _key(
                            scale,
                            strings.shuffleAll,
                            Icons.shuffle_rounded,
                            onShuffle == null ? null : () => onShuffle!(false),
                            primary: true,
                          ),
                          _key(
                            scale,
                            strings.favorites,
                            Icons.favorite_rounded,
                            onShuffle == null ? null : () => onShuffle!(true),
                          ),
                        ] else ...[
                          _key(
                            scale,
                            strings.skipToPreviousTrackButtonTooltip,
                            Icons.skip_previous_rounded,
                            onPrevious,
                            transport: true,
                          ),
                          _key(
                            scale,
                            strings.togglePlaybackButtonTooltip,
                            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            onToggle,
                            primary: true,
                            transport: true,
                          ),
                          _key(
                            scale,
                            strings.skipToNextTrackButtonTooltip,
                            Icons.skip_next_rounded,
                            onNext,
                            transport: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
              return Column(
                spacing: compact ? 10 : 20 * scale,
                children: [
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: gap,
                      children: [
                        if (wide)
                          SizedBox.square(
                            dimension: cover,
                            child: empty
                                ? DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(20),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [Color(0xff194b51), Color(0xff142332)],
                                      ),
                                    ),
                                    child: Icon(Icons.graphic_eq_rounded, size: cover * .62, color: _mint),
                                  )
                                : artwork,
                          ),
                        Expanded(child: content),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: dock,
                    child: Row(
                      spacing: 8 * scale,
                      children: [
                        _key(scale, strings.library, Icons.library_music_rounded, onLibrary),
                        if (!empty)
                          _key(
                            scale,
                            strings.shuffleAll,
                            Icons.shuffle_rounded,
                            onShuffle == null ? null : () => onShuffle!(false),
                          ),
                        _key(scale, strings.downloads, Icons.download_done_rounded, onDownloads),
                        _key(
                          scale,
                          waitingFor ?? strings.offlineMode,
                          waitingFor != null
                              ? Icons.vpn_key_rounded
                              : offline
                              ? Icons.cloud_off_rounded
                              : Icons.cloud_outlined,
                          onOffline,
                          primary: offline,
                          toggled: offline,
                        ),
                        _key(
                          scale,
                          syncing ? strings.syncingDownloadSize : 'Sync',
                          Icons.sync_rounded,
                          offline || syncing ? null : onSync,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _key(
    double scale,
    String label,
    IconData icon,
    VoidCallback? tap, {
    bool primary = false,
    bool transport = false,
    bool? toggled,
  }) {
    final color = tap == null
        ? Colors.white38
        : primary
        ? const Color(0xff062920)
        : Colors.white;
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        enabled: tap != null,
        toggled: toggled,
        onTap: tap,
        excludeSemantics: true,
        child: Material(
          color: primary && tap != null ? _mint : _panel,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: tap,
            child: SizedBox.expand(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, size: (transport ? (primary ? 76 : 58) : 32) * scale, color: color),
                      if (!transport)
                        Text(
                          label,
                          style: TextStyle(fontSize: 18 * scale, fontWeight: FontWeight.w600, color: color),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
