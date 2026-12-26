import 'package:finance_planner/core/theme/contrast.dart';
import 'package:finance_planner/core/widgets/category_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a colour picker in a bottom sheet: ready-made swatches plus hue,
/// saturation and brightness sliders. Resolves to the chosen ARGB value, or
/// null when it is dismissed.
Future<int?> showColourPicker(
  BuildContext context, {
  required int initial,
  String title = 'Pick a colour',
}) {
  return showModalBottomSheet<int>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ColourPickerSheet(initial: initial, title: title),
  );
}

class ColourPickerSheet extends StatefulWidget {
  const ColourPickerSheet({
    required this.initial,
    this.title = 'Pick a colour',
    super.key,
  });

  final int initial;
  final String title;

  @override
  State<ColourPickerSheet> createState() => _ColourPickerSheetState();
}

class _ColourPickerSheetState extends State<ColourPickerSheet> {
  late HSVColor _hsv = HSVColor.fromColor(Color(widget.initial));

  /// The exact value while it is untouched by a slider, so a colour that
  /// went in comes back unchanged instead of through an HSV round trip.
  int? _exact;

  @override
  void initState() {
    super.initState();
    _exact = widget.initial;
  }

  Color get _colour => _exact == null ? _hsv.toColor() : Color(_exact!);

  void _set(Color colour) => setState(() {
    _hsv = HSVColor.fromColor(colour);
    _exact = colour.toARGB32();
  });

  void _slide(HSVColor next) => setState(() {
    _hsv = next;
    _exact = null;
  });

  /// A slider drawn over a gradient bar that shows what the slider changes.
  Widget _slider({
    required String label,
    required double value,
    required double max,
    required List<Color> gradient,
    required ValueChanged<double> onChanged,
  }) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.labelLarge),
        SizedBox(
          height: 36,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 14,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  gradient: LinearGradient(colors: gradient),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 14,
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  overlayColor: _colour.withValues(alpha: 0.2),
                ),
                child: Slider(
                  value: value.clamp(0, max),
                  max: max,
                  semanticFormatterCallback: (v) => label,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final colour = _colour;
    final onColour = colour.computeLuminance() > 0.5
        ? Colors.black
        : Colors.white;
    final selected = _exact ?? colour.toARGB32();
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: text.titleLarge),
            const SizedBox(height: 16),
            Container(
              height: 72,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                toHexColor(selected),
                key: const Key('colour-hex'),
                style: text.titleMedium?.copyWith(
                  color: onColour,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final value in categoryColorOptions)
                  Semantics(
                    button: true,
                    label: 'Colour ${toHexColor(value)}',
                    selected: value == selected,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => _set(Color(value)),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Color(value),
                          shape: BoxShape.circle,
                          border: value == selected
                              ? Border.all(color: scheme.onSurface, width: 3)
                              : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _slider(
              label: 'Hue',
              value: _hsv.hue,
              max: 360,
              gradient: [
                for (var h = 0; h <= 360; h += 60)
                  HSVColor.fromAHSV(1, h.toDouble() % 360, 1, 1).toColor(),
              ],
              onChanged: (v) => _slide(_hsv.withHue(v)),
            ),
            _slider(
              label: 'Saturation',
              value: _hsv.saturation,
              max: 1,
              gradient: [
                HSVColor.fromAHSV(1, _hsv.hue, 0, _hsv.value).toColor(),
                HSVColor.fromAHSV(1, _hsv.hue, 1, _hsv.value).toColor(),
              ],
              onChanged: (v) => _slide(_hsv.withSaturation(v)),
            ),
            _slider(
              label: 'Brightness',
              value: _hsv.value,
              max: 1,
              gradient: [
                Colors.black,
                HSVColor.fromAHSV(1, _hsv.hue, _hsv.saturation, 1).toColor(),
              ],
              onChanged: (v) => _slide(_hsv.withValue(v)),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(selected),
                    child: const Text('Use this colour'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
