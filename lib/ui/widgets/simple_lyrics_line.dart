import 'package:flutter/material.dart';

import 'package:lrc/lrc.dart';

import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/lyrics_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/romanizer/romanizer.dart';
import 'package:namida/controller/romanizer/romanizer_engine.dart';
import 'package:namida/controller/settings_controller.dart';
import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/lyrics_karaoke_text.dart';
import 'package:namida/ui/widgets/lyrics_style_builder.dart';

part 'simple_lyrics_line.rows.dart';

/// built by claude (based on lyrics_lrc_parsed_view.dart)
class SimpleLyricsLineWidget extends StatefulWidget {
  final TextStyle? style;
  final TextAlign textAlign;
  final int maxLines;
  final bool softWrap;
  final Rxn<Lrc>? customSourceRx;
  final bool respectEndTimestamps;
  final bool stretchToItemDuration;

  /// shrinks the font by [shrinkFactor] when the line overflows [maxLines], then allows one extra line.
  final bool fitToWidth;

  /// translations/romanizations sharing the line's timestamp, one smaller line each below it.
  final int maxSecondaryLines;

  /// lets secondary lines wrap into the height left below the primary line, needs [fitToWidth].
  final bool wrapSecondaryLines;

  /// word synced lines sweep word by word, others get a short reveal or a whole-line sweep. false keeps plain text.
  final bool karaoke;

  /// follows [LyricsView.simpleLine], false for lyrics over a video or artwork that need their own [style].
  final bool followsUserStyle;
  final MiniLyricsLayout? miniLayout;
  final bool preview;
  final LyricsEffects? effects;
  final Color? inactiveColor;

  const SimpleLyricsLineWidget({
    super.key,
    this.style,
    this.textAlign = TextAlign.center,
    this.maxLines = 1,
    this.softWrap = false,
    this.customSourceRx,
    this.respectEndTimestamps = false,
    this.stretchToItemDuration = true,
    this.fitToWidth = false,
    this.maxSecondaryLines = _defaultMaxSecondaryLines,
    this.wrapSecondaryLines = false,
    this.karaoke = true,
    this.followsUserStyle = true,
    this.preview = false,
  }) : miniLayout = null,
       effects = null,
       inactiveColor = null,
       assert(!wrapSecondaryLines || fitToWidth);

  const SimpleLyricsLineWidget.mini({
    super.key,
    required MiniLyricsLayout layout,
    required this.preview,
    required TextStyle textStyle,
    required LyricsEffects karaokeEffects,
    required this.textAlign,
    required this.inactiveColor,
  }) : miniLayout = layout,
       style = textStyle,
       effects = karaokeEffects,
       maxLines = 3,
       maxSecondaryLines = 2,
       softWrap = true,
       customSourceRx = null,
       respectEndTimestamps = false,
       stretchToItemDuration = true,
       fitToWidth = false,
       wrapSecondaryLines = false,
       karaoke = true,
       followsUserStyle = false;

  static const shrinkFactor = 0.875;
  static const lineHeightFactor = 1.3;
  static const _secondaryFontFactor = 0.8;
  static const _secondaryAlpha = 0.7;
  static const _defaultMaxSecondaryLines = 1;

  /// tallest layout [fitToWidth] can pick for [lrc], for layouts reserving the room ahead of time.
  static double fittedMaxHeight({
    required Lrc lrc,
    required double fontSize,
    required int maxLines,
    int maxSecondaryLines = _defaultMaxSecondaryLines,
    required TextScaler textScaler,
  }) {
    final style = settings.lyricsStyleR(LyricsView.simpleLine);
    final height = style.spacing ?? lineHeightFactor;
    fontSize *= style.scale ?? 1.0;
    final primaryHeight = textScaler.scale(fontSize * shrinkFactor) * height * (maxLines + 1);
    if (maxSecondaryLines == 0 || !_hasSecondaryLines(lrc)) return primaryHeight;
    final secondaryLineHeight = textScaler.scale(fontSize * _secondaryFontFactor) * height;
    return primaryHeight + secondaryLineHeight * maxSecondaryLines;
  }

  static final _secondarySourcesCache = Expando<_SecondarySources>();

  static bool _hasSecondaryLines(Lrc lrc) {
    final sources = _secondarySourcesCache[lrc] ??= _findSecondarySources(lrc);
    return sources.hasSharedTimestamps || (sources.needsRomanization && settings.romanizeLyrics.value);
  }

  /// mirrors the grouping of [LrcExtensions.forUiDisplay]: lines sharing a timestamp, or romanized copies.
  static _SecondarySources _findSecondarySources(Lrc lrc) {
    var hasSharedTimestamps = false;
    var needsRomanization = false;
    final timestamps = <Duration>{};
    for (final line in lrc.lyrics) {
      if (line.isBGLyrics || line.readableText.isEmpty) continue;
      if (!hasSharedTimestamps && !timestamps.add(line.timestamp)) hasSharedTimestamps = true;
      if (!needsRomanization && RomanizerEngine.needsRomanization(line.readableText)) needsRomanization = true;
      if (hasSharedTimestamps && needsRomanization) break;
    }
    return (hasSharedTimestamps: hasSharedTimestamps, needsRomanization: needsRomanization);
  }

  /// max lines of each secondary line: one each, then every extra line goes to the one with the most characters per line so far.
  @visibleForTesting
  static List<int> splitSecondaryLinesBudget(int budget, List<int> textLengths) {
    final count = textLengths.length;
    final linesCounts = List.filled(count, 1);
    if (count == 0) return linesCounts;
    var extraLinesLeft = budget - count;
    while (extraLinesLeft > 0) {
      var neediestIndex = 0;
      for (var i = 1; i < count; i++) {
        final isNeedier = textLengths[i] * linesCounts[neediestIndex] > textLengths[neediestIndex] * linesCounts[i];
        if (isNeedier) neediestIndex = i;
      }
      linesCounts[neediestIndex]++;
      extraLinesLeft--;
    }
    return linesCounts;
  }

  @override
  State<SimpleLyricsLineWidget> createState() => _SimpleLyricsLineWidgetState();
}

class _SimpleLyricsLineWidgetState extends State<SimpleLyricsLineWidget> {
  final _currentLine = Rxn<LrcLine>();
  var _lines = <LrcLine>[];
  var _highlightTimestampsMap = <Duration, List<int>>{}; // timestamp: [index]
  var _lineResolver = LrcLineResolver.empty;

  late final _preview = widget.preview ? LyricsPreview() : null;
  late final Rxn<Lrc> _source = widget.customSourceRx ?? Lyrics.inst.currentLyricsLRC;
  late final _position = _preview?.positionMS ?? Player.inst.nowPlayingPosition;

  _LyricsRows? _rows;
  late LyricsEffects? _karaokeEffects = _getKaraokeEffects();

  @override
  void didUpdateWidget(SimpleLyricsLineWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.miniLayout != oldWidget.miniLayout && (_rows == null || widget.miniLayout == MiniLyricsLayout.current)) _prepareRows();
  }

  void _prepareRows() {
    final layout = widget.miniLayout;
    _rows = layout == null || layout == MiniLyricsLayout.current ? null : _LyricsRows(_lines, _lineResolver, widget.maxSecondaryLines);
  }

  LyricsEffects? _getKaraokeEffects() => widget.karaoke ? LyricsEffects.of(settings.lyricsEffectsLine.value) : null;

  void _onEffectsSettingChanged() => refreshState(() => _karaokeEffects = _getKaraokeEffects());

  LrcLine? _fitLine;
  double _fitMaxWidth = -1;
  TextStyle? _fitStyle;
  TextScaler? _fitScaler;
  Locale? _fitLocale;
  TextStyle? _fitResultStyle;
  int _fitResultMaxLines = 1;
  double _fitResultHeight = double.infinity;

  void _resolveFit(TextStyle? style, double lineHeight, LrcLine line, String text, double maxWidth, TextDirection direction, TextScaler scaler, Locale? locale) {
    if (identical(line, _fitLine) && maxWidth == _fitMaxWidth && scaler == _fitScaler && locale == _fitLocale && style == _fitStyle) return;
    _fitLine = line;
    _fitMaxWidth = maxWidth;
    _fitScaler = scaler;
    _fitLocale = locale;
    _fitStyle = style;

    // -- fixed line height, otherwise the painted band doesn't match [fittedMaxHeight].
    final fittedStyle = (style ?? const TextStyle()).copyWith(height: lineHeight);

    final maxLines = widget.maxLines;
    if (!maxWidth.isFinite) {
      _fitResultStyle = fittedStyle;
      _fitResultMaxLines = maxLines;
      _fitResultHeight = double.infinity;
      return;
    }

    final paintedHeightBehavior = widget.karaoke ? LyricsKaraokeText.textHeightBehavior : null;
    final painter = TextPainter(
      textDirection: direction,
      textAlign: widget.textAlign,
      textScaler: scaler,
      locale: locale,
      textHeightBehavior: paintedHeightBehavior,
    );
    bool fits(TextStyle? style, int lines) {
      painter
        ..text = TextSpan(text: text, style: style)
        ..maxLines = lines
        ..layout(maxWidth: maxWidth);
      return !painter.didExceedMaxLines;
    }

    if (fits(fittedStyle, maxLines)) {
      _fitResultStyle = fittedStyle;
      _fitResultMaxLines = maxLines;
      _fitResultHeight = painter.height;
    } else {
      final fontSize = (fittedStyle.fontSize ?? 14.0) * SimpleLyricsLineWidget.shrinkFactor;
      final small = fittedStyle.copyWith(fontSize: fontSize);
      _fitResultStyle = small;
      if (fits(small, maxLines)) {
        _fitResultMaxLines = maxLines;
        _fitResultHeight = painter.height;
      } else {
        _fitResultMaxLines = maxLines + 1;
        final lineHeightPx = scaler.scale(fontSize) * lineHeight;
        _fitResultHeight = painter.height + lineHeightPx;
      }
    }
    painter.dispose();
  }

  int _getSecondaryLinesBudget(double maxHeight, TextScaler scaler, TextStyle? style, double lineHeight) {
    final fontSize = style?.fontSize ?? 14.0;
    final secondaryLineHeight = scaler.scale(fontSize * SimpleLyricsLineWidget._secondaryFontFactor) * lineHeight;
    final heightLeft = maxHeight - _fitResultHeight;
    if (!heightLeft.isFinite) return 0;
    return (heightLeft / secondaryLineHeight).floor();
  }

  @override
  void initState() {
    super.initState();
    _fillLines();
    if (!widget.preview) _source.addListener(_fillLines);
    _position.addListener(_updateLine);
    if (widget.karaoke && widget.effects == null) settings.lyricsEffectsLine.addListener(_onEffectsSettingChanged);
  }

  @override
  void dispose() {
    if (!widget.preview) _source.removeListener(_fillLines);
    _position.removeListener(_updateLine);
    _preview?.dispose();
    if (widget.karaoke && widget.effects == null) settings.lyricsEffectsLine.removeListener(_onEffectsSettingChanged);
    _currentLine.close();
    super.dispose();
  }

  void _fillLines() {
    final lrc = _preview?.lyrics ?? _source.value;
    if (lrc == null) {
      _lines = [];
      _highlightTimestampsMap = {};
      _lineResolver = LrcLineResolver.empty;
      _rows = null;
      _currentLine.value = null;
      return;
    }
    final romanizer = !widget.preview && widget.maxSecondaryLines > 0 ? Romanizer.inst.lyricsRomanizer(lrc) : null;
    final stretchMultiplier = !widget.preview && widget.stretchToItemDuration ? Lyrics.inst.getStretchMultiplier(lrc) : 0.0;
    final uiInfo = lrc.forUiDisplay(
      stretchMultiplier,
      durationDifferenceToInsertEmptyLine: const Duration(seconds: 1),
      extraOffsetDuration: widget.preview ? Duration.zero : Duration(milliseconds: settings.visualDelayMS.value),
      romanizer: romanizer,
    );
    _lines = uiInfo.uiLyricsLines;
    _highlightTimestampsMap = uiInfo.highlightTimestampsMap;
    _lineResolver = uiInfo.lineResolver;
    if (_lines.isEmpty) _currentLine.value = null;
    if (widget.miniLayout != null) _prepareRows();
    _updateLine();
  }

  static Duration? _lineEndTimestamp(LrcLine line) {
    final parts = line.parts;
    if (parts == null || parts.isEmpty) return null;
    return parts.last.endTimestamp;
  }

  void _updateLine() {
    final lines = _lines;
    if (lines.isEmpty) return;

    final positionMS = _position.value;
    final lineIndex = _lineResolver.indexAt(positionMS);
    var newLine = lineIndex < 0 ? null : lines[lineIndex];
    if (newLine != null && widget.respectEndTimestamps) {
      final end = _lineEndTimestamp(newLine);
      if (end != null && end.inMilliseconds <= positionMS + LrcLineResolver.kToleranceMS) newLine = null;
    }
    if (!identical(_currentLine.value, newLine)) _currentLine.value = newLine;
  }

  Duration? _nextLineStartOf(LrcLine line) {
    final lastIndex = _highlightTimestampsMap[line.timestamp]?.lastOrNull;
    if (lastIndex == null) return null;
    final nextIndex = lastIndex + 1;
    return nextIndex < _lines.length ? _lines[nextIndex].timestamp : null;
  }

  List<LrcLine> _secondaryLinesOf(LrcLine line) {
    final maxCount = widget.maxSecondaryLines;
    if (maxCount == 0) return const [];
    final indices = _highlightTimestampsMap[line.timestamp];
    if (indices == null || indices.length < 2) return const [];
    final secondaryLines = <LrcLine>[];
    for (final index in indices) {
      final other = _lines[index];
      if (identical(other, line) || other.isBGLyrics || other.readableText.isEmpty) continue;
      secondaryLines.add(other);
      if (secondaryLines.length == maxCount) break;
    }
    return secondaryLines;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.followsUserStyle || !widget.karaoke) return _buildLine(context, null);
    return LyricsStyleBuilder(view: LyricsView.simpleLine, builder: _buildLine);
  }

  Widget _buildLine(BuildContext context, ResolvedLyricsStyle? resolved) {
    final style = resolved == null || !resolved.style.hasText && resolved.active == null ? widget.style : resolved.apply(widget.style ?? DefaultTextStyle.of(context).style);
    final align = resolved?.style.align ?? widget.textAlign;
    final karaoke = resolved == null ? _karaokeEffects : _karaokeEffects?.forStyle(resolved.style);
    final height = resolved?.style.spacing ?? SimpleLyricsLineWidget.lineHeightFactor;
    return ObxO(
      rx: _currentLine,
      builder: (context, line) {
        final layout = widget.miniLayout;
        if (layout != null) {
          return _MiniLyricsRows(
            source: this,
            layout: layout,
            current: line,
          );
        }
        final text = line?.readableText ?? '';
        final Widget child;
        if (text.isEmpty) {
          child = const SizedBox.shrink(key: ValueKey(''));
        } else {
          final key = ValueKey(line!.timestamp);
          final direction = line.isRTL == true ? TextDirection.rtl : TextDirection.ltr;
          final secondaryLines = _secondaryLinesOf(line);
          final lineEnd = _nextLineStartOf(line);
          child = widget.fitToWidth
              ? LayoutBuilder(
                  key: key,
                  builder: (context, constraints) {
                    final textScaler = MediaQuery.textScalerOf(context);
                    final locale = Localizations.maybeLocaleOf(context);
                    _resolveFit(style, height, line, text, constraints.maxWidth, direction, textScaler, locale);
                    final maxLines = _fitResultMaxLines;
                    final secondaryLinesBudget = widget.wrapSecondaryLines && secondaryLines.isNotEmpty
                        ? _getSecondaryLinesBudget(constraints.maxHeight, textScaler, style, height)
                        : 0;
                    return _LinesBlock(
                      primary: _PrimaryLine(
                        line: line,
                        lineEnd: lineEnd,
                        style: _fitResultStyle,
                        textAlign: align,
                        textDirection: direction,
                        maxLines: maxLines,
                        softWrap: widget.softWrap || maxLines > widget.maxLines,
                        karaoke: karaoke,
                        inactiveColor: resolved?.inactive,
                        previewPosition: _preview?.positionMS,
                        lineHeight: height,
                      ),
                      secondaryLines: secondaryLines,
                      secondaryColor: resolved?.inactive,
                      secondaryLineHeight: height,
                      secondaryLinesBudget: secondaryLinesBudget,
                      baseStyle: style,
                      textAlign: align,
                    );
                  },
                )
              : _LinesBlock(
                  key: key,
                  primary: _PrimaryLine(
                    line: line,
                    lineEnd: lineEnd,
                    style: style,
                    textAlign: align,
                    textDirection: direction,
                    maxLines: widget.maxLines,
                    softWrap: widget.softWrap,
                    karaoke: karaoke,
                    inactiveColor: resolved?.inactive,
                    previewPosition: _preview?.positionMS,
                    lineHeight: height,
                  ),
                  secondaryLines: secondaryLines,
                  secondaryColor: resolved?.inactive,
                  secondaryLineHeight: height,
                  secondaryLinesBudget: 0,
                  baseStyle: style,
                  textAlign: align,
                );
        }
        final switcher = AnimatedSwitcher(
          duration: const Duration(milliseconds: 250),
          child: child,
        );
        final alignment = resolved?.style.align;
        if (alignment != TextAlign.left && alignment != TextAlign.right) return switcher;
        return Align(
          alignment: alignment == TextAlign.left ? Alignment.centerLeft : Alignment.centerRight,
          heightFactor: 1.0,
          child: switcher,
        );
      },
    );
  }
}

class _PrimaryLine extends StatelessWidget {
  final LrcLine line;
  final Duration? lineEnd;
  final TextStyle? style;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final int maxLines;
  final bool softWrap;
  final LyricsEffects? karaoke;
  final Color? inactiveColor;
  final double lineHeight;
  final RxBaseCore<int>? previewPosition;

  const _PrimaryLine({
    required this.line,
    required this.lineEnd,
    required this.style,
    required this.textAlign,
    required this.textDirection,
    required this.maxLines,
    required this.softWrap,
    required this.karaoke,
    this.inactiveColor,
    this.lineHeight = SimpleLyricsLineWidget.lineHeightFactor,
    this.previewPosition,
  });

  @override
  Widget build(BuildContext context) {
    final karaoke = this.karaoke;
    if (karaoke == null) {
      return Text(
        line.readableText,
        style: style,
        textAlign: textAlign,
        textDirection: textDirection,
        maxLines: maxLines,
        softWrap: softWrap,
        overflow: TextOverflow.fade,
      );
    }
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final isDark = context.isDarkMode;
    return Obx(
      (context) => LyricsKaraokeText(
        line: line,
        lineEnd: lineEnd,
        textStyle: effectiveStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        accentColor: CurrentColor.inst.miniplayerColor,
        isDark: isDark,
        effects: karaoke,
        previewPosition: previewPosition,
        maxLines: maxLines,
        lineHeight: lineHeight,
        inactiveColor: inactiveColor,
      ),
    );
  }
}

class _LinesBlock extends StatelessWidget {
  final Widget primary;
  final List<LrcLine> secondaryLines;
  final int secondaryLinesBudget;
  final Color? secondaryColor;
  final double secondaryLineHeight;
  final TextStyle? baseStyle;
  final TextAlign textAlign;

  const _LinesBlock({
    super.key,
    required this.primary,
    required this.secondaryLines,
    required this.secondaryLinesBudget,
    this.secondaryColor,
    this.secondaryLineHeight = SimpleLyricsLineWidget.lineHeightFactor,
    required this.baseStyle,
    required this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    if (secondaryLines.isEmpty) return primary;
    final textLengths = secondaryLines.map((e) => e.readableText.length).toFixedList();
    final linesCounts = SimpleLyricsLineWidget.splitSecondaryLinesBudget(secondaryLinesBudget, textLengths);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        primary,
        ...secondaryLines.indexed.map(
          (e) {
            final (index, secondaryLine) = e;
            return _SecondaryLine(
              line: secondaryLine,
              baseStyle: baseStyle,
              color: secondaryColor,
              height: secondaryLineHeight,
              textAlign: textAlign,
              maxLines: linesCounts[index],
            );
          },
        ),
      ],
    );
  }
}

class _SecondaryLine extends StatelessWidget {
  final LrcLine line;
  final TextStyle? baseStyle;
  final TextAlign textAlign;
  final int maxLines;
  final Color? color;
  final double height;

  const _SecondaryLine({
    required this.color,
    required this.height,
    required this.line,
    required this.baseStyle,
    required this.textAlign,
    required this.maxLines,
  });

  @override
  Widget build(BuildContext context) {
    final style = baseStyle ?? const TextStyle();
    final fontSize = (style.fontSize ?? 14.0) * SimpleLyricsLineWidget._secondaryFontFactor;
    final color = style.color;
    final secondaryColor = this.color ?? color?.withOpacityExt(color.a * SimpleLyricsLineWidget._secondaryAlpha);
    final secondaryStyle = style.copyWith(
      fontSize: fontSize,
      height: height,
      color: secondaryColor,
    );
    return Text(
      line.readableText,
      style: secondaryStyle,
      textAlign: textAlign,
      textDirection: line.isRTL == true ? TextDirection.rtl : TextDirection.ltr,
      maxLines: maxLines,
      softWrap: maxLines > 1,
      overflow: TextOverflow.fade,
    );
  }
}

typedef _SecondarySources = ({bool hasSharedTimestamps, bool needsRomanization});
