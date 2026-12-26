enum ThemeModeSetting { light, dark, system }

enum SurfaceStyle { flat, tinted, elevated }

enum RadiusScale {
  sharp(6),
  medium(12),
  round(20);

  const RadiusScale(this.px);
  final double px;
}

enum DensitySetting { compact, comfortable }

enum NavLabelStyle { always, selectedOnly, hidden }

/// Where short messages ("Transaction deleted", "Undo") appear.
enum MessagePosition { top, bottom }

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final value in values) {
    if (value.name == name) return value;
  }
  return fallback;
}

/// Everything the user can change about how the app looks. Immutable and
/// JSON-serialisable; unknown or missing values fall back to defaults so an
/// older or newer saved value can never break startup.
class AppearanceSettings {
  const AppearanceSettings({
    this.mode = ThemeModeSetting.system,
    this.presetId = 'ocean',
    this.customSeedValue,
    this.darkPresetId,
    this.customDarkSeedValue,
    this.incomeColorValue,
    this.expenseColorValue,
    this.transferColorValue,
    this.warningColorValue,
    this.surfaceStyle = SurfaceStyle.tinted,
    this.radius = RadiusScale.medium,
    this.density = DensitySetting.comfortable,
    this.textScale = 1.0,
    this.navLabels = NavLabelStyle.always,
    this.messagePosition = MessagePosition.bottom,
  });

  factory AppearanceSettings.fromJson(Map<String, Object?> json) {
    int? colorOrNull(String key) {
      final value = json[key];
      return value is int ? value : null;
    }

    final rawScale = json['textScale'];
    final scale = rawScale is num ? rawScale.toDouble() : 1.0;
    final presetId = json['presetId'];
    return AppearanceSettings(
      mode: _enumByName(
        ThemeModeSetting.values,
        json['mode'],
        ThemeModeSetting.system,
      ),
      presetId: presetId is String ? presetId : 'ocean',
      customSeedValue: colorOrNull('customSeedValue'),
      darkPresetId: json['darkPresetId'] is String
          ? json['darkPresetId']! as String
          : null,
      customDarkSeedValue: colorOrNull('customDarkSeedValue'),
      incomeColorValue: colorOrNull('incomeColorValue'),
      expenseColorValue: colorOrNull('expenseColorValue'),
      transferColorValue: colorOrNull('transferColorValue'),
      warningColorValue: colorOrNull('warningColorValue'),
      surfaceStyle: _enumByName(
        SurfaceStyle.values,
        json['surfaceStyle'],
        SurfaceStyle.tinted,
      ),
      radius: _enumByName(
        RadiusScale.values,
        json['radius'],
        RadiusScale.medium,
      ),
      density: _enumByName(
        DensitySetting.values,
        json['density'],
        DensitySetting.comfortable,
      ),
      textScale: scale.clamp(minTextScale, maxTextScale).toDouble(),
      navLabels: _enumByName(
        NavLabelStyle.values,
        json['navLabels'],
        NavLabelStyle.always,
      ),
      messagePosition: _enumByName(
        MessagePosition.values,
        json['messagePosition'],
        MessagePosition.bottom,
      ),
    );
  }

  static const double minTextScale = 0.85;
  static const double maxTextScale = 1.3;

  final ThemeModeSetting mode;
  final String presetId;

  /// ARGB value of a user-chosen seed colour; overrides the preset when set.
  final int? customSeedValue;

  /// A separate colour theme for dark mode. When [darkPresetId] is null, dark
  /// mode uses the same colour as light mode.
  final String? darkPresetId;

  /// ARGB value of a user-chosen seed colour for dark mode; overrides
  /// [darkPresetId] when set.
  final int? customDarkSeedValue;

  /// Whether dark mode has its own colour theme.
  bool get hasDarkColour => darkPresetId != null;

  /// Optional overrides for semantic colours (ARGB values).
  final int? incomeColorValue;
  final int? expenseColorValue;
  final int? transferColorValue;
  final int? warningColorValue;

  final SurfaceStyle surfaceStyle;
  final RadiusScale radius;
  final DensitySetting density;
  final double textScale;
  final NavLabelStyle navLabels;
  final MessagePosition messagePosition;

  /// Returns a copy. To clear a nullable colour, use the matching `clear*`
  /// flag, since passing `null` alone means "keep the current value".
  AppearanceSettings copyWith({
    ThemeModeSetting? mode,
    String? presetId,
    int? customSeedValue,
    bool clearCustomSeed = false,
    String? darkPresetId,
    bool clearDarkColour = false,
    int? customDarkSeedValue,
    bool clearCustomDarkSeed = false,
    int? incomeColorValue,
    int? expenseColorValue,
    int? transferColorValue,
    int? warningColorValue,
    bool clearSemanticColors = false,
    SurfaceStyle? surfaceStyle,
    RadiusScale? radius,
    DensitySetting? density,
    double? textScale,
    NavLabelStyle? navLabels,
    MessagePosition? messagePosition,
  }) {
    return AppearanceSettings(
      mode: mode ?? this.mode,
      presetId: presetId ?? this.presetId,
      customSeedValue: clearCustomSeed
          ? null
          : (customSeedValue ?? this.customSeedValue),
      darkPresetId: clearDarkColour
          ? null
          : (darkPresetId ?? this.darkPresetId),
      customDarkSeedValue: (clearDarkColour || clearCustomDarkSeed)
          ? null
          : (customDarkSeedValue ?? this.customDarkSeedValue),
      incomeColorValue: clearSemanticColors
          ? null
          : (incomeColorValue ?? this.incomeColorValue),
      expenseColorValue: clearSemanticColors
          ? null
          : (expenseColorValue ?? this.expenseColorValue),
      transferColorValue: clearSemanticColors
          ? null
          : (transferColorValue ?? this.transferColorValue),
      warningColorValue: clearSemanticColors
          ? null
          : (warningColorValue ?? this.warningColorValue),
      surfaceStyle: surfaceStyle ?? this.surfaceStyle,
      radius: radius ?? this.radius,
      density: density ?? this.density,
      textScale: (textScale ?? this.textScale)
          .clamp(minTextScale, maxTextScale)
          .toDouble(),
      navLabels: navLabels ?? this.navLabels,
      messagePosition: messagePosition ?? this.messagePosition,
    );
  }

  Map<String, Object?> toJson() => {
    'mode': mode.name,
    'presetId': presetId,
    'customSeedValue': customSeedValue,
    'darkPresetId': darkPresetId,
    'customDarkSeedValue': customDarkSeedValue,
    'incomeColorValue': incomeColorValue,
    'expenseColorValue': expenseColorValue,
    'transferColorValue': transferColorValue,
    'warningColorValue': warningColorValue,
    'surfaceStyle': surfaceStyle.name,
    'radius': radius.name,
    'density': density.name,
    'textScale': textScale,
    'navLabels': navLabels.name,
    'messagePosition': messagePosition.name,
  };

  @override
  bool operator ==(Object other) =>
      other is AppearanceSettings &&
      other.mode == mode &&
      other.presetId == presetId &&
      other.customSeedValue == customSeedValue &&
      other.darkPresetId == darkPresetId &&
      other.customDarkSeedValue == customDarkSeedValue &&
      other.incomeColorValue == incomeColorValue &&
      other.expenseColorValue == expenseColorValue &&
      other.transferColorValue == transferColorValue &&
      other.warningColorValue == warningColorValue &&
      other.surfaceStyle == surfaceStyle &&
      other.radius == radius &&
      other.density == density &&
      other.textScale == textScale &&
      other.navLabels == navLabels &&
      other.messagePosition == messagePosition;

  @override
  int get hashCode => Object.hash(
    mode,
    presetId,
    customSeedValue,
    darkPresetId,
    customDarkSeedValue,
    incomeColorValue,
    expenseColorValue,
    transferColorValue,
    warningColorValue,
    surfaceStyle,
    radius,
    density,
    textScale,
    navLabels,
    messagePosition,
  );
}
