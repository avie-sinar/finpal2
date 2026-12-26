import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/theme/contrast.dart';
import 'package:finance_planner/core/theme/theme_presets.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
import 'package:finance_planner/core/widgets/colour_picker.dart';
import 'package:finance_planner/core/widgets/feedback.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:finance_planner/core/widgets/money_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user change appearance and preview it before applying.
class AppearanceScreen extends ConsumerStatefulWidget {
  const AppearanceScreen({super.key});

  @override
  ConsumerState<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends ConsumerState<AppearanceScreen> {
  late AppearanceSettings _draft;
  late final TextEditingController _hexController;
  String? _hexError;

  /// Which mode's colour theme the Colour theme card is editing; only
  /// meaningful while dark mode has its own colour.
  bool _editingDark = false;

  bool get _dark => _editingDark && _draft.hasDarkColour;
  String get _presetId => _dark ? _draft.darkPresetId! : _draft.presetId;
  int? get _customSeed =>
      _dark ? _draft.customDarkSeedValue : _draft.customSeedValue;
  String get _hexText => _customSeed == null ? '' : toHexColor(_customSeed!);

  AppearanceSettings _withPreset(String id) => _dark
      ? _draft.copyWith(darkPresetId: id, clearCustomDarkSeed: true)
      : _draft.copyWith(presetId: id, clearCustomSeed: true);

  AppearanceSettings _withCustom(int value) => _dark
      ? _draft.copyWith(customDarkSeedValue: value)
      : _draft.copyWith(customSeedValue: value);

  AppearanceSettings _withoutCustom() => _dark
      ? _draft.copyWith(clearCustomDarkSeed: true)
      : _draft.copyWith(clearCustomSeed: true);

  void _setSeparateDark(bool on) {
    setState(() {
      _hexError = null;
      _editingDark = on;
      _draft = on
          ? _draft.copyWith(
              darkPresetId: _draft.presetId,
              customDarkSeedValue: _draft.customSeedValue,
            )
          : _draft.copyWith(clearDarkColour: true);
      _hexController.text = _hexText;
    });
  }

  void _editMode({required bool dark}) {
    setState(() {
      _hexError = null;
      _editingDark = dark;
      _hexController.text = _hexText;
    });
  }

  @override
  void initState() {
    super.initState();
    _draft = ref.read(appearanceProvider);
    _hexController = TextEditingController(
      text: _draft.customSeedValue == null
          ? ''
          : toHexColor(_draft.customSeedValue!),
    );
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  bool get _hasChanges => _draft != ref.read(appearanceProvider);

  void _update(AppearanceSettings next) => setState(() => _draft = next);

  Future<void> _apply() async {
    await ref.read(appearanceProvider.notifier).apply(_draft);
    if (!mounted) return;
    showMessage(context, 'Appearance applied', kind: MessageKind.success);
    setState(() {});
  }

  void _onHexChanged(String value) {
    if (value.trim().isEmpty) {
      setState(() => _hexError = null);
      _update(_withoutCustom());
      return;
    }
    final parsed = parseHexColor(value);
    if (parsed == null) {
      setState(() => _hexError = 'Use a hex colour such as #1B8A5A');
      return;
    }
    setState(() => _hexError = null);
    _update(_withCustom(parsed));
  }

  Future<void> _pickColour() async {
    final current = _customSeed ?? presetById(_presetId).seed.toARGB32();
    final picked = await showColourPicker(
      context,
      initial: current,
      title: _dark ? 'Custom dark accent colour' : 'Custom accent colour',
    );
    if (picked == null || !mounted) return;
    _hexController.text = toHexColor(picked);
    setState(() => _hexError = null);
    _update(_withCustom(picked));
  }

  Brightness _previewBrightness(BuildContext context) {
    // While light and dark have their own colours, preview the one being
    // edited, whatever the mode setting says.
    if (_draft.hasDarkColour) {
      return _editingDark ? Brightness.dark : Brightness.light;
    }
    return switch (_draft.mode) {
      ThemeModeSetting.light => Brightness.light,
      ThemeModeSetting.dark => Brightness.dark,
      ThemeModeSetting.system => MediaQuery.platformBrightnessOf(context),
    };
  }

  @override
  Widget build(BuildContext context) {
    final previewTheme = AppTheme.build(_draft, _previewBrightness(context));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Appearance'),
        actions: [
          TextButton(
            onPressed: () {
              _hexController.clear();
              setState(() {
                _hexError = null;
                _editingDark = false;
                _draft = const AppearanceSettings();
              });
            },
            child: const Text('Reset'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SectionCard(
            icon: Icons.visibility_outlined,
            color: const Color(0xFF3B82F6),
            title: 'Preview',
            subtitle: 'Shows your choices before you apply them',
            child: Theme(data: previewTheme, child: const _Preview()),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.brightness_6_outlined,
            color: const Color(0xFFA855F7),
            title: 'Mode',
            child: _segmented<ThemeModeSetting>(
              segments: const [
                ButtonSegment(
                  value: ThemeModeSetting.light,
                  label: Text('Light'),
                  icon: Icon(Icons.light_mode_outlined),
                ),
                ButtonSegment(
                  value: ThemeModeSetting.dark,
                  label: Text('Dark'),
                  icon: Icon(Icons.dark_mode_outlined),
                ),
                ButtonSegment(
                  value: ThemeModeSetting.system,
                  label: Text('System'),
                  icon: Icon(Icons.brightness_auto_outlined),
                ),
              ],
              selected: _draft.mode,
              onChanged: (v) => _update(_draft.copyWith(mode: v)),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.palette_outlined,
            color: const Color(0xFFEC4899),
            title: 'Colour theme',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Different colour for dark mode'),
                  subtitle: const Text(
                    'Pick one colour theme for light and another for dark',
                  ),
                  value: _draft.hasDarkColour,
                  onChanged: _setSeparateDark,
                ),
                if (_draft.hasDarkColour) ...[
                  const SizedBox(height: 4),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: Text('Light colour'),
                          icon: Icon(Icons.light_mode_outlined),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text('Dark colour'),
                          icon: Icon(Icons.dark_mode_outlined),
                        ),
                      ],
                      selected: {_editingDark},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => _editMode(dark: s.first),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in themePresets)
                      ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: preset.seed),
                        label: Text(preset.name),
                        selected: _customSeed == null && _presetId == preset.id,
                        onSelected: (_) {
                          _hexController.clear();
                          setState(() => _hexError = null);
                          _update(_withPreset(preset.id));
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _hexController,
                  decoration: InputDecoration(
                    labelText: _dark
                        ? 'Custom dark accent colour (optional)'
                        : 'Custom accent colour (optional)',
                    hintText: '#1B8A5A',
                    errorText: _hexError,
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.colorize_outlined),
                      tooltip: 'Pick a colour',
                      onPressed: _pickColour,
                    ),
                  ),
                  onChanged: _onHexChanged,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _pickColour,
                    icon: const Icon(Icons.palette_outlined),
                    label: const Text('Pick a colour'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.layers_outlined,
            color: const Color(0xFF3B82F6),
            title: 'Surfaces',
            child: _segmented<SurfaceStyle>(
              segments: const [
                ButtonSegment(value: SurfaceStyle.flat, label: Text('Flat')),
                ButtonSegment(
                  value: SurfaceStyle.tinted,
                  label: Text('Tinted'),
                ),
                ButtonSegment(
                  value: SurfaceStyle.elevated,
                  label: Text('Elevated'),
                ),
              ],
              selected: _draft.surfaceStyle,
              onChanged: (v) => _update(_draft.copyWith(surfaceStyle: v)),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.rounded_corner,
            color: const Color(0xFFF59E0B),
            title: 'Corners',
            child: _segmented<RadiusScale>(
              segments: const [
                ButtonSegment(value: RadiusScale.sharp, label: Text('Sharp')),
                ButtonSegment(value: RadiusScale.medium, label: Text('Medium')),
                ButtonSegment(value: RadiusScale.round, label: Text('Round')),
              ],
              selected: _draft.radius,
              onChanged: (v) => _update(_draft.copyWith(radius: v)),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.density_medium_outlined,
            color: const Color(0xFF22C55E),
            title: 'Layout density',
            child: _segmented<DensitySetting>(
              segments: const [
                ButtonSegment(
                  value: DensitySetting.comfortable,
                  label: Text('Comfortable'),
                ),
                ButtonSegment(
                  value: DensitySetting.compact,
                  label: Text('Compact'),
                ),
              ],
              selected: _draft.density,
              onChanged: (v) => _update(_draft.copyWith(density: v)),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.label_outline,
            color: const Color(0xFF14B8A6),
            title: 'Navigation labels',
            child: _segmented<NavLabelStyle>(
              segments: const [
                ButtonSegment(
                  value: NavLabelStyle.always,
                  label: Text('Always'),
                ),
                ButtonSegment(
                  value: NavLabelStyle.selectedOnly,
                  label: Text('Selected'),
                ),
                ButtonSegment(
                  value: NavLabelStyle.hidden,
                  label: Text('Hidden'),
                ),
              ],
              selected: _draft.navLabels,
              onChanged: (v) => _update(_draft.copyWith(navLabels: v)),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.notifications_none,
            color: const Color(0xFFEF4444),
            title: 'Message position',
            subtitle: 'Where messages like "Transaction deleted" appear',
            child: _segmented<MessagePosition>(
              segments: const [
                ButtonSegment(value: MessagePosition.top, label: Text('Top')),
                ButtonSegment(
                  value: MessagePosition.bottom,
                  label: Text('Bottom'),
                ),
              ],
              selected: _draft.messagePosition,
              onChanged: (v) => _update(_draft.copyWith(messagePosition: v)),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            icon: Icons.text_fields,
            color: const Color(0xFF64748B),
            title: 'Text size',
            subtitle: '${(_draft.textScale * 100).round()}%',
            child: Slider(
              value: _draft.textScale,
              min: AppearanceSettings.minTextScale,
              max: AppearanceSettings.maxTextScale,
              divisions: 9,
              onChanged: (v) => _update(_draft.copyWith(textScale: v)),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _hasChanges && _hexError == null ? _apply : null,
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  /// A full-width choice of one option.
  Widget _segmented<T>({
    required List<ButtonSegment<T>> segments,
    required T selected,
    required ValueChanged<T> onChanged,
  }) {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<T>(
        showSelectedIcon: false,
        segments: segments,
        selected: {selected},
        onSelectionChanged: (s) => onChanged(s.first),
      ),
    );
  }
}

/// Sample content drawn with the draft theme so the user sees the result
/// before applying it.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = context.appStyle;
    return Container(
      padding: EdgeInsets.all(style.space(12)),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(style.radius),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppCard(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Remaining this month',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const MoneyText(
                  Money(270000),
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
                ),
              ],
            ),
          ),
          SizedBox(height: style.space(8)),
          const AppCard(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Salary'),
                MoneyText(Money(500000), tone: MoneyTone.income),
              ],
            ),
          ),
          SizedBox(height: style.space(8)),
          const AppCard(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Groceries'),
                MoneyText(Money(15680), tone: MoneyTone.expense),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
