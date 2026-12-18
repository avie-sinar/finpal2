import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/features/dashboard/domain/dashboard_models.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DashboardRepository {
  DashboardRepository(this._db, this._profiles);

  final AppDatabase _db;
  final ProfileRepository _profiles;

  /// Income and expense totals for the calendar month containing [month].
  Stream<MonthSummary> watchMonthSummary(DateTime month) async* {
    final base = await _profiles.defaultCurrency();
    yield* _db
        .customSelect(
          'SELECT tx_type, COALESCE(SUM(base_amount_minor), 0) AS total '
          'FROM transactions '
          'WHERE deleted_at IS NULL AND tx_type IN (\'income\', \'expense\') '
          'AND occurred_on >= ? AND occurred_on < ? GROUP BY tx_type',
          variables: _monthBounds(month),
          readsFrom: {_db.transactions},
        )
        .watch()
        .map((rows) {
          var income = 0;
          var expense = 0;
          for (final row in rows) {
            final total = row.data['total']! as int;
            if (row.data['tx_type'] == 'income') {
              income = total;
            } else {
              expense = total;
            }
          }
          return MonthSummary(
            income: Money(income, currencyCode: base),
            expense: Money(expense, currencyCode: base),
          );
        });
  }

  /// The categories that took the most spending in the month, largest first.
  /// Spending without a category is grouped as "Uncategorised".
  Stream<List<CategorySpend>> watchTopExpenseCategories(
    DateTime month, {
    int limit = 5,
  }) async* {
    final base = await _profiles.defaultCurrency();
    yield* _db
        .customSelect(
          'SELECT t.category_id AS category_id, c.name AS name, '
          'c.color_value AS color_value, c.icon_key AS icon_key, '
          'SUM(t.base_amount_minor) AS total '
          'FROM transactions t LEFT JOIN categories c ON c.id = t.category_id '
          "WHERE t.deleted_at IS NULL AND t.tx_type = 'expense' "
          'AND t.occurred_on >= ? AND t.occurred_on < ? '
          'GROUP BY t.category_id ORDER BY total DESC',
          variables: _monthBounds(month),
          readsFrom: {_db.transactions, _db.categories},
        )
        .watch()
        .map((rows) {
          final grand = rows.fold<int>(
            0,
            (sum, row) => sum + (row.data['total']! as int),
          );
          final totalMoney = Money(grand, currencyCode: base);
          return [
            for (final row in rows.take(limit))
              CategorySpend(
                categoryId: row.data['category_id'] as String?,
                name: (row.data['name'] as String?) ?? 'Uncategorised',
                colorValue: row.data['color_value'] as int?,
                iconKey: row.data['icon_key'] as String?,
                amount: Money(row.data['total']! as int, currencyCode: base),
                shareBasisPoints: Money(
                  row.data['total']! as int,
                  currencyCode: base,
                ).shareOfInBasisPoints(totalMoney),
              ),
          ];
        });
  }

  List<Variable<Object>> _monthBounds(DateTime month) => [
        Variable.withString(formatIsoDate(firstOfMonth(month))),
        Variable.withString(formatIsoDate(firstOfNextMonth(month))),
      ];
}

final dashboardRepositoryProvider = Provider<DashboardRepository>(
  (ref) => DashboardRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
  ),
);
