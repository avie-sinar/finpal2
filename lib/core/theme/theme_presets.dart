import 'dart:ui';

/// A named starting colour. The full light and dark colour schemes are
/// derived from [seed] with Material 3 tonal palettes.
class ThemePreset {
  const ThemePreset({required this.id, required this.name, required this.seed});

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
  ThemePreset(id: 'indigo', name: 'Indigo', seed: Color(0xFF3F51B5)),
  ThemePreset(id: 'sky', name: 'Sky', seed: Color(0xFF0288D1)),
  ThemePreset(id: 'teal', name: 'Teal', seed: Color(0xFF00796B)),
  ThemePreset(id: 'mint', name: 'Mint', seed: Color(0xFF2E9E83)),
  ThemePreset(id: 'olive', name: 'Olive', seed: Color(0xFF689F38)),
  ThemePreset(id: 'amber', name: 'Amber', seed: Color(0xFFB26A00)),
  ThemePreset(id: 'crimson', name: 'Crimson', seed: Color(0xFFB71C1C)),
  ThemePreset(id: 'coffee', name: 'Coffee', seed: Color(0xFF6D4C41)),
  ThemePreset(id: 'purple', name: 'Purple', seed: Color(0xFF7B1FA2)),
  ThemePreset(id: 'lavender', name: 'Lavender', seed: Color(0xFF7E57C2)),
];

/// Returns the preset with [id], or the first preset if it does not exist.
ThemePreset presetById(String id) {
  for (final preset in themePresets) {
    if (preset.id == id) return preset;
  }
  return themePresets.first;
}
