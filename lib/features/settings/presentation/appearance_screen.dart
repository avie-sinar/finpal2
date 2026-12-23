import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/core/theme/contrast.dart';
import 'package:finance_planner/core/theme/theme_presets.dart';
import 'package:finance_planner/core/widgets/app_card.dart';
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
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Appearance applied')));
    setState(() {});
  }

  void _onHexChanged(String value) {
    if (value.trim().isEmpty) {
      setState(() => _hexError = null);
      _update(_draft.copyWith(clearCustomSeed: true));
      return;
    }
    final parsed = parseHexColor(value);
    if (parsed == null) {
      setState(() => _hexError = 'Use a hex colour such as #1B8A5A');
      return;
    }
    setState(() => _hexError = null);
    _update(_draft.copyWith(customSeedValue: parsed));
  }

  Brightness _previewBrightness(BuildContext context) {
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
                _draft = const AppearanceSettings();
              });
            },
            child: const Text('Reset'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionTitle('Preview'),
          Theme(data: previewTheme, child: const _Preview()),
          const SizedBox(height: 24),
          _sectionTitle('Mode'),
          SegmentedButton<ThemeModeSetting>(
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
            selected: {_draft.mode},
            onSelectionChanged: (s) => _update(_draft.copyWith(mode: s.first)),
          ),
          const SizedBox(height: 24),
          _sectionTitle('Colour theme'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in themePresets)
                ChoiceChip(
                  avatar: CircleAvatar(backgroundColor: preset.seed),
                  label: Text(preset.name),
                  selected:
                      _draft.customSeedValue == null &&
                      _draft.presetId == preset.id,
                  onSelected: (_) {
                    _hexController.clear();
                    setState(() => _hexError = null);
                    _update(
                      _draft.copyWith(
                        presetId: preset.id,
                        clearCustomSeed: true,
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _hexController,
            decoration: InputDecoration(
              labelText: 'Custom accent colour (optional)',
              hintText: '#1B8A5A',
              errorText: _hexError,
            ),
            onChanged: _onHexChanged,
          ),
          const SizedBox(height: 24),
          _sectionTitle('Surfaces'),
          SegmentedButton<SurfaceStyle>(
            segments: const [
              ButtonSegment(value: SurfaceStyle.flat, label: Text('Flat')),
              ButtonSegment(value: SurfaceStyle.tinted, label: Text('Tinted')),
              ButtonSegment(
                value: SurfaceStyle.elevated,
                label: Text('Elevated'),
              ),
            ],
            selected: {_draft.surfaceStyle},
            onSelectionChanged: (s) =>
                _update(_draft.copyWith(surfaceStyle: s.first)),
          ),
          const SizedBox(height: 24),
          _sectionTitle('Corners'),
          SegmentedButton<RadiusScale>(
            segments: const [
              ButtonSegment(value: RadiusScale.sharp, label: Text('Sharp')),
              ButtonSegment(value: RadiusScale.medium, label: Text('Medium')),
              ButtonSegment(value: RadiusScale.round, label: Text('Round')),
            ],
            selected: {_draft.radius},
            onSelectionChanged: (s) =>
                _update(_draft.copyWith(radius: s.first)),
          ),
          const SizedBox(height: 24),
          _sectionTitle('Layout density'),
          SegmentedButton<DensitySetting>(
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
            selected: {_draft.density},
            onSelectionChanged: (s) =>
                _update(_draft.copyWith(density: s.first)),
          ),
          const SizedBox(height: 24),
          _sectionTitle('Navigation labels'),
          SegmentedButton<NavLabelStyle>(
            segments: const [
              ButtonSegment(value: NavLabelStyle.always, label: Text('Always')),
              ButtonSegment(
                value: NavLabelStyle.selectedOnly,
                label: Text('Selected'),
              ),
              ButtonSegment(value: NavLabelStyle.hidden, label: Text('Hidden')),
            ],
            selected: {_draft.navLabels},
            onSelectionChanged: (s) =>
                _update(_draft.copyWith(navLabels: s.first)),
          ),
          const SizedBox(height: 24),
          _sectionTitle('Text size (${(_draft.textScale * 100).round()}%)'),
          Slider(
            value: _draft.textScale,
            min: AppearanceSettings.minTextScale,
            max: AppearanceSettings.maxTextScale,
            divisions: 9,
            onChanged: (v) => _update(_draft.copyWith(textScale: v)),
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

  Widget _sectionTitle(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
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
