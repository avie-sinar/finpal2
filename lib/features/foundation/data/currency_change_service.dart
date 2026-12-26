import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/currencies.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What a currency change touched, for telling the user.
class CurrencyChangeSummary {
  const CurrencyChangeSummary({
    required this.transactions,
    required this.budgetLimits,
    required this.planFigures,
  });

  final int transactions;
  final int budgetLimits;
  final int planFigures;
}

/// Changes the default (reporting) currency.
///
/// Everything the app keeps in the default currency is re-valued once with a
/// single rate the user typed (1 old = X new, as a minor-unit rate): each
/// transaction's base value and rate, budget limits, and the planner's
/// figures. Money held in other currencies (accounts, commitments, income,
/// documents) keeps its own amounts. The whole change is one database
/// transaction, so it either happens completely or not at all.
class CurrencyChangeService {
  CurrencyChangeService(this._db, this._profiles);

  final AppDatabase _db;
  final ProfileRepository _profiles;

  Future<int> _count(String table, [String where = '']) async {
    final row = await _db
        .customSelect('SELECT COUNT(*) AS c FROM $table $where')
        .getSingle();
    return row.data['c']! as int;
  }

  /// How much a change would re-value, to show before the user confirms.
  Future<CurrencyChangeSummary> preview() async => CurrencyChangeSummary(
    transactions: await _count('transactions'),
    budgetLimits: await _count('budget_categories'),
    planFigures: await _count('monthly_plans'),
  );

  /// [rateMicro] converts minor units of the current default currency into
  /// minor units of [newCurrency] (see `parseExchangeRateMicro`).
  Future<Result<CurrencyChangeSummary>> change({
    required String newCurrency,
    required int rateMicro,
  }) async {
    final old = await _profiles.defaultCurrency();
    if (!supportedCurrencies.any((c) => c.code == newCurrency)) {
      return const Result.err(
        ValidationFailure('Choose one of the listed currencies'),
      );
    }
    if (newCurrency == old) {
      return const Result.err(
        ValidationFailure('That is already the default currency'),
      );
    }
    if (rateMicro <= 0) {
      return const Result.err(
        ValidationFailure('Enter an exchange rate greater than zero'),
      );
    }
    try {
      final summary = await preview();
      final now = nowUtcMillis();
      await _db.transaction(() async {
        Future<void> update(
          String sql,
          List<Variable<Object>> variables,
          Set<TableInfo<Table, Object?>> tables,
        ) async {
          await _db.customUpdate(sql, variables: variables, updates: tables);
        }

        // Transactions: a transaction already in the new currency is worth
        // exactly its own amount; any other is re-rated through the old
        // default currency. All rows count, deleted ones too, so an undo
        // later restores consistent values.
        await update(
          'UPDATE transactions SET '
          'exchange_rate_micro = CASE WHEN currency_code = ? THEN 1000000 '
          'ELSE MAX(1, (exchange_rate_micro * ? + 500000) / 1000000) END, '
          'base_amount_minor = CASE WHEN currency_code = ? THEN amount_minor '
          'ELSE (amount_minor * '
          'MAX(1, (exchange_rate_micro * ? + 500000) / 1000000) '
          '+ 500000) / 1000000 END, '
          'updated_at = ?, rev = rev + 1',
          [
            Variable.withString(newCurrency),
            Variable.withInt(rateMicro),
            Variable.withString(newCurrency),
            Variable.withInt(rateMicro),
            Variable.withInt(now),
          ],
          {_db.transactions},
        );
        await update(
          'UPDATE budget_categories SET '
          'limit_minor = (limit_minor * ? + 500000) / 1000000, '
          'updated_at = ?, rev = rev + 1',
          [Variable.withInt(rateMicro), Variable.withInt(now)],
          {_db.budgetCategories},
        );
        await update(
          'UPDATE monthly_plans SET '
          'salary_minor = (salary_minor * ? + 500000) / 1000000, '
          'extra_income_minor = (extra_income_minor * ? + 500000) / 1000000, '
          'savings_target_minor = '
          '(savings_target_minor * ? + 500000) / 1000000, '
          'investment_target_minor = '
          '(investment_target_minor * ? + 500000) / 1000000, '
          'updated_at = ?, rev = rev + 1',
          [
            Variable.withInt(rateMicro),
            Variable.withInt(rateMicro),
            Variable.withInt(rateMicro),
            Variable.withInt(rateMicro),
            Variable.withInt(now),
          ],
          {_db.monthlyPlans},
        );
        await update(
          'UPDATE planned_expenses SET '
          'amount_minor = (amount_minor * ? + 500000) / 1000000, '
          'updated_at = ?, rev = rev + 1',
          [Variable.withInt(rateMicro), Variable.withInt(now)],
          {_db.plannedExpenses},
        );
        await update(
          'UPDATE profiles SET currency_code = ?, updated_at = ?, '
          'rev = rev + 1 WHERE deleted_at IS NULL',
          [Variable.withString(newCurrency), Variable.withInt(now)],
          {_db.profiles},
        );
      });
      return Result.ok(summary);
    } on Object {
      return const Result.err(
        StorageFailure(
          'The currency could not be changed. Nothing was changed.',
        ),
      );
    }
  }
}

final currencyChangeServiceProvider = Provider<CurrencyChangeService>(
  (ref) => CurrencyChangeService(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
  ),
);
