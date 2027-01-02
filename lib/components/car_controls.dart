import 'dart:math' as math;

import 'package:finamp/extensions/localizations.dart';
import 'package:flutter/material.dart';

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
    required this.onLibrary,
    required this.onOffline,
    required this.onShuffle,
    required this.onPrevious,
    required this.onToggle,
    required this.onNext,
    this.onMark,
    this.upcoming = const [],
  });

  final VoidCallback? onMark;
  final String? title, waitingFor;
  final List<String> upcoming;
  final String subtitle;
  final Widget artwork, progress;
  final bool playing, offline;
  final VoidCallback onLibrary, onOffline, onPrevious, onToggle, onNext;
  final ValueChanged<bool>? onShuffle;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final colors = ColorScheme.of(context);
    return Scaffold(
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
                              style: TextStyle(color: colors.onSurfaceVariant, fontSize: compact ? 21 : 26 * scale),
                            ),
                            if (waitingFor != null)
                              Text(
                                waitingFor!,
                                style: TextStyle(color: colors.primary, fontSize: 18 * scale),
                              ),
                            if (!empty && height >= 270)
                              Padding(
                                padding: EdgeInsets.only(top: compact ? 8 : 18 * scale),
                                child: DefaultTextStyle.merge(
                                  style: TextStyle(fontSize: 16 * scale),
                                  child: progress,
                                ),
                              ),
                            if (!empty && upcoming.isNotEmpty && height >= 330)
                              Container(
                                margin: EdgeInsets.only(top: 10 * scale),
                                padding: EdgeInsets.symmetric(horizontal: 14 * scale, vertical: 7 * scale),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'UP NEXT',
                                      style: TextStyle(
                                        color: colors.primary,
                                        fontSize: 13 * scale,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 1.4,
                                      ),
                                    ),
                                    for (final (index, label) in upcoming.take(3).indexed)
                                      Row(
                                        children: [
                                          SizedBox(
                                            width: 26 * scale,
                                            child: Text(
                                              '${index + 1}',
                                              style: TextStyle(color: colors.primary, fontSize: 16 * scale),
                                            ),
                                          ),
                                          Expanded(
                                            child: Text(
                                              label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 17 * scale,
                                                height: 1.35,
                                                fontWeight: index == 0 ? FontWeight.w600 : FontWeight.normal,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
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
                          colors,
                          scale,
                          strings.shuffleAll,
                          Icons.shuffle_rounded,
                          onShuffle == null ? null : () => onShuffle!(false),
                          primary: true,
                        ),
                        _key(
                          colors,
                          scale,
                          strings.favorites,
                          Icons.favorite_rounded,
                          onShuffle == null ? null : () => onShuffle!(true),
                        ),
                      ] else ...[
                        _key(
                          colors,
                          scale,
                          strings.skipToPreviousTrackButtonTooltip,
                          Icons.skip_previous_rounded,
                          onPrevious,
                          transport: true,
                        ),
                        _key(
                          colors,
                          scale,
                          strings.togglePlaybackButtonTooltip,
                          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                          onToggle,
                          primary: true,
                          transport: true,
                        ),
                        _key(
                          colors,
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
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [colors.primaryContainer, colors.surfaceContainerHigh],
                                    ),
                                  ),
                                  child: Icon(Icons.graphic_eq_rounded, size: cover * .62, color: colors.primary),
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
                      _key(colors, scale, strings.library, Icons.library_music_rounded, onLibrary),
                      if (!empty)
                        _key(
                          colors,
                          scale,
                          strings.shuffleAll,
                          Icons.shuffle_rounded,
                          onShuffle == null ? null : () => onShuffle!(false),
                        ),
                      _key(
                        colors,
                        scale,
                        strings.offlineMode,
                        offline ? Icons.cloud_off_rounded : Icons.cloud_outlined,
                        onOffline,
                        primary: offline,
                        toggled: offline,
                      ),
                      _key(colors, scale, 'Mark & skip', Icons.flag_outlined, onMark),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _key(
    ColorScheme colors,
    double scale,
    String label,
    IconData icon,
    VoidCallback? tap, {
    bool primary = false,
    bool transport = false,
    bool? toggled,
  }) {
    final color = tap == null
        ? colors.onSurface.withValues(alpha: .38)
        : primary
        ? colors.onPrimary
        : colors.onSurface;
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        enabled: tap != null,
        toggled: toggled,
        onTap: tap,
        excludeSemantics: true,
        child: Material(
          color: primary && tap != null ? colors.primary : colors.surfaceContainerHigh,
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
