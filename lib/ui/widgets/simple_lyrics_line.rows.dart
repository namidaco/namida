// by claude
part of 'simple_lyrics_line.dart';

class _MiniLyricsRows extends StatelessWidget {
  final _SimpleLyricsLineWidgetState source;
  final MiniLyricsLayout layout;
  final LrcLine? current;

  const _MiniLyricsRows({
    required this.source,
    required this.layout,
    required this.current,
  });

  static const _kTransition = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    final rows = source._rows;
    final current = this.current;
    final hasCurrent = current != null && !current.isBGLyrics && current.readableText.isNotEmpty;
    if (rows == null) {
      return AnimatedSwitcher(
        duration: _kTransition,
        child: hasCurrent
            ? _MiniLyricsRow(
                key: ValueKey(current.timestamp),
                source: source,
                line: current,
                isActive: true,
              )
            : const SizedBox.shrink(),
      );
    }

    final index = current == null ? 0 : rows.indexAtTimestamp[current.timestamp] ?? 0;
    final activeIndex = hasCurrent ? index : null;
    final nextIndex = hasCurrent ? index + 1 : index;
    final options = source.widget;
    final style = options.style!;
    final scaler = MediaQuery.textScalerOf(context);
    final lineHeight = scaler.scale(style.fontSize!) * style.height!;
    final secondaryHeight = lineHeight * SimpleLyricsLineWidget._secondaryFontFactor;
    final minHeight = lineHeight + secondaryHeight * rows.maxSecondaryLines;
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        if (height <= 0.0 || constraints.maxWidth <= 0.0) return const SizedBox.shrink();
        final isScrolling = layout == MiniLyricsLayout.scrolling;
        final isAlternating = layout == MiniLyricsLayout.alternating;
        final rowHeight = isScrolling ? minHeight.withMaximum(height / 3) : height / 2;
        final center = (height - rowHeight) / 2;
        final radius = isScrolling ? (center / rowHeight).ceil() + 1 : 0;
        final firstIndex = isScrolling ? (index - radius).withMinimum(0) : index;
        final lastIndex = isScrolling ? index + radius : nextIndex;
        final inset = isAlternating ? constraints.maxWidth * 0.08 : 0.0;
        final children = <Widget>[];
        for (int i = firstIndex; i <= lastIndex && i < rows.lines.length; i++) {
          final line = rows.lines[i];
          final isActive = i == activeIndex;
          final isTop = isAlternating ? i.isEven : isActive;
          final top = isScrolling
              ? center + (i - index) * rowHeight
              : isTop
              ? 0.0
              : rowHeight;
          final row = _MiniLyricsRow(
            source: source,
            line: line,
            isActive: isActive,
            alignment: isScrolling
                ? Alignment.center
                : isTop
                ? Alignment.bottomCenter
                : Alignment.topCenter,
          );
          final key = ValueKey(line.timestamp);
          children.add(
            isScrolling
                ? AnimatedPositioned(
                    key: key,
                    duration: _kTransition,
                    curve: Curves.easeOut,
                    top: top,
                    height: rowHeight,
                    left: 0.0,
                    right: 0.0,
                    child: row,
                  )
                : Positioned(
                    key: key,
                    top: top,
                    height: rowHeight,
                    left: isTop ? 0.0 : inset,
                    right: isTop ? inset : 0.0,
                    child: row,
                  ),
          );
        }
        return Stack(
          fit: StackFit.expand,
          children: children,
        );
      },
    );
  }
}

class _MiniLyricsRow extends StatelessWidget {
  final _SimpleLyricsLineWidgetState source;
  final LrcLine line;
  final bool isActive;
  final Alignment alignment;

  const _MiniLyricsRow({
    super.key,
    required this.source,
    required this.line,
    required this.isActive,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final options = source.widget;
    final baseStyle = options.style!;
    final inactiveColor = options.inactiveColor ?? baseStyle.color?.withOpacityExt(0.6);
    final style = isActive ? baseStyle : baseStyle.copyWith(color: inactiveColor);
    final direction = line.isRTL == true ? TextDirection.rtl : TextDirection.ltr;
    final secondary = source._secondaryLinesOf(line);
    final scaler = MediaQuery.textScalerOf(context);
    final lineHeight = scaler.scale(style.fontSize!) * style.height!;
    final lineEnd = isActive ? source._nextLineStartOf(line) : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final secondaryHeight = secondary.length * lineHeight * SimpleLyricsLineWidget._secondaryFontFactor;
        final available = (constraints.maxHeight - secondaryHeight) / lineHeight;
        final maxLines = available.floor().clamp(1, options.maxLines);
        return FittedBox(
          alignment: alignment,
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: constraints.maxWidth,
            child: _LinesBlock(
              primary: ConstrainedBox(
                constraints: BoxConstraints(minHeight: lineHeight),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PrimaryLine(
                      line: line,
                      lineEnd: lineEnd,
                      style: style,
                      textAlign: options.textAlign,
                      textDirection: direction,
                      maxLines: maxLines,
                      softWrap: true,
                      karaoke: isActive ? options.effects : null,
                      previewPosition: source._preview?.positionMS,
                      lineHeight: style.height!,
                      inactiveColor: options.inactiveColor,
                    ),
                  ],
                ),
              ),
              secondaryLines: secondary,
              secondaryLinesBudget: 0,
              secondaryColor: options.inactiveColor,
              secondaryLineHeight: style.height!,
              baseStyle: style,
              textAlign: options.textAlign,
            ),
          ),
        );
      },
    );
  }
}

class _LyricsRows {
  final lines = <LrcLine>[];
  final indexAtTimestamp = <Duration, int>{};
  int maxSecondaryLines = 0;

  _LyricsRows(List<LrcLine> allLines, LrcLineResolver resolver, int secondaryLimit) {
    for (final index in resolver.lineIndices) {
      final line = allLines[index];
      indexAtTimestamp[line.timestamp] = lines.length;
      if (line.readableText.isEmpty || line.isBGLyrics) continue;
      lines.add(line);
      if (maxSecondaryLines == secondaryLimit) continue;
      int count = 0;
      for (int i = index + 1; i < allLines.length; i++) {
        final other = allLines[i];
        if (other.timestamp != line.timestamp) break;
        if (!other.isBGLyrics && other.readableText.isNotEmpty) count++;
      }
      if (count > maxSecondaryLines) maxSecondaryLines = count.withMaximum(secondaryLimit);
    }
  }
}
