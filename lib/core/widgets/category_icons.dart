import 'package:material_ui/material_ui.dart';

/// Icons a category can use, by the key stored in the database.
const Map<String, IconData> categoryIconOptions = {
  'restaurant': Icons.restaurant,
  'local_cafe': Icons.local_cafe,
  'shopping_cart': Icons.shopping_cart,
  'directions_car': Icons.directions_car,
  'local_gas_station': Icons.local_gas_station,
  'local_parking': Icons.local_parking,
  'bolt': Icons.bolt,
  'home': Icons.home,
  'wifi': Icons.wifi,
  'phone_android': Icons.phone_android,
  'medical_services': Icons.medical_services,
  'school': Icons.school,
  'shopping_bag': Icons.shopping_bag,
  'movie': Icons.movie,
  'spa': Icons.spa,
  'fitness_center': Icons.fitness_center,
  'pets': Icons.pets,
  'child_care': Icons.child_care,
  'card_giftcard': Icons.card_giftcard,
  'flight': Icons.flight,
  'build': Icons.build,
  'shield': Icons.shield,
  'payments': Icons.payments,
  'workspace_premium': Icons.workspace_premium,
  'laptop': Icons.laptop,
  'trending_up': Icons.trending_up,
  'savings': Icons.savings,
  'credit_card': Icons.credit_card,
  'subscriptions': Icons.subscriptions,
  'account_balance': Icons.account_balance,
  'request_quote': Icons.request_quote,
  'more_horiz': Icons.more_horiz,
};

/// Colours offered in the category editor.
const List<int> categoryColorOptions = [
  0xFFC62828,
  0xFFAD1457,
  0xFF6A1B9A,
  0xFF283593,
  0xFF1565C0,
  0xFF00838F,
  0xFF00695C,
  0xFF2E7D32,
  0xFF9E9D24,
  0xFFF9A825,
  0xFFEF6C00,
  0xFF5D4037,
  0xFF455A64,
  0xFF757575,
];

/// A readable name for an icon key: `local_cafe` becomes `Local cafe`.
String iconLabelForKey(String key) {
  final words = key.replaceAll('_', ' ');
  return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}

IconData iconForKey(String? key) =>
    categoryIconOptions[key] ?? Icons.category_outlined;

/// Round coloured icon used wherever a category is shown.
class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({
    this.colorValue,
    this.iconKey,
    this.size = 40,
    super.key,
  });

  final int? colorValue;
  final String? iconKey;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = colorValue == null ? scheme.outline : Color(colorValue!);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: Icon(iconForKey(iconKey), color: color, size: size * 0.55),
    );
  }
}
