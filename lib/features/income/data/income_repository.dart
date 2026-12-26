import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart'
    hide RecurrenceRule;
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Thrown inside a database transaction to roll it back with a [Failure].
class _Abort implements Exception {
  const _Abort(this.failure);
  final Failure failure;
}

/// Recurring incomes, their expected receipts and the income transactions
/// created when the user confirms one.
///
/// Rules this class keeps:
/// * Nothing is posted by itself. An income transaction exists only after the
///   user marks a due date received, and then exactly one is created in the
///   same database transaction that links it.
/// * Editing changes only due dates that are not received and not skipped.
/// * Money amounts and notes never appear in failure messages.
class IncomeRepository {
  IncomeRepository(this._db, this._profiles, this._transactions);

  final AppDatabase _db;
  final ProfileRepository _profiles;
  final TransactionRepository _transactions;

  static const _rules = RecurrenceService();

  static const _itemSelect =
      'SELECT i.id, i.name, i.category_id, i.note, i.expected_amount_minor, '
      'i.currency_code, i.frequency, i.start_date, i.end_date, i.account_id, '
      'i.is_salary, i.is_active, r.base_unit, r.interval_count, '
      'r.by_month_day, r.by_weekday, r.occurrence_count, r.until_date, '
      'a.name AS account_name, '
      '(SELECT s.due_date FROM income_schedules s '
      ' WHERE s.income_id = i.id AND s.deleted_at IS NULL AND s.skipped = 0 '
      '  AND s.transaction_id IS NULL ORDER BY s.due_date LIMIT 1) AS next_due '
      'FROM recurring_incomes i '
      'LEFT JOIN recurrence_rules r ON r.id = i.recurrence_rule_id '
      'LEFT JOIN accounts a ON a.id = i.account_id';

  // ---------------------------------------------------------------- reading

  Stream<List<IncomeItem>> watchList() => _db
      .customSelect(
        'SELECT 1 AS income_list',
        readsFrom: {
          _db.recurringIncomes,
          _db.incomeSchedules,
          _db.recurrenceRules,
          _db.accounts,
        },
      )
      .watch()
      .asyncMap((_) => getList());

  Future<List<IncomeItem>> getList() async {
    final rows = await _db
        .customSelect(
          '$_itemSelect WHERE i.deleted_at IS NULL '
          'ORDER BY i.is_active DESC, i.name COLLATE NOCASE, i.rowid',
        )
        .get();
    return [for (final row in rows) _itemFromRow(row)];
  }

  Stream<IncomeDetail?> watchDetail(String id) => _db
      .customSelect(
        'SELECT 1 AS income_detail',
        readsFrom: {
          _db.recurringIncomes,
          _db.incomeSchedules,
          _db.recurrenceRules,
          _db.accounts,
        },
      )
      .watch()
      .asyncMap((_) => getDetail(id));

  Future<IncomeDetail?> getDetail(String id) async {
    final row = await _db
        .customSelect(
          '$_itemSelect WHERE i.id = ? AND i.deleted_at IS NULL',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final dues = await _db
        .customSelect(
          'SELECT id, income_id, due_date, expected_amount_minor, skipped, '
          'received_on, received_amount_minor, transaction_id '
          'FROM income_schedules WHERE income_id = ? AND deleted_at IS NULL '
          'ORDER BY due_date',
          variables: [Variable.withString(id)],
        )
        .get();
    return IncomeDetail(
      item: _itemFromRow(row),
      dues: [for (final d in dues) _dueFromRow(d)],
    );
  }

  /// [expectedForMonth], kept up to date as receipts change.
  Stream<List<ExpectedIncome>> watchExpectedForMonth(DateTime month) => _db
      .customSelect(
        'SELECT 1 AS income_month',
        readsFrom: {_db.recurringIncomes, _db.incomeSchedules},
      )
      .watch()
      .asyncMap((_) => expectedForMonth(month));

  /// Expected receipts whose due date falls in [month], skipped ones left
  /// out. Received ones are included and flagged.
  Future<List<ExpectedIncome>> expectedForMonth(DateTime month) async {
    final first = firstOfMonth(month);
    final rows = await _db
        .customSelect(
          'SELECT s.id AS schedule_id, s.income_id, s.due_date, '
          's.expected_amount_minor, s.received_amount_minor, '
          's.transaction_id, i.name, i.is_salary, i.currency_code '
          'FROM income_schedules s '
          'JOIN recurring_incomes i ON i.id = s.income_id '
          'WHERE s.deleted_at IS NULL AND i.deleted_at IS NULL '
          'AND i.is_active = 1 AND s.skipped = 0 '
          'AND s.due_date >= ? AND s.due_date < ? '
          'ORDER BY s.due_date, i.name COLLATE NOCASE',
          variables: [
            Variable.withString(formatIsoDate(first)),
            Variable.withString(formatIsoDate(firstOfNextMonth(first))),
          ],
        )
        .get();
    return [
      for (final row in rows)
        ExpectedIncome(
          incomeId: row.read<String>('income_id'),
          scheduleId: row.read<String>('schedule_id'),
          name: row.read<String>('name'),
          dueDate: parseIsoDate(row.read<String>('due_date')),
          amountMinor:
              row.readNullable<int>('received_amount_minor') ??
              row.read<int>('expected_amount_minor'),
          isSalary: row.read<int>('is_salary') == 1,
          received: row.readNullable<String>('transaction_id') != null,
          currencyCode: row.read<String>('currency_code'),
        ),
    ];
  }

  /// Expected income for [month] in the default currency, split the way the
  /// Planner shows it. Incomes in another currency are not added in.
  Future<({int salaryMinor, int extraMinor})> plannedForMonth(
    DateTime month,
  ) async {
    final first = firstOfMonth(month);
    final currency = await _profiles.defaultCurrency();
    final rows = await _db
        .customSelect(
          'SELECT i.is_salary, COALESCE(SUM(COALESCE(s.received_amount_minor, '
          's.expected_amount_minor)), 0) AS total '
          'FROM income_schedules s '
          'JOIN recurring_incomes i ON i.id = s.income_id '
          'WHERE s.deleted_at IS NULL AND i.deleted_at IS NULL '
          'AND i.is_active = 1 AND s.skipped = 0 AND i.currency_code = ? '
          'AND s.due_date >= ? AND s.due_date < ? GROUP BY i.is_salary',
          variables: [
            Variable.withString(currency),
            Variable.withString(formatIsoDate(first)),
            Variable.withString(formatIsoDate(firstOfNextMonth(first))),
          ],
        )
        .get();
    var salary = 0;
    var extra = 0;
    for (final row in rows) {
      if (row.read<int>('is_salary') == 1) {
        salary = row.read<int>('total');
      } else {
        extra = row.read<int>('total');
      }
    }
    return (salaryMinor: salary, extraMinor: extra);
  }

  // ------------------------------------------------------------ incomes

  Future<Result<String>> create(
    IncomeInput input, {
    required DateTime today,
  }) async {
    final checked = await _check(input);
    if (checked is Err<String>) return Result.err(checked.failure);
    final currency = (checked as Ok<String>).value;
    final id = newId();
    final ruleId = newId();
    await _db.transaction(() async {
      await _db
          .into(_db.recurrenceRules)
          .insert(_ruleCompanion(ruleId, input.rule));
      await _db
          .into(_db.recurringIncomes)
          .insert(
            RecurringIncomesCompanion(
              id: Value(id),
              name: Value(input.name.trim()),
              categoryId: Value(input.categoryId),
              note: Value(_blankToNull(input.note)),
              expectedAmountMinor: Value(input.expectedAmountMinor),
              currencyCode: Value(currency),
              frequency: Value(input.frequency.dbName),
              recurrenceRuleId: Value(ruleId),
              startDate: Value(formatIsoDate(input.startDate)),
              endDate: Value(
                input.endDate == null ? null : formatIsoDate(input.endDate!),
              ),
              accountId: Value(input.accountId),
              isSalary: Value(input.isSalary),
            ),
          );
      await _insertMissing(
        id,
        rule: input.rule,
        start: input.startDate,
        end: input.endDate,
        amountMinor: input.expectedAmountMinor,
        today: today,
        notBefore: null,
      );
    });
    return Result.ok(id);
  }

  /// Applies [input] and brings the schedule in line. Due dates that are not
  /// received and not skipped follow the change: they go when the new dates
  /// no longer produce them, new dates are added, and a new amount reaches
  /// those due today or later. Received and skipped ones stay as they are.
  Future<Result<void>> update(
    String id,
    IncomeInput input, {
    required DateTime today,
  }) async {
    final existing = await _liveIncomeRow(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That recurring income no longer exists'),
      );
    }
    final checked = await _check(input);
    if (checked is Err<String>) return Result.err(checked.failure);
    final currency = (checked as Ok<String>).value;
    final now = nowUtcMillis();
    await _db.transaction(() async {
      final oldRuleId = existing.readNullable<String>('recurrence_rule_id');
      final ruleId = oldRuleId ?? newId();
      if (oldRuleId == null) {
        await _db
            .into(_db.recurrenceRules)
            .insert(_ruleCompanion(ruleId, input.rule));
      } else {
        await (_db.update(_db.recurrenceRules)
              ..where((r) => r.id.equals(oldRuleId)))
            .write(_ruleCompanion(oldRuleId, input.rule, forUpdate: true));
      }
      await (_db.update(
        _db.recurringIncomes,
      )..where((i) => i.id.equals(id))).write(
        RecurringIncomesCompanion(
          name: Value(input.name.trim()),
          categoryId: Value(input.categoryId),
          note: Value(_blankToNull(input.note)),
          expectedAmountMinor: Value(input.expectedAmountMinor),
          currencyCode: Value(currency),
          frequency: Value(input.frequency.dbName),
          recurrenceRuleId: Value(ruleId),
          startDate: Value(formatIsoDate(input.startDate)),
          endDate: Value(
            input.endDate == null ? null : formatIsoDate(input.endDate!),
          ),
          accountId: Value(input.accountId),
          isSalary: Value(input.isSalary),
          updatedAt: Value(now),
          rev: Value(existing.read<int>('rev') + 1),
        ),
      );

      final wanted = {
        for (final d in _rules.expand(
          input.rule,
          start: input.startDate,
          to: _horizon(input.endDate, today),
        ))
          formatIsoDate(d),
      };
      final todayIso = formatIsoDate(today);
      final rows = await _db
          .customSelect(
            'SELECT id, due_date, expected_amount_minor, skipped, '
            'transaction_id, rev FROM income_schedules '
            'WHERE income_id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(id)],
          )
          .get();
      for (final row in rows) {
        final open =
            row.read<int>('skipped') == 0 &&
            row.readNullable<String>('transaction_id') == null;
        if (!open) continue;
        final due = row.read<String>('due_date');
        if (!wanted.contains(due)) {
          await _writeSchedule(
            row.read<String>('id'),
            row.read<int>('rev'),
            IncomeSchedulesCompanion(deletedAt: Value(now)),
          );
        } else if (due.compareTo(todayIso) >= 0 &&
            row.read<int>('expected_amount_minor') !=
                input.expectedAmountMinor) {
          await _writeSchedule(
            row.read<String>('id'),
            row.read<int>('rev'),
            IncomeSchedulesCompanion(
              expectedAmountMinor: Value(input.expectedAmountMinor),
            ),
          );
        }
      }
      await _insertMissing(
        id,
        rule: input.rule,
        start: input.startDate,
        end: input.endDate,
        amountMinor: input.expectedAmountMinor,
        today: today,
        notBefore: null,
      );
    });
    return const Result.ok(null);
  }

  Future<Result<void>> setActive(String id, {required bool active}) async {
    final existing = await _liveIncomeRow(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That recurring income no longer exists'),
      );
    }
    await (_db.update(
      _db.recurringIncomes,
    )..where((i) => i.id.equals(id))).write(
      RecurringIncomesCompanion(
        isActive: Value(active),
        updatedAt: Value(nowUtcMillis()),
        rev: Value(existing.read<int>('rev') + 1),
      ),
    );
    return const Result.ok(null);
  }

  /// Soft delete: the income and its due dates go together. Income
  /// transactions already created are kept as ordinary transactions.
  Future<Result<void>> softDelete(String id) async {
    final existing = await _liveIncomeRow(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That recurring income no longer exists'),
      );
    }
    final now = nowUtcMillis();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE income_schedules SET deleted_at = ?, updated_at = ?, '
        'rev = rev + 1 WHERE income_id = ? AND deleted_at IS NULL',
        variables: [
          Variable.withInt(now),
          Variable.withInt(now),
          Variable.withString(id),
        ],
        updates: {_db.incomeSchedules},
      );
      await (_db.update(
        _db.recurringIncomes,
      )..where((i) => i.id.equals(id))).write(
        RecurringIncomesCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
          rev: Value(existing.read<int>('rev') + 1),
        ),
      );
    });
    return const Result.ok(null);
  }

  Future<Result<void>> restore(String id) async {
    final row = await _db
        .customSelect(
          'SELECT deleted_at, rev FROM recurring_incomes '
          'WHERE id = ? AND deleted_at IS NOT NULL',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (row == null) {
      return const Result.err(
        NotFoundFailure('That recurring income cannot be restored'),
      );
    }
    final stamp = row.read<int>('deleted_at');
    final now = nowUtcMillis();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE income_schedules SET deleted_at = NULL, updated_at = ?, '
        'rev = rev + 1 WHERE income_id = ? AND deleted_at = ?',
        variables: [
          Variable.withInt(now),
          Variable.withString(id),
          Variable.withInt(stamp),
        ],
        updates: {_db.incomeSchedules},
      );
      await (_db.update(
        _db.recurringIncomes,
      )..where((i) => i.id.equals(id))).write(
        RecurringIncomesCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          rev: Value(row.read<int>('rev') + 1),
        ),
      );
    });
    return const Result.ok(null);
  }

  // -------------------------------------------------------------- schedule

  /// Adds the due dates that should exist (the rolling 12 months) for every
  /// active income. Safe to run at every start; returns how many it added.
  Future<int> extendSchedules({required DateTime today}) async {
    final rows = await _db
        .customSelect(
          '$_itemSelect WHERE i.deleted_at IS NULL AND i.is_active = 1',
        )
        .get();
    var added = 0;
    await _db.transaction(() async {
      for (final row in rows) {
        final item = _itemFromRow(row);
        added += await _insertMissing(
          item.id,
          rule: item.rule,
          start: item.startDate,
          end: item.endDate,
          amountMinor: item.expectedAmountMinor,
          today: today,
          notBefore: today,
        );
      }
    });
    return added;
  }

  Future<Result<void>> skip(String scheduleId, {required bool skipped}) async {
    final row = await _liveSchedule(scheduleId);
    if (row == null) {
      return const Result.err(
        NotFoundFailure('That due date no longer exists'),
      );
    }
    if (skipped && row.readNullable<String>('transaction_id') != null) {
      return const Result.err(
        ConflictFailure('A received due date cannot be skipped'),
      );
    }
    await _writeSchedule(
      scheduleId,
      row.read<int>('rev'),
      IncomeSchedulesCompanion(skipped: Value(skipped)),
    );
    return const Result.ok(null);
  }

  /// Changes the expected amount of one due date (a bonus month, a raise
  /// that starts mid-schedule). Other dates keep the usual amount.
  Future<Result<void>> setDueAmount(String scheduleId, int amountMinor) async {
    if (amountMinor <= 0) {
      return const Result.err(ValidationFailure('Enter an amount above zero'));
    }
    final row = await _liveSchedule(scheduleId);
    if (row == null) {
      return const Result.err(
        NotFoundFailure('That due date no longer exists'),
      );
    }
    if (row.readNullable<String>('transaction_id') != null) {
      return const Result.err(
        ConflictFailure('A received due date cannot be changed'),
      );
    }
    await _writeSchedule(
      scheduleId,
      row.read<int>('rev'),
      IncomeSchedulesCompanion(expectedAmountMinor: Value(amountMinor)),
    );
    return const Result.ok(null);
  }

  // -------------------------------------------------------------- receipts

  /// Records that the money arrived: one income transaction and the link to
  /// it, in one database transaction.
  Future<Result<String>> markReceived(ReceiptInput input) async {
    if (input.amountMinor <= 0) {
      return const Result.err(ValidationFailure('Enter an amount above zero'));
    }
    final schedule = await _liveSchedule(input.scheduleId);
    if (schedule == null) {
      return const Result.err(
        NotFoundFailure('That due date no longer exists'),
      );
    }
    if (schedule.read<int>('skipped') == 1) {
      return const Result.err(ConflictFailure('This due date was skipped'));
    }
    if (schedule.readNullable<String>('transaction_id') != null) {
      return const Result.err(
        ConflictFailure('This due date is already received'),
      );
    }
    final accountId =
        input.accountId ?? schedule.readNullable<String>('account_id');
    if (accountId == null) {
      return const Result.err(
        ValidationFailure('Choose an account to receive into'),
      );
    }
    final account = await _db
        .customSelect(
          'SELECT currency_code FROM accounts '
          'WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(accountId)],
        )
        .getSingleOrNull();
    if (account == null) {
      return const Result.err(
        ValidationFailure('The account no longer exists'),
      );
    }
    final currency = schedule.read<String>('currency_code');
    if (account.read<String>('currency_code') != currency) {
      return Result.err(
        ValidationFailure('Receive into an account in $currency'),
      );
    }
    try {
      return await _db.transaction(() async {
        final created = await _transactions.create(
          TransactionInput(
            title: schedule.read<String>('name'),
            type: TxType.income,
            occurredOn: input.receivedOn,
            accountId: accountId,
            categoryId: schedule.readNullable<String>('category_id'),
            notes: _blankToNull(input.notes),
            manualAmountMinor: input.amountMinor,
          ),
        );
        if (created is Err<String>) throw _Abort(created.failure);
        final transactionId = (created as Ok<String>).value;
        await _writeSchedule(
          input.scheduleId,
          schedule.read<int>('rev'),
          IncomeSchedulesCompanion(
            receivedOn: Value(formatIsoDate(input.receivedOn)),
            receivedAmountMinor: Value(input.amountMinor),
            transactionId: Value(transactionId),
          ),
        );
        return Result.ok(transactionId);
      });
    } on _Abort catch (abort) {
      return Result.err(abort.failure);
    }
  }

  /// Takes a receipt back: the income transaction it created is removed and
  /// the due date is expected again.
  Future<Result<void>> undoReceived(String scheduleId) async {
    final row = await _liveSchedule(scheduleId);
    final transactionId = row?.readNullable<String>('transaction_id');
    if (row == null || transactionId == null) {
      return const Result.err(NotFoundFailure('That receipt no longer exists'));
    }
    try {
      return await _db.transaction(() async {
        await _writeSchedule(
          scheduleId,
          row.read<int>('rev'),
          const IncomeSchedulesCompanion(
            receivedOn: Value(null),
            receivedAmountMinor: Value(null),
            transactionId: Value(null),
          ),
        );
        final removed = await _transactions.softDelete(transactionId);
        if (removed is Err<void>) throw _Abort(removed.failure);
        return const Result.ok(null);
      });
    } on _Abort catch (abort) {
      return Result.err(abort.failure);
    }
  }

  // --------------------------------------------------------------- helpers

  IncomeItem _itemFromRow(QueryRow row) {
    final unit = row.readNullable<String>('base_unit');
    final rule = unit == null
        ? const RecurrenceRule.oneTime()
        : RecurrenceRule(
            unit: RecurrenceUnit.fromDb(unit),
            interval: row.read<int>('interval_count'),
            byMonthDay: row.readNullable<int>('by_month_day'),
            byWeekday: row.readNullable<int>('by_weekday'),
            occurrenceCount: row.readNullable<int>('occurrence_count'),
            untilDate: row.readNullable<String>('until_date'),
          );
    final end = row.readNullable<String>('end_date');
    final next = row.readNullable<String>('next_due');
    return IncomeItem(
      id: row.read<String>('id'),
      name: row.read<String>('name'),
      expectedAmountMinor: row.read<int>('expected_amount_minor'),
      currencyCode: row.read<String>('currency_code'),
      frequency: CommitmentFrequency.fromDb(row.read<String>('frequency')),
      rule: rule,
      startDate: parseIsoDate(row.read<String>('start_date')),
      endDate: end == null ? null : parseIsoDate(end),
      accountId: row.readNullable<String>('account_id'),
      accountName: row.readNullable<String>('account_name'),
      categoryId: row.readNullable<String>('category_id'),
      note: row.readNullable<String>('note'),
      isSalary: row.read<int>('is_salary') == 1,
      isActive: row.read<int>('is_active') == 1,
      nextDue: next == null ? null : parseIsoDate(next),
    );
  }

  IncomeDue _dueFromRow(QueryRow row) {
    final receivedOn = row.readNullable<String>('received_on');
    return IncomeDue(
      id: row.read<String>('id'),
      incomeId: row.read<String>('income_id'),
      dueDate: parseIsoDate(row.read<String>('due_date')),
      expectedAmountMinor: row.read<int>('expected_amount_minor'),
      skipped: row.read<int>('skipped') == 1,
      receivedOn: receivedOn == null ? null : parseIsoDate(receivedOn),
      receivedAmountMinor: row.readNullable<int>('received_amount_minor'),
      transactionId: row.readNullable<String>('transaction_id'),
    );
  }

  DateTime _horizon(DateTime? end, DateTime today) {
    final horizon = scheduleHorizon(today);
    if (end != null && dateOnly(end).isBefore(horizon)) return dateOnly(end);
    return horizon;
  }

  /// Inserts the rolling-window due dates that do not exist yet. Dates
  /// before [notBefore] (when given) are left out.
  Future<int> _insertMissing(
    String incomeId, {
    required RecurrenceRule rule,
    required DateTime start,
    required DateTime? end,
    required int amountMinor,
    required DateTime today,
    required DateTime? notBefore,
  }) async {
    final existingRows = await _db
        .customSelect(
          'SELECT due_date FROM income_schedules '
          'WHERE income_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(incomeId)],
        )
        .get();
    final existing = {for (final r in existingRows) r.read<String>('due_date')};
    final missing = missingScheduleDates(
      rule,
      start: start,
      today: today,
      existing: existing,
      end: end,
    );
    var added = 0;
    for (final date in missing) {
      if (notBefore != null && date.isBefore(dateOnly(notBefore))) continue;
      await _db
          .into(_db.incomeSchedules)
          .insert(
            IncomeSchedulesCompanion(
              id: Value(newId()),
              incomeId: Value(incomeId),
              dueDate: Value(formatIsoDate(date)),
              expectedAmountMinor: Value(amountMinor),
            ),
          );
      added++;
    }
    return added;
  }

  Future<void> _writeSchedule(
    String id,
    int rev,
    IncomeSchedulesCompanion changes,
  ) => (_db.update(_db.incomeSchedules)..where((s) => s.id.equals(id))).write(
    changes.copyWith(updatedAt: Value(nowUtcMillis()), rev: Value(rev + 1)),
  );

  RecurrenceRulesCompanion _ruleCompanion(
    String id,
    RecurrenceRule rule, {
    bool forUpdate = false,
  }) => RecurrenceRulesCompanion(
    id: forUpdate ? const Value.absent() : Value(id),
    baseUnit: Value(rule.unit.dbName),
    intervalCount: Value(rule.interval),
    byMonthDay: Value(rule.byMonthDay),
    byWeekday: Value(rule.byWeekday),
    occurrenceCount: Value(rule.occurrenceCount),
    untilDate: Value(rule.untilDate),
  );

  /// Validates [input]; the value is the currency, taken from the account.
  Future<Result<String>> _check(IncomeInput input) async {
    final name = input.name.trim();
    if (name.isEmpty) {
      return const Result.err(ValidationFailure('Enter a name'));
    }
    if (name.length > 120) {
      return const Result.err(
        ValidationFailure('The name can be at most 120 characters'),
      );
    }
    if (input.expectedAmountMinor <= 0) {
      return const Result.err(ValidationFailure('Enter an amount above zero'));
    }
    final start = dateOnly(input.startDate);
    if (input.endDate != null && dateOnly(input.endDate!).isBefore(start)) {
      return const Result.err(
        ValidationFailure('The end date cannot be before the start date'),
      );
    }
    final untilIso = input.rule.untilDate;
    if (untilIso != null) {
      final DateTime until;
      try {
        until = parseIsoDate(untilIso);
      } on FormatException {
        return const Result.err(ValidationFailure('The until date is invalid'));
      }
      if (until.isBefore(start)) {
        return const Result.err(
          ValidationFailure('The until date cannot be before the start date'),
        );
      }
    }
    if ((input.frequency == CommitmentFrequency.oneTime) !=
        (input.rule.unit == RecurrenceUnit.oneTime)) {
      return const Result.err(
        ValidationFailure('The frequency does not match the repeat rule'),
      );
    }
    if (input.categoryId != null) {
      final row = await _db
          .customSelect(
            'SELECT kind FROM categories WHERE id = ? AND deleted_at IS NULL',
            variables: [Variable.withString(input.categoryId!)],
          )
          .getSingleOrNull();
      if (row == null) {
        return const Result.err(
          ValidationFailure('The chosen category no longer exists'),
        );
      }
      if (row.read<String>('kind') != 'income') {
        return const Result.err(ValidationFailure('Choose an income category'));
      }
    }
    final account = await _db
        .customSelect(
          'SELECT currency_code FROM accounts '
          'WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(input.accountId)],
        )
        .getSingleOrNull();
    if (account == null) {
      return const Result.err(
        ValidationFailure('Choose an account to receive into'),
      );
    }
    return Result.ok(account.read<String>('currency_code'));
  }

  Future<QueryRow?> _liveIncomeRow(String id) => _db
      .customSelect(
        'SELECT id, recurrence_rule_id, rev FROM recurring_incomes '
        'WHERE id = ? AND deleted_at IS NULL',
        variables: [Variable.withString(id)],
      )
      .getSingleOrNull();

  Future<QueryRow?> _liveSchedule(String id) => _db
      .customSelect(
        'SELECT s.id, s.income_id, s.skipped, s.transaction_id, s.rev, '
        'i.name, i.category_id, i.account_id, i.currency_code '
        'FROM income_schedules s '
        'JOIN recurring_incomes i ON i.id = s.income_id '
        'WHERE s.id = ? AND s.deleted_at IS NULL AND i.deleted_at IS NULL',
        variables: [Variable.withString(id)],
      )
      .getSingleOrNull();

  static String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

final incomeRepositoryProvider = Provider<IncomeRepository>(
  (ref) => IncomeRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
    ref.watch(transactionRepositoryProvider),
  ),
);

final incomeListProvider = StreamProvider<List<IncomeItem>>(
  (ref) => ref.watch(incomeRepositoryProvider).watchList(),
);

final incomeDetailProvider = StreamProvider.family<IncomeDetail?, String>(
  (ref, id) => ref.watch(incomeRepositoryProvider).watchDetail(id),
);

final expectedIncomeProvider = StreamProvider<List<ExpectedIncome>>((ref) {
  final month = firstOfMonth(DateTime.now());
  return ref.watch(incomeRepositoryProvider).watchExpectedForMonth(month);
});
