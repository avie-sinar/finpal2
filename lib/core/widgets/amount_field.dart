import 'package:finance_planner/core/money/formula.dart';
import 'package:material_ui/material_ui.dart';

/// A text field for an amount (or a rate or quantity) that also takes a
/// formula such as `12.50 + 3 * 2`. Pressing Enter on the keyboard works the
/// formula out and puts the result in the field; text that is not a valid
/// formula is left exactly as typed.
///
/// The number pad has no `+ * /` keys, so a calculator button beside the
/// field switches to the full keyboard (and back) for typing a formula.
///
/// [decimals] is how many decimal places the result keeps, normally the
/// currency's. [onChanged] is also called when a formula replaces the text,
/// so the form can clear its error for the field.
class AmountField extends StatefulWidget {
  const AmountField({
    required this.controller,
    required this.decoration,
    this.decimals = 2,
    this.signed = false,
    this.trimZeros = false,
    this.enabled = true,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.focusNode,
    this.textInputAction = TextInputAction.done,
    super.key,
  });

  final TextEditingController controller;
  final InputDecoration decoration;
  final int decimals;

  /// Whether a minus sign is expected (for example a rounding line).
  final bool signed;

  /// Drops trailing zeros from a worked-out result (`2.500` becomes `2.5`),
  /// for quantities and rates.
  final bool trimZeros;
  final bool enabled;
  final bool autofocus;
  final ValueChanged<String>? onChanged;

  /// Called after Enter, once any formula has been worked out.
  final ValueChanged<String>? onSubmitted;
  final FocusNode? focusNode;
  final TextInputAction textInputAction;

  @override
  State<AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<AmountField> {
  bool _formulaKeyboard = false;

  void _submit(String text) {
    var result = evaluateFormula(text, decimals: widget.decimals);
    if (result != null && widget.trimZeros && result.contains('.')) {
      result = result.replaceFirst(RegExp(r'\.?0+$'), '');
    }
    if (result != null && result != text.trim()) {
      final controller = widget.controller;
      controller.value = TextEditingValue(
        text: result,
        selection: TextSelection.collapsed(offset: result.length),
      );
      widget.onChanged?.call(result);
    }
    widget.onSubmitted?.call(widget.controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final decoration = widget.decoration.suffixIcon != null
        ? widget.decoration
        : widget.decoration.copyWith(
            suffixIcon: IconButton(
              tooltip: _formulaKeyboard ? 'Number pad' : 'Type a formula',
              icon: Icon(
                _formulaKeyboard ? Icons.dialpad : Icons.calculate_outlined,
                size: 20,
              ),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
              onPressed: widget.enabled
                  ? () => setState(() => _formulaKeyboard = !_formulaKeyboard)
                  : null,
            ),
          );
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      keyboardType: _formulaKeyboard
          ? TextInputType.text
          : TextInputType.numberWithOptions(
              decimal: true,
              signed: widget.signed,
            ),
      textInputAction: widget.textInputAction,
      onChanged: widget.onChanged,
      onSubmitted: _submit,
      decoration: decoration,
    );
  }
}
