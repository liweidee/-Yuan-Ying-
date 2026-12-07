class PictureAdjust {
  const PictureAdjust({
    this.brightness = 0,
    this.contrast = 0,
    this.saturation = 0,
    this.hue = 0,
    this.gamma = 0,
  });

  static const int minValue = -100;
  static const int maxValue = 100;
  static const PictureAdjust none = PictureAdjust();

  final int brightness;
  final int contrast;
  final int saturation;
  final int hue;
  final int gamma;

  bool get isNeutral =>
      brightness == 0 &&
      contrast == 0 &&
      saturation == 0 &&
      hue == 0 &&
      gamma == 0;

  PictureAdjust copyWith({
    int? brightness,
    int? contrast,
    int? saturation,
    int? hue,
    int? gamma,
  }) {
    return PictureAdjust(
      brightness: (brightness ?? this.brightness).clamp(minValue, maxValue),
      contrast: (contrast ?? this.contrast).clamp(minValue, maxValue),
      saturation: (saturation ?? this.saturation).clamp(minValue, maxValue),
      hue: (hue ?? this.hue).clamp(minValue, maxValue),
      gamma: (gamma ?? this.gamma).clamp(minValue, maxValue),
    );
  }

  Map<String, int> toJson() => {
    'brightness': brightness,
    'contrast': contrast,
    'saturation': saturation,
    'hue': hue,
    'gamma': gamma,
  };

  List<(String, int)> get mediaKitProperties => [
    ('brightness', brightness),
    ('contrast', contrast),
    ('saturation', saturation),
    ('hue', hue),
    ('gamma', gamma),
  ];

  /// FVP/MDK 当前公开的 VideoEffect 不包含伽马。
  List<(String, double)> get fvpEffects => [
    ('brightness', brightness / 100),
    ('contrast', contrast / 100),
    ('saturation', saturation / 100),
    ('hue', hue / 100),
  ];

  factory PictureAdjust.fromJson(Object? raw) {
    if (raw is! Map) return none;
    final json = Map<String, dynamic>.from(raw);
    int read(String key) {
      final value = json[key];
      if (value is num) {
        return value.toInt().clamp(minValue, maxValue);
      }
      return 0;
    }

    return PictureAdjust(
      brightness: read('brightness'),
      contrast: read('contrast'),
      saturation: read('saturation'),
      hue: read('hue'),
      gamma: read('gamma'),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is PictureAdjust &&
        other.brightness == brightness &&
        other.contrast == contrast &&
        other.saturation == saturation &&
        other.hue == hue &&
        other.gamma == gamma;
  }

  @override
  int get hashCode => Object.hash(brightness, contrast, saturation, hue, gamma);
}
