import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/search/amount_query.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_filter.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Escapes `%`, `_` and `\` so user text is matched literally by LIKE.
String escapeLike(String text) =>
    text.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

const String _selectColumns =
    't.id, t.title, t.tx_type, t.amount_minor, t.currency_code, '
    't.exchange_rate_micro, t.base_amount_minor, t.total_mode, '
    't.rounding_adjustment_minor, t.occurred_on, t.category_id, '
    't.account_id, t.to_account_id, t.payment_method, t.notes, '
    'c.name AS category_name, c.color_value AS category_color, '
    'c.icon_key AS category_icon, a.name AS account_name, '
    'ta.name AS to_account_name, '
    '(SELECT COUNT(*) FROM transaction_items i '
    ' WHERE i.transaction_id = t.id AND i.deleted_at IS NULL) AS item_count';

const String _fromClause =
    'FROM transactions t '
    'LEFT JOIN categories c ON c.id = t.category_id '
    'LEFT JOIN accounts a ON a.id = t.account_id '
    'LEFT JOIN accounts ta ON ta.id = t.to_account_id';

class _Prepared {
  const _Prepared({
    required this.input,
    required this.currencyCode,
    required this.totals,
  });

  final TransactionInput input;
  final String currencyCode;
  final TransactionTotals totals;
}

/// The outcome of [TransactionRepository.changeCategory].
class CategoryChange {
  const CategoryChange({required this.previous, required this.skipped});

  /// The category each changed transaction had before (null = none).
  final Map<String, String?> previous;

  /// How many were left alone: transfers and ones the category does not fit.
  final int skipped;

  int get changed => previous.length;
}

class TransactionRepository {
  TransactionRepository(this._db, this._profiles);

  final AppDatabase _db;
  final ProfileRepository _profiles;

  Stream<List<LedgerTransaction>> watch(TransactionFilter filter) async* {
    final base = await _profiles.defaultCurrency();
    final where = StringBuffer('WHERE t.deleted_at IS NULL');
    final variables = <Variable<Object>>[];

    final text = filter.query.trim();
    if (text.isNotEmpty) {
      final amount = AmountQuery.parse(text);
      final pattern = '%${escapeLike(text)}%';
      final textClause =
          "(t.title LIKE ? ESCAPE '\\' OR t.notes LIKE ? ESCAPE '\\' "
          " OR c.name LIKE ? ESCAPE '\\' OR EXISTS (SELECT 1 "
          ' FROM transaction_items i2 WHERE i2.transaction_id = t.id '
          " AND i2.deleted_at IS NULL AND i2.name LIKE ? ESCAPE '\\'))";
      void addText() {
        for (var i = 0; i < 4; i++) {
          variables.add(Variable.withString(pattern));
        }
      }

      if (amount == null) {
        where.write(' AND $textClause');
        addText();
      } else {
        // The amount in the transaction's own currency or in the default one.
        final own = amount.condition('t.amount_minor');
        final inBase = amount.condition(
          't.base_amount_minor',
          exponent: currencyExponent(base),
        );
        where.write(' AND (${own.sql} OR ${inBase.sql}');
        variables
          ..addAll(own.args.map(Variable.withInt))
          ..addAll(inBase.args.map(Variable.withInt));
        if (amount.alsoMatchesText) {
          where.write(' OR $textClause');
          addText();
        }
        where.write(')');
      }
    }
    if (filter.type != null) {
      where.write(' AND t.tx_type = ?');
      variables.add(Variable.withString(filter.type!.name));
    }
    if (filter.categoryId != null) {
      where.write(' AND t.category_id = ?');
      variables.add(Variable.withString(filter.categoryId!));
    }
    if (filter.categoryIds.isNotEmpty) {
      final marks = List.filled(filter.categoryIds.length, '?').join(', ');
      where.write(' AND t.category_id IN ($marks)');
      for (final id in filter.categoryIds) {
        variables.add(Variable.withString(id));
      }
    }
    if (filter.uncategorisedOnly) {
      where.write(' AND t.category_id IS NULL');
    }
    if (filter.accountId != null) {
      where.write(' AND (t.account_id = ? OR t.to_account_id = ?)');
      variables
        ..add(Variable.withString(filter.accountId!))
        ..add(Variable.withString(filter.accountId!));
    }
    if (filter.from != null) {
      where.write(' AND t.occurred_on >= ?');
      variables.add(Variable.withString(formatIsoDate(filter.from!)));
    }
    if (filter.to != null) {
      where.write(' AND t.occurred_on <= ?');
      variables.add(Variable.withString(formatIsoDate(filter.to!)));
    }
    variables.add(Variable.withInt(filter.limit));

    final sql =
        'SELECT $_selectColumns $_fromClause $where '
        'ORDER BY t.occurred_on DESC, t.created_at DESC, t.id DESC LIMIT ?';
    yield* _db
        .customSelect(
          sql,
          variables: variables,
          readsFrom: {
            _db.transactions,
            _db.transactionItems,
            _db.categories,
            _db.accounts,
          },
        )
        .watch()
        .map((rows) => [for (final row in rows) _fromRow(row, base)]);
  }

  /// The exchange rate (minor-unit rate, in millionths) of the most recent
  /// live transaction in [currencyCode], or null if there is none. The form
  /// offers it as the starting rate for a new transaction in that currency.
  Future<int?> latestExchangeRateMicro(String currencyCode) async {
    final rows = await _db
        .customSelect(
          'SELECT exchange_rate_micro FROM transactions '
          'WHERE currency_code = ? AND deleted_at IS NULL '
          'ORDER BY occurred_on DESC, created_at DESC, id DESC LIMIT 1',
          variables: [Variable.withString(currencyCode)],
        )
        .get();
    if (rows.isEmpty) return null;
    return rows.first.data['exchange_rate_micro']! as int;
  }

  /// One transaction with its items, for editing.
  Future<LedgerTransaction?> getById(String id) async {
    final base = await _profiles.defaultCurrency();
    final rows = await _db
        .customSelect(
          'SELECT $_selectColumns $_fromClause '
          'WHERE t.id = ? AND t.deleted_at IS NULL',
          variables: [Variable.withString(id)],
        )
        .get();
    if (rows.isEmpty) return null;
    final itemRows =
        await (_db.select(_db.transactionItems)
              ..where((i) => i.transactionId.equals(id) & i.deletedAt.isNull())
              ..orderBy([(i) => OrderingTerm.asc(i.position)]))
            .get();
    final items = [
      for (final item in itemRows)
        LedgerItem(
          id: item.id,
          name: item.name,
          quantityMilli: item.quantityMilli,
          unitPriceMinor: item.unitPriceMinor,
          discountMinor: item.discountMinor,
          totalMinor: item.totalMinor,
          categoryId: item.categoryId,
          notes: item.notes,
        ),
    ];
    final summary = _fromRow(rows.single, base);
    return LedgerTransaction(
      id: summary.id,
      title: summary.title,
      type: summary.type,
      amount: summary.amount,
      baseAmount: summary.baseAmount,
      exchangeRateMicro: summary.exchangeRateMicro,
      totalMode: summary.totalMode,
      roundingAdjustmentMinor: summary.roundingAdjustmentMinor,
      occurredOn: summary.occurredOn,
      accountId: summary.accountId,
      categoryId: summary.categoryId,
      toAccountId: summary.toAccountId,
      paymentMethod: summary.paymentMethod,
      notes: summary.notes,
      categoryName: summary.categoryName,
      categoryColor: summary.categoryColor,
      categoryIconKey: summary.categoryIconKey,
      accountName: summary.accountName,
      toAccountName: summary.toAccountName,
      itemCount: items.length,
      items: items,
    );
  }

  Future<Result<String>> create(TransactionInput input) async {
    final prepared = await _prepare(input);
    if (prepared case Err(:final failure)) return Result.err(failure);
    final ready = (prepared as Ok<_Prepared>).value;
    final id = newId();
    await _db.transaction(() async {
      await _db.into(_db.transactions).insert(_companionFor(ready, id));
      var position = 0;
      for (final item in ready.input.items) {
        await _db
            .into(_db.transactionItems)
            .insert(
              _itemCompanion(
                item,
                transactionId: id,
                position: position,
                total: ready.totals.itemTotalsMinor[position],
              ),
            );
        position += 1;
      }
    });
    return Result.ok(id);
  }

  Future<Result<void>> update(String id, TransactionInput input) async {
    final existing = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That transaction no longer exists'),
      );
    }
    final prepared = await _prepare(input);
    if (prepared case Err(:final failure)) return Result.err(failure);
    final ready = (prepared as Ok<_Prepared>).value;

    await _db.transaction(() async {
      final now = nowUtcMillis();
      await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        _companionFor(
          ready,
          id,
          forUpdate: true,
        ).copyWith(updatedAt: Value(now), rev: Value(existing.rev + 1)),
      );

      final current = await (_db.select(
        _db.transactionItems,
      )..where((i) => i.transactionId.equals(id) & i.deletedAt.isNull())).get();
      final currentById = {for (final row in current) row.id: row};
      final keptIds = <String>{};
      var position = 0;
      for (final item in ready.input.items) {
        final total = ready.totals.itemTotalsMinor[position];
        final match = item.id == null ? null : currentById[item.id];
        if (match == null) {
          await _db
              .into(_db.transactionItems)
              .insert(
                _itemCompanion(
                  item,
                  transactionId: id,
                  position: position,
                  total: total,
                ),
              );
        } else {
          keptIds.add(match.id);
          await (_db.update(
            _db.transactionItems,
          )..where((i) => i.id.equals(match.id))).write(
            TransactionItemsCompanion(
              position: Value(position),
              name: Value(item.name.trim()),
              quantityMilli: Value(item.quantityMilli),
              unitPriceMinor: Value(item.unitPriceMinor),
              discountMinor: Value(item.discountMinor),
              totalMinor: Value(total),
              categoryId: Value(item.categoryId),
              notes: Value(_blankToNull(item.notes)),
              updatedAt: Value(now),
              rev: Value(match.rev + 1),
            ),
          );
        }
        position += 1;
      }
      for (final row in current) {
        if (keptIds.contains(row.id)) continue;
        await (_db.update(
          _db.transactionItems,
        )..where((i) => i.id.equals(row.id))).write(
          TransactionItemsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            rev: Value(row.rev + 1),
          ),
        );
      }
    });
    return const Result.ok(null);
  }

  /// Gives every transaction in [ids] the category [categoryId] (null clears
  /// it). Transfers, and transactions the category does not fit (an expense
  /// category on income, say), are skipped and counted. Returns what each
  /// changed transaction had before, so the change can be undone.
  Future<Result<CategoryChange>> changeCategory(
    List<String> ids,
    String? categoryId,
  ) async {
    CategoryKind? kind;
    if (categoryId != null) {
      final category = await _liveCategory(categoryId);
      if (category == null) {
        return const Result.err(
          ValidationFailure('The chosen category no longer exists'),
        );
      }
      kind = CategoryKind.fromDb(category.kind);
    }
    final previous = <String, String?>{};
    var skipped = 0;
    await _db.transaction(() async {
      for (final id in ids) {
        final row =
            await (_db.select(_db.transactions)
                  ..where((t) => t.id.equals(id) & t.deletedAt.isNull()))
                .getSingleOrNull();
        if (row == null) {
          skipped++;
          continue;
        }
        final type = TxType.values.firstWhere(
          (t) => t.name == row.txType,
          orElse: () => TxType.transfer,
        );
        final fits = switch (type) {
          TxType.transfer => false,
          TxType.income => kind == null || kind == CategoryKind.income,
          TxType.expense =>
            kind == null ||
                kind == CategoryKind.expense ||
                kind == CategoryKind.commitment,
        };
        if (!fits) {
          skipped++;
          continue;
        }
        if (row.categoryId == categoryId) continue;
        previous[id] = row.categoryId;
        await (_db.update(
          _db.transactions,
        )..where((t) => t.id.equals(id))).write(
          TransactionsCompanion(
            categoryId: Value(categoryId),
            updatedAt: Value(nowUtcMillis()),
            rev: Value(row.rev + 1),
          ),
        );
      }
    });
    return Result.ok(CategoryChange(previous: previous, skipped: skipped));
  }

  /// Puts back the categories saved by [changeCategory]. A category that has
  /// been deleted since is left cleared.
  Future<void> undoCategoryChange(Map<String, String?> previous) async {
    await _db.transaction(() async {
      for (final entry in previous.entries) {
        final row =
            await (_db.select(_db.transactions)
                  ..where((t) => t.id.equals(entry.key) & t.deletedAt.isNull()))
                .getSingleOrNull();
        if (row == null) continue;
        final back = entry.value;
        final usable = back != null && await _liveCategory(back) != null;
        await (_db.update(
          _db.transactions,
        )..where((t) => t.id.equals(entry.key))).write(
          TransactionsCompanion(
            categoryId: Value(usable ? back : null),
            updatedAt: Value(nowUtcMillis()),
            rev: Value(row.rev + 1),
          ),
        );
      }
    });
  }

  /// Soft delete: the row is kept (tombstoned) so a later sync can tell other
  /// devices about it, and so the deletion can be undone.
  Future<Result<void>> softDelete(String id) async {
    final existing = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That transaction no longer exists'),
      );
    }
    final linked = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM commitment_payments '
          'WHERE transaction_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    if ((linked.data['c']! as int) > 0) {
      return const Result.err(
        ConflictFailure(
          'This transaction records a commitment payment. Remove the '
          'payment from the commitment first.',
        ),
      );
    }
    final now = nowUtcMillis();
    await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        rev: Value(existing.rev + 1),
      ),
    );
    return const Result.ok(null);
  }

  /// Undoes [softDelete], unless an account or category it uses has since
  /// been deleted.
  Future<Result<void>> restore(String id) async {
    final existing =
        await (_db.select(_db.transactions)
              ..where((t) => t.id.equals(id) & t.deletedAt.isNotNull()))
            .getSingleOrNull();
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That transaction cannot be restored'),
      );
    }
    final missing = await _db
        .customSelect(
          'SELECT '
          '(SELECT COUNT(*) FROM accounts WHERE deleted_at IS NOT NULL '
          '  AND id IN (?, ?)) + '
          '(SELECT COUNT(*) FROM categories WHERE deleted_at IS NOT NULL '
          '  AND id = ?) AS gone',
          variables: [
            Variable.withString(existing.accountId ?? ''),
            Variable.withString(existing.toAccountId ?? ''),
            Variable.withString(existing.categoryId ?? ''),
          ],
        )
        .getSingle();
    if ((missing.data['gone']! as int) > 0) {
      return const Result.err(
        ConflictFailure(
          'An account or category used by this transaction was deleted',
        ),
      );
    }
    await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(nowUtcMillis()),
        rev: Value(existing.rev + 1),
      ),
    );
    return const Result.ok(null);
  }

  Future<Result<_Prepared>> _prepare(TransactionInput input) async {
    final title = input.title.trim();
    if (title.isEmpty) {
      return const Result.err(ValidationFailure('Enter a title'));
    }
    final account = await _liveAccount(input.accountId);
    if (account == null) {
      return const Result.err(ValidationFailure('Choose an account'));
    }

    if (input.type == TxType.transfer) {
      final toId = input.toAccountId;
      if (toId == null) {
        return const Result.err(
          ValidationFailure('Choose the account to transfer to'),
        );
      }
      if (toId == input.accountId) {
        return const Result.err(
          ValidationFailure('Choose two different accounts'),
        );
      }
      final toAccount = await _liveAccount(toId);
      if (toAccount == null) {
        return const Result.err(
          ValidationFailure('The destination account no longer exists'),
        );
      }
      if (toAccount.currencyCode != account.currencyCode) {
        return const Result.err(
          ValidationFailure(
            'Transfers between accounts in different currencies are not '
            'supported yet',
          ),
        );
      }
      if (input.categoryId != null) {
        return const Result.err(
          ValidationFailure('A transfer cannot have a category'),
        );
      }
    } else if (input.toAccountId != null) {
      return const Result.err(
        ValidationFailure('Only a transfer has a destination account'),
      );
    }

    if (input.categoryId != null) {
      final category = await _liveCategory(input.categoryId!);
      if (category == null) {
        return const Result.err(
          ValidationFailure('The chosen category no longer exists'),
        );
      }
      final kind = CategoryKind.fromDb(category.kind);
      final fits = switch (input.type) {
        TxType.income => kind == CategoryKind.income,
        TxType.expense =>
          kind == CategoryKind.expense || kind == CategoryKind.commitment,
        TxType.transfer => false,
      };
      if (!fits) {
        return const Result.err(
          ValidationFailure('That category does not fit this transaction type'),
        );
      }
    }
    for (final item in input.items) {
      if (item.categoryId != null &&
          await _liveCategory(item.categoryId!) == null) {
        return const Result.err(
          ValidationFailure('An item category no longer exists'),
        );
      }
    }

    final base = await _profiles.defaultCurrency();
    final totals = computeTransactionTotals(
      input,
      currencyCode: account.currencyCode,
      baseCurrency: base,
    );
    return switch (totals) {
      Err<TransactionTotals>(:final failure) => Result<_Prepared>.err(failure),
      Ok<TransactionTotals>(:final value) => Result<_Prepared>.ok(
        _Prepared(
          input: input,
          currencyCode: account.currencyCode,
          totals: value,
        ),
      ),
    };
  }

  TransactionsCompanion _companionFor(
    _Prepared ready,
    String id, {
    bool forUpdate = false,
  }) {
    final input = ready.input;
    final totals = ready.totals;
    if (forUpdate) {
      return TransactionsCompanion(
        title: Value(input.title.trim()),
        txType: Value(input.type.name),
        amountMinor: Value(totals.amountMinor),
        currencyCode: Value(ready.currencyCode),
        exchangeRateMicro: Value(totals.exchangeRateMicro),
        baseAmountMinor: Value(totals.baseAmountMinor),
        totalMode: Value(input.totalMode.dbValue),
        roundingAdjustmentMinor: Value(totals.roundingAdjustmentMinor),
        occurredOn: Value(formatIsoDate(input.occurredOn)),
        categoryId: Value(input.categoryId),
        accountId: Value(input.accountId),
        toAccountId: Value(input.toAccountId),
        paymentMethod: Value(_blankToNull(input.paymentMethod)),
        notes: Value(_blankToNull(input.notes)),
      );
    }
    return TransactionsCompanion.insert(
      id: Value(id),
      title: input.title.trim(),
      txType: input.type.name,
      amountMinor: totals.amountMinor,
      currencyCode: Value(ready.currencyCode),
      exchangeRateMicro: Value(totals.exchangeRateMicro),
      baseAmountMinor: totals.baseAmountMinor,
      totalMode: Value(input.totalMode.dbValue),
      roundingAdjustmentMinor: Value(totals.roundingAdjustmentMinor),
      occurredOn: formatIsoDate(input.occurredOn),
      categoryId: Value(input.categoryId),
      accountId: Value(input.accountId),
      toAccountId: Value(input.toAccountId),
      paymentMethod: Value(_blankToNull(input.paymentMethod)),
      notes: Value(_blankToNull(input.notes)),
    );
  }

  TransactionItemsCompanion _itemCompanion(
    ItemInput item, {
    required String transactionId,
    required int position,
    required int total,
  }) {
    return TransactionItemsCompanion.insert(
      transactionId: transactionId,
      position: Value(position),
      name: item.name.trim(),
      quantityMilli: Value(item.quantityMilli),
      unitPriceMinor: item.unitPriceMinor,
      discountMinor: Value(item.discountMinor),
      totalMinor: total,
      categoryId: Value(item.categoryId),
      notes: Value(_blankToNull(item.notes)),
    );
  }

  Future<Account?> _liveAccount(String id) {
    return (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(id) & a.deletedAt.isNull())).getSingleOrNull();
  }

  Future<Category?> _liveCategory(String id) {
    return (_db.select(
      _db.categories,
    )..where((c) => c.id.equals(id) & c.deletedAt.isNull())).getSingleOrNull();
  }

  LedgerTransaction _fromRow(QueryRow row, String baseCurrency) {
    final data = row.data;
    final currency = data['currency_code']! as String;
    return LedgerTransaction(
      id: data['id']! as String,
      title: data['title']! as String,
      type: TxType.fromDb(data['tx_type']! as String),
      amount: Money(data['amount_minor']! as int, currencyCode: currency),
      baseAmount: Money(
        data['base_amount_minor']! as int,
        currencyCode: baseCurrency,
      ),
      exchangeRateMicro: data['exchange_rate_micro']! as int,
      totalMode: TotalMode.fromDb(data['total_mode']! as String),
      roundingAdjustmentMinor: data['rounding_adjustment_minor']! as int,
      occurredOn: parseIsoDate(data['occurred_on']! as String),
      accountId: data['account_id'] as String?,
      categoryId: data['category_id'] as String?,
      toAccountId: data['to_account_id'] as String?,
      paymentMethod: data['payment_method'] as String?,
      notes: data['notes'] as String?,
      categoryName: data['category_name'] as String?,
      categoryColor: data['category_color'] as int?,
      categoryIconKey: data['category_icon'] as String?,
      accountName: data['account_name'] as String?,
      toAccountName: data['to_account_name'] as String?,
      itemCount: data['item_count']! as int,
    );
  }
}

String? _blankToNull(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

final transactionRepositoryProvider = Provider<TransactionRepository>(
  (ref) => TransactionRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
  ),
);
