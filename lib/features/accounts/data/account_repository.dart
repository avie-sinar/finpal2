import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AccountRepository {
  AccountRepository(this._db);

  final AppDatabase _db;

  /// Every live account with its current balance. Balances are always
  /// computed from transactions, never stored, so they cannot drift.
  ///
  /// balance = opening balance + income - expenses - transfers out
  ///           + transfers in
  Stream<List<AccountBalance>> watchWithBalances() {
    return _db
        .customSelect(
          'SELECT a.id, a.name, a.account_type, a.opening_balance_minor, '
          'a.currency_code, a.sort_order, a.is_archived, '
          'a.opening_balance_minor '
          '+ COALESCE((SELECT SUM(CASE t.tx_type '
          "    WHEN 'income' THEN t.amount_minor ELSE -t.amount_minor END) "
          '  FROM transactions t '
          '  WHERE t.account_id = a.id AND t.deleted_at IS NULL), 0) '
          '+ COALESCE((SELECT SUM(t.amount_minor) FROM transactions t '
          "  WHERE t.to_account_id = a.id AND t.tx_type = 'transfer' "
          '  AND t.deleted_at IS NULL), 0) AS balance_minor '
          'FROM accounts a WHERE a.deleted_at IS NULL '
          'ORDER BY a.is_archived, a.sort_order, a.name',
          readsFrom: {_db.accounts, _db.transactions},
        )
        .watch()
        .map((rows) => rows.map(_fromRow).toList());
  }

  Future<List<AccountBalance>> getWithBalances() => watchWithBalances().first;

  Future<Result<FinanceAccount>> create({
    required String name,
    required AccountType type,
    required String currencyCode,
    required int openingBalanceMinor,
  }) async {
    final cleaned = name.trim();
    final failure = await _validate(cleaned, excludeId: null);
    if (failure != null) return Result.err(failure);

    final id = newId();
    final order = await _nextSortOrder();
    await _db
        .into(_db.accounts)
        .insert(
          AccountsCompanion.insert(
            id: Value(id),
            name: cleaned,
            accountType: type.name,
            openingBalanceMinor: Value(openingBalanceMinor),
            currencyCode: Value(currencyCode),
            sortOrder: Value(order),
          ),
        );
    return Result.ok(await _get(id));
  }

  /// The currency can only change while the account has no transactions,
  /// because every transaction on it is stored in the account's currency.
  Future<Result<FinanceAccount>> update(
    String id, {
    required String name,
    required AccountType type,
    required String currencyCode,
    required int openingBalanceMinor,
  }) async {
    final existing = await _find(id);
    if (existing == null) {
      return const Result.err(NotFoundFailure('That account no longer exists'));
    }
    final cleaned = name.trim();
    final failure = await _validate(cleaned, excludeId: id);
    if (failure != null) return Result.err(failure);
    if (currencyCode != existing.currencyCode &&
        await _transactionCount(id, liveOnly: false) > 0) {
      return const Result.err(
        ConflictFailure(
          'The currency cannot change once the account has transactions',
        ),
      );
    }
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        name: Value(cleaned),
        accountType: Value(type.name),
        currencyCode: Value(currencyCode),
        openingBalanceMinor: Value(openingBalanceMinor),
        updatedAt: Value(nowUtcMillis()),
        rev: Value(existing.rev + 1),
      ),
    );
    return Result.ok(await _get(id));
  }

  Future<Result<void>> setArchived(String id, {required bool archived}) async {
    final existing = await _find(id);
    if (existing == null) {
      return const Result.err(NotFoundFailure('That account no longer exists'));
    }
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        isArchived: Value(archived),
        updatedAt: Value(nowUtcMillis()),
        rev: Value(existing.rev + 1),
      ),
    );
    return const Result.ok(null);
  }

  /// Deletes an account that has no transactions. An account with history is
  /// archived instead, which hides it from pickers but keeps its balance.
  Future<Result<void>> delete(String id) async {
    final existing = await _find(id);
    if (existing == null) {
      return const Result.err(NotFoundFailure('That account no longer exists'));
    }
    if (await _transactionCount(id, liveOnly: true) > 0) {
      return const Result.err(
        ConflictFailure(
          'This account has transactions, so it cannot be deleted. '
          'Archive it instead.',
        ),
      );
    }
    final now = nowUtcMillis();
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        rev: Value(existing.rev + 1),
      ),
    );
    return const Result.ok(null);
  }

  Future<int> _transactionCount(String id, {required bool liveOnly}) async {
    final filter = liveOnly ? ' AND deleted_at IS NULL' : '';
    final rows = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM transactions '
          'WHERE (account_id = ? OR to_account_id = ?)$filter',
          variables: [Variable.withString(id), Variable.withString(id)],
        )
        .get();
    return rows.single.data['c']! as int;
  }

  Future<Failure?> _validate(String name, {required String? excludeId}) async {
    if (name.isEmpty) return const ValidationFailure('Enter an account name');
    if (name.length > 80) {
      return const ValidationFailure('Use 80 characters or fewer');
    }
    final rows = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM accounts '
          'WHERE deleted_at IS NULL AND LOWER(name) = LOWER(?) AND id <> ?',
          variables: [
            Variable.withString(name),
            Variable.withString(excludeId ?? ''),
          ],
        )
        .get();
    if ((rows.single.data['c']! as int) > 0) {
      return const ConflictFailure(
        'You already have an account with that name',
      );
    }
    return null;
  }

  Future<int> _nextSortOrder() async {
    final rows = await _db
        .customSelect(
          'SELECT COALESCE(MAX(sort_order), 0) + 1 AS n FROM accounts',
        )
        .get();
    return rows.single.data['n']! as int;
  }

  Future<Account?> _find(String id) {
    return (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(id) & a.deletedAt.isNull())).getSingleOrNull();
  }

  Future<FinanceAccount> _get(String id) async {
    final row = await (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(id))).getSingle();
    return FinanceAccount(
      id: row.id,
      name: row.name,
      type: AccountType.fromDb(row.accountType),
      currencyCode: row.currencyCode,
      openingBalance: Money(
        row.openingBalanceMinor,
        currencyCode: row.currencyCode,
      ),
      sortOrder: row.sortOrder,
      isArchived: row.isArchived,
    );
  }

  AccountBalance _fromRow(QueryRow row) {
    final data = row.data;
    final currency = data['currency_code']! as String;
    return AccountBalance(
      account: FinanceAccount(
        id: data['id']! as String,
        name: data['name']! as String,
        type: AccountType.fromDb(data['account_type']! as String),
        currencyCode: currency,
        openingBalance: Money(
          data['opening_balance_minor']! as int,
          currencyCode: currency,
        ),
        sortOrder: data['sort_order']! as int,
        isArchived: (data['is_archived']! as int) != 0,
      ),
      balance: Money(data['balance_minor']! as int, currencyCode: currency),
    );
  }
}

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => AccountRepository(ref.watch(appDatabaseProvider)),
);

final accountsWithBalancesProvider = StreamProvider<List<AccountBalance>>(
  (ref) => ref.watch(accountRepositoryProvider).watchWithBalances(),
);
