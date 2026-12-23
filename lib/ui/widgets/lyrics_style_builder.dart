import 'dart:async';

import 'package:flutter/material.dart';

import 'package:lrc/lrc.dart';

import 'package:namida/class/color_m.dart';
import 'package:namida/class/lyrics_style.dart';
import 'package:namida/class/track.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/translations/language.dart';
import 'package:namida/core/utils.dart';

class ResolvedLyricsStyle {
  final LyricsStyle style;
  final Color? active;
  final Color? inactive;
  final Color? background;

  const ResolvedLyricsStyle(this.style, this.active, this.inactive, this.background);

  TextStyle apply(TextStyle base, {bool applyScale = true}) {
    if (!style.hasText && active == null) return base;
    return base.copyWith(
      color: active,
      fontSize: !applyScale || style.scale == null ? null : (base.fontSize ?? 14.0) * style.scale!,
      fontWeight: style.weight == null ? null : FontWeight(style.weight!),
      height: style.spacing,
      shadows: _shadows(active ?? base.color ?? Colors.white),
    );
  }

  List<Shadow>? _shadows(Color color) {
    final outline = style.outline;
    final shadow = style.shadow;
    if (!outline && !shadow) return null;
    final contrast = ThemeData.estimateBrightnessForColor(color) == Brightness.light ? Colors.black : Colors.white;
    return [
      if (shadow) Shadow(color: contrast, blurRadius: 5.0, offset: const Offset(0.0, 2.0)),
      if (outline) ...[
        Shadow(color: contrast, offset: const Offset(-1.0, 0.0)),
        Shadow(color: contrast, offset: const Offset(1.0, 0.0)),
        Shadow(color: contrast, offset: const Offset(0.0, -1.0)),
        Shadow(color: contrast, offset: const Offset(0.0, 1.0)),
      ],
    ];
  }
}

class LyricsStyleBuilder extends StatefulWidget {
  final LyricsView view;
  final Widget Function(BuildContext context, ResolvedLyricsStyle style) builder;

  const LyricsStyleBuilder({
    super.key,
    required this.view,
    required this.builder,
  });

  @override
  State<LyricsStyleBuilder> createState() => _LyricsStyleBuilderState();
}

class _LyricsStyleBuilderState extends State<LyricsStyleBuilder> {
  Playable? _paletteItem;
  Future<NamidaColor?>? _palette;

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDarkMode;
    return Obx(
      (context) {
        final view = widget.view;
        final style = settings.lyricsStyleR(view);
        final background = view == LyricsView.mini ? settings.miniLyrics.valueR.background : LyricsColor.auto;
        final follow = style.active.followsArtwork || style.inactive.followsArtwork || background.followsArtwork;
        final item = follow ? Player.inst.currentItem.valueR : null;
        if (_paletteItem != item) {
          _paletteItem = item;
          _palette = item == null ? null : CurrentColor.inst.getCurrentItemColors();
        }

        Widget content(Color? artwork) {
          final tint = artwork == null ? null : HSLColor.fromColor(artwork);
          final foreground = tint?.withLightness(isDark ? 0.78 : 0.32).toColor();
          return widget.builder(
            context,
            ResolvedLyricsStyle(
              style,
              style.active.followsArtwork ? foreground : style.active.color,
              style.inactive.followsArtwork ? foreground?.withOpacityExt(0.6) : style.inactive.color,
              background.followsArtwork ? tint?.withLightness(isDark ? 0.12 : 0.92).toColor() : background.color,
            ),
          );
        }

        // -- the snapshot keeps the previous palette until the new one is ready
        return FutureBuilder(
          future: _palette,
          builder: (context, snapshot) => content(item == null ? null : snapshot.data?.color),
        );
      },
    );
  }
}

class LyricsPreview {
  static const _kLineMS = 4000;
  static const _kDurationMS = _kLineMS * 4;
  static const _kStep = Duration(milliseconds: 200);
  final positionMS = 0.obso;
  final Lrc lyrics;
  late final Timer _timer;

  LyricsPreview({bool withInterlude = false})
    : lyrics = Lrc(
        type: LrcTypes.enhanced,
        lyrics: [
          _line(0, lang.lyricsPreviewLine1),
          _line(_kLineMS, lang.lyricsPreviewLine2),
          _line(2 * _kLineMS, lang.lyricsPreviewLine3, timed: false),
          if (withInterlude) _line(10500, '', timed: false),
          _line(3 * _kLineMS, lang.lyricsPreviewLine4),
        ],
      ) {
    _timer = Timer.periodic(_kStep, (timer) {
      positionMS.value = timer.tick * _kStep.inMilliseconds % _kDurationMS;
    });
  }

  static LrcLine _line(int startMS, String text, {bool timed = true}) {
    List<LrcLinePart>? parts;
    if (timed && text.isNotEmpty) {
      final words = RegExp(r'\S+\s*').allMatches(text).map((match) => match[0]!).toFixedList();
      final units = words.length > 1 ? words : text.characters.toFixedList();
      Duration at(int i) => Duration(milliseconds: startMS + _kLineMS * i ~/ units.length);
      parts = [
        for (int i = 0; i < units.length; i++)
          LrcLinePart(
            startTimestamp: at(i),
            endTimestamp: at(i + 1),
            lyrics: units[i],
          ),
      ];
    }
    return LrcLine(
      timestamp: Duration(milliseconds: startMS),
      originalIndex: startMS,
      lyrics: text,
      readableText: text,
      type: parts == null ? LrcTypes.simple : LrcTypes.enhanced,
      parts: parts,
      person: null,
      isRTL: LrcParser.isLrcLineRTL(text),
    );
  }

  void dispose() {
    _timer.cancel();
    positionMS.close();
  }
}
