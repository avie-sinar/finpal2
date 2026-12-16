import 'dart:ui';

/// A named starting colour. The full light and dark colour schemes are
/// derived from [seed] with Material 3 tonal palettes.
class ThemePreset {
  const ThemePreset({
    required this.id,
    required this.name,
    required this.seed,
  });

  final String id;
  final String name;
  final Color seed;
}

const List<ThemePreset> themePresets = [
  ThemePreset(id: 'ocean', name: 'Ocean', seed: Color(0xFF0B6E99)),
  ThemePreset(id: 'forest', name: 'Forest', seed: Color(0xFF2E7D4F)),
  ThemePreset(id: 'slate', name: 'Slate', seed: Color(0xFF455A64)),
  ThemePreset(id: 'sunset', name: 'Sunset', seed: Color(0xFFE4572E)),
  ThemePreset(id: 'mono', name: 'Mono', seed: Color(0xFF424242)),
  ThemePreset(id: 'rose', name: 'Rose', seed: Color(0xFFC2185B)),
];

/// Returns the preset with [id], or the first preset if it does not exist.
ThemePreset presetById(String id) {
  for (final preset in themePresets) {
    if (preset.id == id) return preset;
  }
  return themePresets.first;
}
