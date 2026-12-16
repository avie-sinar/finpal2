import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/money_formatter.dart';
import 'package:finance_planner/core/theme/app_style.dart';
import 'package:material_ui/material_ui.dart';

enum MoneyTone { neutral, income, expense, transfer }

/// Displays an amount using the semantic colours from the active theme.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.money, {
    this.tone = MoneyTone.neutral,
    this.style,
    this.formatter = const MoneyFormatter(),
    super.key,
  });

  final Money money;
  final MoneyTone tone;
  final TextStyle? style;
  final MoneyFormatter formatter;

  @override
  Widget build(BuildContext context) {
    final colors = context.financeColors;
    final color = switch (tone) {
      MoneyTone.neutral => null,
      MoneyTone.income => colors.income,
      MoneyTone.expense => colors.expense,
      MoneyTone.transfer => colors.transfer,
    };
    final base = style ?? Theme.of(context).textTheme.bodyLarge;
    return Text(
      formatter.format(money),
      style: base?.copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
