import 'package:flutter/material.dart';

import 'package:namida/core/enums.dart';
import 'package:namida/core/extensions.dart';

class LyricsColor {
  final Color? color;

  static const auto = LyricsColor._();
  static const artwork = LyricsColor._(artwork: true);
  final bool followsArtwork;

  const LyricsColor._({bool artwork = false}) : color = null, followsArtwork = artwork;
  const LyricsColor.fixed(Color this.color) : followsArtwork = false;

  static LyricsColor fromJson(dynamic json) => switch (json) {
    'artwork' => artwork,
    int value => LyricsColor.fixed(Color(value)),
    _ => auto,
  };

  Object? toJson() => followsArtwork ? 'artwork' : color?.intValue;
}

class LyricsStyle {
  static const minScale = 0.5;
  static const maxScale = 2.0;

  final double? scale;
  final int? weight;
  final double? spacing;
  final TextAlign? align;
  final bool shadow;
  final bool outline;
  final LyricsColor active;
  final LyricsColor inactive;

  const LyricsStyle({
    this.scale,
    this.weight,
    this.spacing,
    this.align,
    this.shadow = false,
    this.outline = false,
    this.active = LyricsColor.auto,
    this.inactive = LyricsColor.auto,
  });

  bool get hasText => scale != null || weight != null || spacing != null || align != null || shadow || outline;
  bool get allowAccentTint => active == LyricsColor.auto;
  bool get hasColors => active != LyricsColor.auto || inactive != LyricsColor.auto;

  LyricsStyle resetText() => LyricsStyle(active: active, inactive: inactive);

  LyricsStyle copyWith({
    LyricsStyle? defaults,
    double? scale,
    int? weight,
    double? spacing,
    TextAlign? align,
    bool? shadow,
    bool? outline,
    LyricsColor? active,
    LyricsColor? inactive,
  }) {
    // An untouched override may match today's default but differ after a resize or theme change.
    T? override<T>(T? current, T? value, T? fallback) {
      if (value == null) return current;
      return value == fallback ? null : value;
    }

    return LyricsStyle(
      scale: override(this.scale, scale, defaults?.scale),
      weight: override(this.weight, weight, defaults?.weight),
      spacing: override(this.spacing, spacing, defaults?.spacing),
      align: override(this.align, align, defaults?.align),
      shadow: shadow ?? this.shadow,
      outline: outline ?? this.outline,
      active: active ?? this.active,
      inactive: inactive ?? this.inactive,
    );
  }

  factory LyricsStyle.fromJson(Map<String, dynamic> json) {
    final scale = json['scale'];
    final weight = json['weight'];
    final spacing = json['spacing'];
    final align = json['align'];
    return LyricsStyle(
      scale: scale is num && scale.isFinite ? scale.toDouble().clampDouble(minScale, maxScale) : null,
      weight: weight is int ? weight.clamp(100, 900) : null,
      spacing: spacing is num && spacing.isFinite ? spacing.toDouble().clampDouble(1.0, 2.0) : null,
      align: align is String ? const [TextAlign.left, TextAlign.center, TextAlign.right].getEnum(align) : null,
      shadow: json['shadow'] == true,
      outline: json['outline'] == true,
      active: LyricsColor.fromJson(json['activeColor']),
      inactive: LyricsColor.fromJson(json['inactiveColor']),
    );
  }

  Map<String, dynamic> toJson() => {
    'scale': ?scale,
    'weight': ?weight,
    'spacing': ?spacing,
    'align': ?align?.name,
    if (shadow) 'shadow': true,
    if (outline) 'outline': true,
    'activeColor': ?active.toJson(),
    'inactiveColor': ?inactive.toJson(),
  };
}

class MiniLyricsSettings {
  final LyricsStyle style;
  final MiniLyricsLayout layout;
  final bool hideControls;
  final LyricsColor background;
  final double opacity;
  final double radius;
  final bool border;
  final List<LyricsEffect>? effects;

  static const defaults = MiniLyricsSettings();
  static Color foreground(bool isDark) => isDark ? const Color(0xFFDDDDDD) : const Color(0xFF16161A);

  const MiniLyricsSettings({
    this.style = const LyricsStyle(),
    this.layout = MiniLyricsLayout.current,
    this.hideControls = false,
    this.background = LyricsColor.auto,
    this.opacity = 0.94,
    this.radius = 14.0,
    this.border = true,
    this.effects,
  });

  bool get hasLayout => layout != defaults.layout || hideControls;
  bool get hasBackground => background != defaults.background || opacity != defaults.opacity || radius != defaults.radius || border != defaults.border;

  MiniLyricsSettings copyWith({
    LyricsStyle? style,
    MiniLyricsLayout? layout,
    bool? hideControls,
    LyricsColor? background,
    double? opacity,
    double? radius,
    bool? border,
    List<LyricsEffect>? effects,
    bool inheritEffects = false,
  }) => MiniLyricsSettings(
    style: style ?? this.style,
    layout: layout ?? this.layout,
    hideControls: hideControls ?? this.hideControls,
    background: background ?? this.background,
    opacity: opacity ?? this.opacity,
    radius: radius ?? this.radius,
    border: border ?? this.border,
    effects: inheritEffects
        ? null
        : effects == null
        ? this.effects
        : List.unmodifiable(effects),
  );

  factory MiniLyricsSettings.fromJson(Map<String, dynamic> json) {
    final layout = json['layout'];
    final opacity = json['opacity'];
    final radius = json['radius'];
    final effects = json['effects'];
    return MiniLyricsSettings(
      style: LyricsStyle.fromJson(json),
      layout: layout is String ? MiniLyricsLayout.values.getEnum(layout) ?? defaults.layout : defaults.layout,
      hideControls: json['hideControls'] == true,
      background: LyricsColor.fromJson(json['background']),
      opacity: opacity is num && opacity.isFinite ? opacity.toDouble().clampDouble(0.0, 1.0) : defaults.opacity,
      radius: radius is num && radius.isFinite ? radius.toDouble().clampDouble(0.0, 48.0) : defaults.radius,
      border: json['border'] != false,
      effects: effects is List ? List.unmodifiable(LyricsEffect.karaokeEffects.where((e) => effects.contains(e.name))) : null,
    );
  }

  Map<String, dynamic> toJson() => {
    ...style.toJson(),
    if (layout != defaults.layout) 'layout': layout.name,
    if (hideControls) 'hideControls': true,
    'background': ?background.toJson(),
    if (opacity != defaults.opacity) 'opacity': opacity,
    if (radius != defaults.radius) 'radius': radius,
    if (!border) 'border': false,
    if (effects != null) 'effects': effects!.map((e) => e.name).toFixedList(),
  };
}
