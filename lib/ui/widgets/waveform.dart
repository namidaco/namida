// ignore_for_file: avoid_rx_value_getter_outside_obx
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'package:namida/class/track.dart';
import 'package:namida/controller/chapters_controller.dart';
import 'package:namida/controller/current_color.dart';
import 'package:namida/controller/miniplayer_controller.dart';
import 'package:namida/controller/player_controller.dart';
import 'package:namida/controller/waveform_controller.dart';
import 'package:namida/core/extensions.dart';
import 'package:namida/core/ntheme.dart';
import 'package:namida/core/utils.dart';
import 'package:namida/ui/widgets/custom_widgets.dart';
import 'package:namida/ui/widgets/jellyfish.dart';

class WaveformComponent extends StatefulWidget {
  final int durationInMilliseconds;
  final Curve curve;
  final double barsMinHeight;
  final double barsMaxHeight;

  static const barWidthFraction = 0.54;
  static const defaultBarsMinHeight = 3.0;
  static const defaultBarsMaxHeight = 64.0;

  const WaveformComponent({
    super.key,
    this.durationInMilliseconds = 600,
    this.curve = Curves.easeInOutQuart,
    this.barsMinHeight = defaultBarsMinHeight,
    this.barsMaxHeight = defaultBarsMaxHeight,
  });

  static final _activeJellies = <_WaveformJelly>{};

  /// for seeks made by the user, not every position change.
  static void pokeAt(int positionMS, {double strength = 1.0}) {
    for (final jelly in _activeJellies) {
      jelly.pokeAt(positionMS, strength);
    }
  }

  @override
  State<WaveformComponent> createState() => WaveformComponentState();
}

class WaveformComponentState extends State<WaveformComponent> with TickerProviderStateMixin {
  void _updateAnimation(bool enabled) async {
    if (enabled) {
      final alreadygoing = _animation.status == AnimationStatus.forward || _animation.status == AnimationStatus.completed;
      if (!alreadygoing) await _animation.animateTo(1.0, curve: widget.curve);
    } else {
      final alreadygoing = _animation.status == AnimationStatus.reverse || _animation.status == AnimationStatus.dismissed;
      if (!alreadygoing) await _animation.animateBack(0.0, curve: widget.curve);
    }
  }

  late final _animation = AnimationController(
    vsync: this,
    lowerBound: 0.0,
    upperBound: 1.0,
    value: WaveformController.inst.isWaveformUIEnabled.value ? 1.0 : 0.0,
    duration: Duration(milliseconds: widget.durationInMilliseconds),
    reverseDuration: Duration(milliseconds: widget.durationInMilliseconds),
  );

  _WaveformJelly? _jelly;

  void _onJellysEnabledChanged() {
    final isEnabled = NamidaJellys.enabledRx.value;
    if (isEnabled == (_jelly != null)) return;
    _jelly?.dispose();
    final jelly = isEnabled ? _createJelly() : null;
    refreshState(() => _jelly = jelly);
  }

  _WaveformJelly _createJelly() => _WaveformJelly(vsync: this)..attach();

  int get _currentDurationInMSR {
    final totalDur = Player.inst.currentItemDuration.valueR;
    if (totalDur != null) return totalDur.inMilliseconds;
    final current = Player.inst.currentItem.valueR;
    if (current is Selectable) {
      return current.track.durationMS;
    }
    return 0;
  }

  void _onWaveformEnabledChanged() => _updateAnimation(WaveformController.inst.isWaveformUIEnabled.value);

  @override
  void initState() {
    super.initState();
    WaveformController.inst.isWaveformUIEnabled.addListener(_onWaveformEnabledChanged);
    if (NamidaJellys.enabled) _jelly = _createJelly();
    NamidaJellys.enabledRx.addListener(_onJellysEnabledChanged);
  }

  @override
  void dispose() {
    WaveformController.inst.isWaveformUIEnabled.removeListener(_onWaveformEnabledChanged);
    _animation.dispose();
    NamidaJellys.enabledRx.removeListener(_onJellysEnabledChanged);
    _jelly?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = NColorsData.of(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final barRadius = Radius.circular(5.0.multipliedRadius);
    const frontOpacity = 0.43;
    final barColorBehind = colors.onSurface.withOpacityExt(0.16);
    final chapterColor = colors.onSurface.withOpacityExt(0.3);
    final barColorFront = colors.onSurface.withOpacityExt(frontOpacity);
    final playedColors = [
      Color.alphaBlend(CurrentColor.inst.miniplayerColor.withOpacityExt(0.71), colors.onSurface).withOpacityExt(frontOpacity),
      Color.alphaBlend(CurrentColor.inst.miniplayerColor.withOpacityExt(0.55), colors.onSurface).withOpacityExt(frontOpacity),
    ];
    final jelly = _jelly;
    return LayoutWidthProvider(
      builder: (context, maxWidth) {
        return Obx(
          (context) {
            final downscaled = WaveformController.inst.currentWaveformUIRx.valueR;
            final chapters = ChaptersController.inst.currentChapters.valueR;
            final durationMS = Player.inst.currentItemDuration.valueR?.inMilliseconds ?? 0;
            final chapterStartsMS = ChaptersController.seekbarStartsMS(chapters, durationMS, maxWidth);
            final barsLayout = WaveformBarsLayout(maxWidth, downscaled.length, pixelRatio);
            final chapterBars = barsLayout.getChapterBars(chapterStartsMS, durationMS);
            return Center(
              child: AnimatedBuilder(
                animation: _animation,
                builder: (context, _) {
                  final barBehind = _NamidaWaveBars(
                    heightPercentage: _animation.value,
                    barColor: barColorBehind,
                    barRadius: barRadius,
                    waveList: downscaled,
                    barsLayout: barsLayout,
                    barMinHeight: widget.barsMinHeight,
                    barMaxHeight: widget.barsMaxHeight,
                    chapterBars: chapterBars,
                    chapterColor: chapterColor,
                    jelly: jelly,
                  );
                  return Stack(
                    children: [
                      barBehind,
                      ObxO(
                        rx: MiniPlayerController.inst.seekValue,
                        builder: (context, seekNull) => ObxO(
                          rx: Player.inst.nowPlayingPosition,
                          builder: (context, nowPlayingPosition) {
                            final position = seekNull ?? nowPlayingPosition;
                            final durInMs = _currentDurationInMSR;
                            final span = Player.inst.getProgressSpan(durInMs);
                            final percentage = span.fractionOf(position);
                            return _NamidaWaveBars(
                              heightPercentage: _animation.value,
                              barColor: barColorFront,
                              barRadius: barRadius,
                              waveList: downscaled,
                              barsLayout: barsLayout,
                              barMinHeight: widget.barsMinHeight,
                              barMaxHeight: widget.barsMaxHeight,
                              playedPercentage: percentage,
                              playedColors: playedColors,
                              chapterColor: chapterColor,
                              jelly: jelly,
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}

class _NamidaWaveBars extends StatelessWidget {
  final List<double> waveList;
  final WaveformBarsLayout barsLayout;
  final double barMinHeight;
  final double barMaxHeight;
  final Color barColor;
  final Radius barRadius;
  final double heightPercentage;
  final double? playedPercentage;
  final List<Color>? playedColors;
  final List<bool>? chapterBars;
  final Color chapterColor;
  final _WaveformJelly? jelly;

  const _NamidaWaveBars({
    required this.waveList,
    required this.barsLayout,
    required this.barMinHeight,
    required this.barMaxHeight,
    required this.barColor,
    required this.barRadius,
    required this.heightPercentage,
    this.playedPercentage,
    this.playedColors,
    this.chapterBars,
    required this.chapterColor,
    required this.jelly,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      isComplex: false,
      willChange: true,
      painter: _NamidaWaveBarsPainter(
        waveList: waveList,
        barsLayout: barsLayout,
        barMinHeight: barMinHeight,
        barMaxHeight: barMaxHeight,
        barColor: barColor,
        barRadius: barRadius,
        heightPercentage: heightPercentage,
        playedPercentage: playedPercentage,
        playedColors: playedColors,
        chapterBars: chapterBars,
        chapterColor: chapterColor,
        jelly: jelly,
      ),
    );
  }
}

/// painted instead of a `Row` of `SizedBox`es: the bars are rebuilt on every animation
/// frame, and building/laying out ~2x80 widgets per frame costs far more than one repaint.
///
/// by claude
class _NamidaWaveBarsPainter extends CustomPainter {
  final List<double> waveList;
  final WaveformBarsLayout barsLayout;
  final double barMinHeight;
  final double barMaxHeight;
  final Color barColor;
  final Radius barRadius;
  final double heightPercentage;
  final double? playedPercentage;
  final List<Color>? playedColors;
  final List<bool>? chapterBars;
  final Color chapterColor;
  final _WaveformJelly? jelly;

  _NamidaWaveBarsPainter({
    required this.waveList,
    required this.barsLayout,
    required this.barMinHeight,
    required this.barMaxHeight,
    required this.barColor,
    required this.barRadius,
    required this.heightPercentage,
    required this.playedPercentage,
    required this.playedColors,
    required this.chapterBars,
    required this.chapterColor,
    required this.jelly,
  }) : super(repaint: jelly);

  // -- true only on impeller
  static final _isImpeller = ui.ImageFilter.isShaderFilterSupported;

  @override
  void paint(Canvas canvas, Size size) {
    final count = barsLayout.barsCount;
    final barWidth = barsLayout.barWidth;
    if (count == 0 || !barWidth.isFinite) return;

    final centerY = size.height / 2;
    final paint = Paint()
      ..color = barColor
      ..isAntiAlias = true;

    final playedPercentage = this.playedPercentage;
    double maxLeft = size.width;
    if (playedPercentage != null) {
      final playedWidth = size.width * playedPercentage;
      if (playedWidth <= 0) return;
      maxLeft = playedWidth;
      canvas.clipRect(Rect.fromLTWH(0, 0, playedWidth, size.height));
      final playedColors = this.playedColors;
      if (playedColors != null && playedColors.length >= 2) {
        // -- the paint color alpha modulates the shader, the gradient colors already carry the alpha.
        paint.color = const Color(0xFFFFFFFF);
        paint.shader = ui.Gradient.linear(Offset.zero, Offset(playedWidth, 0), playedColors);
      }
    }

    final halfBarWidth = barWidth / 2;
    var jellyStretch = jelly?.activeStretch();
    if (jellyStretch != null && jellyStretch.length != waveList.length) jellyStretch = null;
    if (jellyStretch != null) maxLeft += halfBarWidth * _WaveformJelly.maxExtraWidth; // -- squashed bars widen past the played edge
    // -- one draw for all bars, impeller gives each drawRRect its own render pass
    // -- skia merges same-paint drawRRects into one draw, a many-contour path is heavier there
    final barsPath = _isImpeller ? Path() : null;
    final chapterBars = this.chapterBars;
    final chapterPaint = chapterBars == null ? paint : (Paint()..color = chapterColor);
    final chaptersPath = chapterBars != null && _isImpeller ? Path() : null;
    for (int i = 0; i < count; i++) {
      final left = barsLayout.leftAt(i);
      if (left > maxLeft) break;
      final sourceIndex = barsLayout.sourceIndexAt(i);
      var barHeight = (heightPercentage * waveList[sourceIndex]).clampDouble(barMinHeight, barMaxHeight);
      var barLeft = left;
      var barRight = left + barWidth;
      if (jellyStretch != null) {
        final heightFactor = _WaveformJelly.heightFactorOf(jellyStretch[sourceIndex]);
        final halfWidth = halfBarWidth / math.sqrt(heightFactor);
        final barCenterX = left + halfBarWidth;
        barHeight = (barHeight * heightFactor).clampDouble(barMinHeight, size.height);
        barLeft = barCenterX - halfWidth;
        barRight = barCenterX + halfWidth;
      }
      final halfHeight = barHeight / 2;
      final barRRect = RRect.fromLTRBR(barLeft, centerY - halfHeight, barRight, centerY + halfHeight, barRadius);
      final isChapterBar = chapterBars != null && chapterBars[i];
      final path = isChapterBar ? chaptersPath : barsPath;
      if (path != null) {
        path.addRRect(barRRect);
      } else {
        canvas.drawRRect(barRRect, isChapterBar ? chapterPaint : paint);
      }
    }
    if (barsPath != null) canvas.drawPath(barsPath, paint);
    if (chaptersPath != null) canvas.drawPath(chaptersPath, chapterPaint);
  }

  @override
  bool shouldRepaint(_NamidaWaveBarsPainter oldDelegate) {
    return heightPercentage != oldDelegate.heightPercentage ||
        barColor != oldDelegate.barColor ||
        !identical(barsLayout, oldDelegate.barsLayout) ||
        barMinHeight != oldDelegate.barMinHeight ||
        barMaxHeight != oldDelegate.barMaxHeight ||
        barRadius != oldDelegate.barRadius ||
        playedPercentage != oldDelegate.playedPercentage ||
        !identical(playedColors, oldDelegate.playedColors) ||
        !identical(waveList, oldDelegate.waveList) ||
        !identical(chapterBars, oldDelegate.chapterBars) ||
        chapterColor != oldDelegate.chapterColor ||
        !identical(jelly, oldDelegate.jelly);
  }
}

// by claude
/// bar edges snap to device pixels, otherwise thin bars at a fractional pitch render with uneven widths.
/// [barsCount] can differ a bit from [sourceCount], so that all gaps are equal too.
class WaveformBarsLayout {
  final int sourceCount;
  final int barsCount;
  final double barWidth;
  final double _firstLeftPx;
  final double _pitchPx;
  final double _pixelRatio;

  const WaveformBarsLayout._({
    required this.sourceCount,
    required this.barsCount,
    required this.barWidth,
    required this._firstLeftPx,
    required this._pitchPx,
    required this._pixelRatio,
  });

  static const _kMaxCountChange = 0.1;

  factory WaveformBarsLayout(double width, int sourceCount, double pixelRatio) {
    final widthPx = width * pixelRatio;
    return _withEqualGaps(widthPx, sourceCount, pixelRatio) ?? _withExactCount(widthPx, sourceCount, pixelRatio);
  }

  static WaveformBarsLayout? _withEqualGaps(double widthPx, int sourceCount, double pixelRatio) {
    final pitchPx = (widthPx / sourceCount).roundToDouble();
    if (pitchPx < 2.0 || !pitchPx.isFinite) return null;
    final barWidthPx = (pitchPx * WaveformComponent.barWidthFraction).roundToDouble();
    final gapPx = pitchPx - barWidthPx;
    final barsCount = (widthPx + gapPx) ~/ pitchPx;
    final countChange = (barsCount - sourceCount).abs();
    if (countChange > sourceCount * _kMaxCountChange) return null;
    final allBarsWidthPx = barsCount * pitchPx - gapPx;
    final firstLeftPx = ((widthPx - allBarsWidthPx) / 2).roundToDouble();
    return WaveformBarsLayout._(
      sourceCount: sourceCount,
      barsCount: barsCount,
      barWidth: barWidthPx / pixelRatio,
      firstLeftPx: firstLeftPx,
      pitchPx: pitchPx,
      pixelRatio: pixelRatio,
    );
  }

  static WaveformBarsLayout _withExactCount(double widthPx, int sourceCount, double pixelRatio) {
    final exactBarWidthPx = widthPx / sourceCount * WaveformComponent.barWidthFraction;
    final barWidthPx = exactBarWidthPx.roundToDouble().withMinimum(1.0);
    // -- matches `MainAxisAlignment.spaceEvenly`: equal gaps before, between & after the bars.
    final gapPx = (widthPx - exactBarWidthPx * sourceCount) / (sourceCount + 1);
    return WaveformBarsLayout._(
      sourceCount: sourceCount,
      barsCount: sourceCount,
      barWidth: barWidthPx / pixelRatio,
      firstLeftPx: gapPx + (exactBarWidthPx - barWidthPx) / 2,
      pitchPx: exactBarWidthPx + gapPx,
      pixelRatio: pixelRatio,
    );
  }

  double leftAt(int index) => (_firstLeftPx + index * _pitchPx).roundToDouble() / _pixelRatio;

  int sourceIndexAt(int index) => (index + 0.5) * sourceCount ~/ barsCount;

  /// null when there are no chapters.
  List<bool>? getChapterBars(List<int> chapterStartsMS, int durationMS) {
    if (chapterStartsMS.isEmpty) return null;
    final chapterBars = List<bool>.filled(barsCount, false);
    for (final startMS in chapterStartsMS) {
      final barIndex = startMS * barsCount ~/ durationMS;
      chapterBars[barIndex] = true;
    }
    return chapterBars;
  }
}

// by claude
/// the bars act like a strip of jelly: holding on the waveform presses a dent in, and a seek pokes it so the wobble rolls along the row.
class _WaveformJelly extends ChangeNotifier {
  static const _kStiffness = 350.0;
  static const _kSpread = 1000.0;
  static const _kDampingRatio = 0.4;
  static const _kPokeStrength = 2.0;
  static const _kPokeWidthInBars = 1.6;
  static const _kPressDepth = 0.3;
  static const _kPressWidthInBars = 1.8;
  static const _kHoldInSeconds = 0.06;
  static const _kHoldOutSeconds = 0.02;
  static const _kStepSeconds = 1 / 240;
  static const _kMaxFrameSeconds = 0.05;
  static const _kRestThreshold = 0.001;
  static const _kMinHeightFactor = 0.35;
  static const _kMaxHeightFactor = 2.2;
  static final _kDamping = 2 * _kDampingRatio * math.sqrt(_kStiffness);

  static final maxExtraWidth = 1.0 / math.sqrt(_kMinHeightFactor) - 1.0;

  static double heightFactorOf(double stretch) => (1.0 + stretch).clampDouble(_kMinHeightFactor, _kMaxHeightFactor);

  late final Ticker _ticker;
  Duration _lastElapsed = Duration.zero;

  var _stretch = Float32List(0);
  var _velocity = Float32List(0);
  var _pressForce = Float32List(0);
  bool _isPressing = false;
  bool _isHolding = false;
  double _hold = 0.0;
  double _fingerIndex = 0.0;

  _WaveformJelly({required TickerProvider vsync}) {
    _ticker = vsync.createTicker(_onTick);
  }

  void attach() {
    WaveformComponent._activeJellies.add(this);
    MiniPlayerController.inst.seekValue.addListener(_onSeekValueChanged);
  }

  @override
  void dispose() {
    WaveformComponent._activeJellies.remove(this);
    MiniPlayerController.inst.seekValue.removeListener(_onSeekValueChanged);
    _ticker.dispose();
    super.dispose();
  }

  /// null while the strip is at rest.
  Float32List? activeStretch() => _ticker.isActive ? _stretch : null;

  void _onSeekValueChanged() {
    final seekMS = MiniPlayerController.inst.seekValue.value;
    _isHolding = seekMS != null;
    if (seekMS != null) _fingerIndex = _toBarIndex(seekMS);
    if (_isHolding) _startTicking();
  }

  void pokeAt(int positionMS, double strength) {
    final barsCount = _ensureBars();
    if (barsCount == 0) return;
    final center = _toBarIndex(positionMS);
    final kick = _kPokeStrength * strength;
    final velocity = _velocity;
    for (int i = 0; i < barsCount; i++) {
      final u = (i - center) / _kPokeWidthInBars;
      velocity[i] -= kick * math.exp(-u * u);
    }
    _startTicking();
  }

  void _startTicking() {
    if (_ticker.isActive) return;
    _lastElapsed = Duration.zero;
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final frameMicroseconds = (elapsed - _lastElapsed).inMicroseconds;
    _lastElapsed = elapsed;
    final frameSeconds = (frameMicroseconds / Duration.microsecondsPerSecond).withMaximum(_kMaxFrameSeconds);
    if (_ensureBars() == 0) {
      _ticker.stop();
      return;
    }
    _updateHold(frameSeconds);
    _updatePressForce();
    var remainingSeconds = frameSeconds;
    while (remainingSeconds > 0) {
      final stepSeconds = remainingSeconds.withMaximum(_kStepSeconds);
      _step(stepSeconds);
      remainingSeconds -= stepSeconds;
    }
    if (_isAtRest()) {
      _stretch.fillRange(0, _stretch.length, 0.0);
      _velocity.fillRange(0, _velocity.length, 0.0);
      _ticker.stop();
    }
    notifyListeners();
  }

  void _updateHold(double frameSeconds) {
    final target = _isHolding ? 1.0 : 0.0;
    final smoothingSeconds = _isHolding ? _kHoldInSeconds : _kHoldOutSeconds;
    final progress = 1.0 - math.exp(-frameSeconds / smoothingSeconds);
    _hold += (target - _hold) * progress;
  }

  void _updatePressForce() {
    _isPressing = _hold > _kRestThreshold;
    if (!_isPressing) return;
    final pressForce = _pressForce;
    final strength = -_kStiffness * _kPressDepth * _hold;
    for (int i = 0; i < pressForce.length; i++) {
      final u = (i - _fingerIndex) / _kPressWidthInBars;
      final u2 = u * u;
      pressForce[i] = strength * (1.0 - u2) * math.exp(-u2 / 2);
    }
  }

  void _step(double h) {
    final stretch = _stretch;
    final velocity = _velocity;
    final pressForce = _pressForce;
    final isPressing = _isPressing;
    final lastIndex = stretch.length - 1;
    for (int i = 0; i <= lastIndex; i++) {
      final current = stretch[i];
      final left = i == 0 ? current : stretch[i - 1];
      final right = i == lastIndex ? current : stretch[i + 1];
      final neighboursPull = left - 2 * current + right;
      var acceleration = -_kStiffness * current + _kSpread * neighboursPull - _kDamping * velocity[i];
      if (isPressing) acceleration += pressForce[i];
      velocity[i] += acceleration * h;
    }
    for (int i = 0; i <= lastIndex; i++) {
      stretch[i] += velocity[i] * h;
    }
  }

  bool _isAtRest() {
    if (_isHolding || _isPressing) return false;
    final stretch = _stretch;
    final velocity = _velocity;
    for (int i = 0; i < stretch.length; i++) {
      if (stretch[i].abs() > _kRestThreshold || velocity[i].abs() > _kRestThreshold) return false;
    }
    return true;
  }

  int _ensureBars() {
    final barsCount = WaveformController.inst.currentWaveformUIRx.value.length;
    if (_stretch.length != barsCount) {
      _stretch = Float32List(barsCount);
      _velocity = Float32List(barsCount);
      _pressForce = Float32List(barsCount);
    }
    return barsCount;
  }

  static double _toBarIndex(int positionMS) {
    final barsCount = WaveformController.inst.currentWaveformUIRx.value.length;
    return _toFraction(positionMS) * barsCount - 0.5;
  }

  static double _toFraction(int positionMS) {
    final durationMS = _currentDurationInMS();
    final span = Player.inst.getProgressSpan(durationMS);
    return span.fractionOf(positionMS);
  }

  static int _currentDurationInMS() {
    final totalDur = Player.inst.currentItemDuration.value;
    if (totalDur != null) return totalDur.inMilliseconds;
    final current = Player.inst.currentItem.value;
    if (current is Selectable) return current.track.durationMS;
    return 0;
  }
}
