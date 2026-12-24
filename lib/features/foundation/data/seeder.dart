import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/features/categories/domain/category.dart';

/// Preference key recording that the first-run data has been created.
const String seedPreferenceKey = 'seed.v1';

class _CategorySeed {
  const _CategorySeed(this.name, this.kind, this.iconKey, this.color);

  final String name;
  final CategoryKind kind;
  final String iconKey;
  final int color;
}

const List<_CategorySeed> _defaultCategories = [
  _CategorySeed(
    'Food & drinks',
    CategoryKind.expense,
    'restaurant',
    0xFFEF6C00,
  ),
  _CategorySeed('Groceries', CategoryKind.expense, 'shopping_cart', 0xFF2E7D32),
  _CategorySeed(
    'Transport',
    CategoryKind.expense,
    'directions_car',
    0xFF1565C0,
  ),
  _CategorySeed('Fuel', CategoryKind.expense, 'local_gas_station', 0xFF5D4037),
  _CategorySeed(
    'Parking & tolls',
    CategoryKind.expense,
    'local_parking',
    0xFF455A64,
  ),
  _CategorySeed('Utilities', CategoryKind.expense, 'bolt', 0xFFF9A825),
  _CategorySeed('Housing', CategoryKind.expense, 'home', 0xFF6A1B9A),
  _CategorySeed('Internet & phone', CategoryKind.expense, 'wifi', 0xFF00838F),
  _CategorySeed(
    'Healthcare',
    CategoryKind.expense,
    'medical_services',
    0xFFC62828,
  ),
  _CategorySeed('Education', CategoryKind.expense, 'school', 0xFF283593),
  _CategorySeed('Shopping', CategoryKind.expense, 'shopping_bag', 0xFFAD1457),
  _CategorySeed('Entertainment', CategoryKind.expense, 'movie', 0xFF7B1FA2),
  _CategorySeed('Personal care', CategoryKind.expense, 'spa', 0xFF00897B),
  _CategorySeed(
    'Gifts & donations',
    CategoryKind.expense,
    'card_giftcard',
    0xFFD81B60,
  ),
  _CategorySeed('Travel', CategoryKind.expense, 'flight', 0xFF0277BD),
  _CategorySeed(
    'Other expenses',
    CategoryKind.expense,
    'more_horiz',
    0xFF757575,
  ),
  _CategorySeed('Salary', CategoryKind.income, 'payments', 0xFF2E7D32),
  _CategorySeed('Bonus', CategoryKind.income, 'workspace_premium', 0xFF558B2F),
  _CategorySeed('Freelance', CategoryKind.income, 'laptop', 0xFF00695C),
  _CategorySeed('Investments', CategoryKind.income, 'trending_up', 0xFF1B5E20),
  _CategorySeed('Other income', CategoryKind.income, 'savings', 0xFF757575),
  _CategorySeed(
    'Loans & instalments',
    CategoryKind.commitment,
    'account_balance',
    0xFF4E342E,
  ),
  _CategorySeed(
    'Credit card',
    CategoryKind.commitment,
    'credit_card',
    0xFF37474F,
  ),
  _CategorySeed(
    'Subscriptions',
    CategoryKind.commitment,
    'subscriptions',
    0xFF6A1B9A,
  ),
  _CategorySeed('Insurance', CategoryKind.commitment, 'shield', 0xFF1565C0),
  _CategorySeed('Rent', CategoryKind.commitment, 'home', 0xFF4527A0),
];

/// Creates the data a new install needs: a profile, a Cash account and the
/// default categories.
///
/// It runs once, recorded in `application_preferences`. If the user later
/// deletes a default category it is not brought back.
class DatabaseSeeder {
  DatabaseSeeder(this._db);

  final AppDatabase _db;

  Future<void> seedIfNeeded() async {
    await _db.transaction(() async {
      final done = await _db
          .customSelect(
            'SELECT COUNT(*) AS c FROM application_preferences '
            'WHERE "key" = ? AND deleted_at IS NULL',
            variables: [Variable.withString(seedPreferenceKey)],
          )
          .getSingle();
      if ((done.data['c']! as int) > 0) return;

      await _db.into(_db.profiles).insert(ProfilesCompanion.insert(name: 'Me'));
      await _db
          .into(_db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Cash',
              accountType: 'cash',
              sortOrder: const Value(1),
            ),
          );
      var order = 0;
      for (final seed in _defaultCategories) {
        order += 1;
        await _db
            .into(_db.categories)
            .insert(
              CategoriesCompanion.insert(
                name: seed.name,
                kind: seed.kind.name,
                iconKey: Value(seed.iconKey),
                colorValue: Value(seed.color),
                sortOrder: Value(order),
                isDefault: const Value(true),
              ),
            );
      }
      await _db
          .into(_db.applicationPreferences)
          .insert(
            ApplicationPreferencesCompanion.insert(
              key: seedPreferenceKey,
              valueJson: '1',
            ),
          );
    });
  }
}
