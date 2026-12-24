import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart'
    hide RecurrenceRule;
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/planner/domain/plan_calculator.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';

/// Thrown inside a database transaction to roll it back with a [Failure].
class _Abort implements Exception {
  const _Abort(this.failure);
  final Failure failure;
}

class _Checked {
  const _Checked({required this.currencyCode});
  final String currencyCode;
}

const String _paidSubquery =
    '(SELECT COALESCE(SUM(p.amount_minor), 0) FROM commitment_payments p '
    ' WHERE p.schedule_id = s.id AND p.deleted_at IS NULL)';

/// Commitments, their schedule rows and the payments against them.
///
/// Rules this class keeps:
/// * Paying creates exactly one expense and one payment row in a single
///   database transaction; if either fails, neither is kept.
/// * Editing a commitment changes only future unpaid rows. Rows that have a
///   payment, are skipped, or are already past due are never rewritten.
/// * Money amounts and notes never appear in failure messages.
class CommitmentRepository {
  CommitmentRepository(this._db, this._profiles, this._transactions);

  final AppDatabase _db;
  final ProfileRepository _profiles;
  final TransactionRepository _transactions;

  static const _service = RecurrenceService();

  // ---------------------------------------------------------------- reading

  Stream<List<LedgerCommitment>> watchList() => _db
      .customSelect(
        'SELECT 1 AS commitment_list',
        readsFrom: {
          _db.commitments,
          _db.commitmentSchedules,
          _db.commitmentPayments,
          _db.recurrenceRules,
          _db.categories,
          _db.accounts,
        },
      )
      .watch()
      .asyncMap((_) => getList());

  Future<List<LedgerCommitment>> getList() async {
    final rows = await _db
        .customSelect(
          '$_commitmentSelect WHERE c.deleted_at IS NULL '
          'ORDER BY c.is_active DESC, next_due IS NULL, next_due, c.name',
        )
        .get();
    return [for (final row in rows) _commitmentFromRow(row)];
  }

  Stream<CommitmentDetail?> watchDetail(String id) => _db
      .customSelect(
        'SELECT 1 AS commitment_detail',
        readsFrom: {
          _db.commitments,
          _db.commitmentSchedules,
          _db.commitmentPayments,
          _db.recurrenceRules,
          _db.categories,
          _db.accounts,
        },
      )
      .watch()
      .asyncMap((_) => get(id));

  Future<CommitmentDetail?> get(String id) async {
    final row = await _db
        .customSelect(
          '$_commitmentSelect WHERE c.id = ? AND c.deleted_at IS NULL',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final scheduleRows = await _db
        .customSelect(
          'SELECT s.id, s.commitment_id, s.due_date, s.expected_amount_minor, '
          's.skipped, $_paidSubquery AS paid '
          'FROM commitment_schedules s '
          'WHERE s.commitment_id = ? AND s.deleted_at IS NULL '
          'ORDER BY s.due_date',
          variables: [Variable.withString(id)],
        )
        .get();
    final paymentRows = await _db
        .customSelect(
          'SELECT p.id, p.schedule_id, p.paid_on, p.amount_minor, '
          'p.transaction_id FROM commitment_payments p '
          'JOIN commitment_schedules s ON s.id = p.schedule_id '
          'WHERE s.commitment_id = ? AND p.deleted_at IS NULL '
          'ORDER BY p.paid_on, p.created_at',
          variables: [Variable.withString(id)],
        )
        .get();
    final payments = <String, List<PaymentItem>>{};
    for (final p in paymentRows) {
      final item = PaymentItem(
        id: p.read<String>('id'),
        scheduleId: p.read<String>('schedule_id'),
        paidOn: parseIsoDate(p.read<String>('paid_on')),
        amountMinor: p.read<int>('amount_minor'),
        transactionId: p.read<String>('transaction_id'),
      );
      payments.putIfAbsent(item.scheduleId, () => []).add(item);
    }
    return CommitmentDetail(
      commitment: _commitmentFromRow(row),
      schedules: [
        for (final s in scheduleRows)
          ScheduleItem(
            id: s.read<String>('id'),
            commitmentId: s.read<String>('commitment_id'),
            dueDate: parseIsoDate(s.read<String>('due_date')),
            expectedMinor: s.read<int>('expected_amount_minor'),
            skipped: s.read<int>('skipped') == 1,
            paidMinor: s.read<int>('paid'),
            payments: payments[s.read<String>('id')] ?? const [],
          ),
      ],
    );
  }

  static const String _commitmentSelect =
      'SELECT c.id, c.name, c.category_id, c.description, '
      'c.expected_amount_minor, c.currency_code, c.frequency, c.start_date, '
      'c.end_date, c.account_id, c.provider, c.payment_method, c.is_active, '
      'c.reminder_json, r.base_unit, r.interval_count, r.by_month_day, '
      'r.by_weekday, r.occurrence_count, r.until_date, '
      'cat.name AS category_name, a.name AS account_name, '
      '(SELECT s.due_date FROM commitment_schedules s '
      ' WHERE s.commitment_id = c.id AND s.deleted_at IS NULL '
      '  AND s.skipped = 0 '
      '  AND s.expected_amount_minor > $_paidSubquery '
      ' ORDER BY s.due_date LIMIT 1) AS next_due '
      'FROM commitments c '
      'LEFT JOIN recurrence_rules r ON r.id = c.recurrence_rule_id '
      'LEFT JOIN categories cat ON cat.id = c.category_id '
      'LEFT JOIN accounts a ON a.id = c.account_id';

  LedgerCommitment _commitmentFromRow(QueryRow row) {
    final nextDue = row.readNullable<String>('next_due');
    final endDate = row.readNullable<String>('end_date');
    return LedgerCommitment(
      id: row.read<String>('id'),
      name: row.read<String>('name'),
      expectedAmountMinor: row.read<int>('expected_amount_minor'),
      currencyCode: row.read<String>('currency_code'),
      frequency: CommitmentFrequency.fromDb(row.read<String>('frequency')),
      rule: _ruleFromRow(row),
      startDate: parseIsoDate(row.read<String>('start_date')),
      endDate: endDate == null ? null : parseIsoDate(endDate),
      isActive: row.read<int>('is_active') == 1,
      categoryId: row.readNullable<String>('category_id'),
      categoryName: row.readNullable<String>('category_name'),
      accountId: row.readNullable<String>('account_id'),
      accountName: row.readNullable<String>('account_name'),
      description: row.readNullable<String>('description'),
      provider: row.readNullable<String>('provider'),
      paymentMethod: row.readNullable<String>('payment_method'),
      reminderJson: row.readNullable<String>('reminder_json'),
      nextDueDate: nextDue == null ? null : parseIsoDate(nextDue),
    );
  }

  RecurrenceRule _ruleFromRow(QueryRow row) {
    final unit = row.readNullable<String>('base_unit');
    if (unit == null) return const RecurrenceRule.oneTime();
    return RecurrenceRule(
      unit: RecurrenceUnit.fromDb(unit),
      interval: row.read<int>('interval_count'),
      byMonthDay: row.readNullable<int>('by_month_day'),
      byWeekday: row.readNullable<int>('by_weekday'),
      occurrenceCount: row.readNullable<int>('occurrence_count'),
      untilDate: row.readNullable<String>('until_date'),
    );
  }

  /// Due dates of active commitments between [from] and [to] (inclusive)
  /// that still need money: not skipped and not fully paid. These are the
  /// rows reminders are planned for.
  Future<List<ReminderCandidate>> reminderCandidates({
    required DateTime from,
    required DateTime to,
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT s.id AS schedule_id, s.commitment_id, s.due_date, c.name, '
          'c.reminder_json FROM commitment_schedules s '
          'JOIN commitments c ON c.id = s.commitment_id '
          'WHERE s.deleted_at IS NULL AND c.deleted_at IS NULL '
          'AND c.is_active = 1 AND s.skipped = 0 '
          'AND s.expected_amount_minor > $_paidSubquery '
          'AND s.due_date BETWEEN ? AND ? ORDER BY s.due_date, s.id',
          variables: [
            Variable.withString(formatIsoDate(from)),
            Variable.withString(formatIsoDate(to)),
          ],
        )
        .get();
    return [
      for (final row in rows)
        ReminderCandidate(
          scheduleId: row.read<String>('schedule_id'),
          commitmentId: row.read<String>('commitment_id'),
          commitmentName: row.read<String>('name'),
          dueDate: parseIsoDate(row.read<String>('due_date')),
          prefs: CommitmentReminderPrefs.fromJson(
            row.readNullable<String>('reminder_json'),
          ),
        ),
    ];
  }

  /// Unpaid due dates that are overdue or due within [withinDays] days of
  /// [today], oldest first, at most [limit]. Skipped rows, fully paid rows and
  /// inactive or deleted commitments are left out. A part-paid row shows what
  /// is still to pay.
  Future<List<DueSoonItem>> dueSoon({
    required DateTime today,
    int withinDays = 14,
    int limit = 5,
  }) async {
    final last = DateTime(today.year, today.month, today.day + withinDays);
    final rows = await _db
        .customSelect(
          'SELECT s.id AS schedule_id, s.commitment_id, s.due_date, '
          's.expected_amount_minor, $_paidSubquery AS paid, c.name, '
          'c.currency_code FROM commitment_schedules s '
          'JOIN commitments c ON c.id = s.commitment_id '
          'WHERE s.deleted_at IS NULL AND c.deleted_at IS NULL '
          'AND c.is_active = 1 AND s.skipped = 0 '
          'AND s.expected_amount_minor > $_paidSubquery '
          'AND s.due_date <= ? ORDER BY s.due_date, c.name, s.id LIMIT ?',
          variables: [
            Variable.withString(formatIsoDate(last)),
            Variable.withInt(limit),
          ],
        )
        .get();
    return [
      for (final row in rows)
        () {
          final due = parseIsoDate(row.read<String>('due_date'));
          final expected = row.read<int>('expected_amount_minor');
          final paid = row.read<int>('paid');
          return DueSoonItem(
            scheduleId: row.read<String>('schedule_id'),
            commitmentId: row.read<String>('commitment_id'),
            name: row.read<String>('name'),
            currencyCode: row.read<String>('currency_code'),
            dueDate: due,
            outstandingMinor: outstandingMinor(
              expectedMinor: expected,
              paidMinor: paid,
            ),
            status: deriveScheduleStatus(
              skipped: false,
              expectedMinor: expected,
              paidMinor: paid,
              dueDate: due,
              today: today,
            ),
          );
        }(),
    ];
  }

  Stream<List<DueSoonItem>> watchDueSoon({
    required DateTime Function() clock,
    int withinDays = 14,
    int limit = 5,
  }) => _db
      .customSelect(
        'SELECT 1 AS commitment_upcoming',
        readsFrom: {
          _db.commitments,
          _db.commitmentSchedules,
          _db.commitmentPayments,
        },
      )
      .watch()
      .asyncMap(
        (_) => dueSoon(today: clock(), withinDays: withinDays, limit: limit),
      );

  /// Unpaid due dates falling in [month] (a part-paid row counts what is
  /// still to pay), for the monthly plan. Rows in another currency are
  /// flagged rather than converted.
  Future<List<PlannedCommitment>> plannedForMonth(DateTime month) async {
    final first = firstOfMonth(month);
    final currency = await _profiles.defaultCurrency();
    final rows = await _db
        .customSelect(
          'SELECT s.commitment_id, s.due_date, s.expected_amount_minor, '
          '$_paidSubquery AS paid, c.name, c.currency_code '
          'FROM commitment_schedules s '
          'JOIN commitments c ON c.id = s.commitment_id '
          'WHERE s.deleted_at IS NULL AND c.deleted_at IS NULL '
          'AND c.is_active = 1 AND s.skipped = 0 '
          'AND s.expected_amount_minor > $_paidSubquery '
          'AND s.due_date >= ? AND s.due_date < ? ORDER BY s.due_date, c.name',
          variables: [
            Variable.withString(formatIsoDate(first)),
            Variable.withString(formatIsoDate(firstOfNextMonth(first))),
          ],
        )
        .get();
    return [
      for (final row in rows)
        PlannedCommitment(
          commitmentId: row.read<String>('commitment_id'),
          name: row.read<String>('name'),
          dueDate: parseIsoDate(row.read<String>('due_date')),
          outstandingMinor: outstandingMinor(
            expectedMinor: row.read<int>('expected_amount_minor'),
            paidMinor: row.read<int>('paid'),
          ),
          inDefaultCurrency: row.read<String>('currency_code') == currency,
        ),
    ];
  }

  /// What was paid, in the default currency, against due dates that fall in
  /// [month]: the base value of the expenses those payments created.
  Future<int> paidForMonth(DateTime month) async {
    final first = firstOfMonth(month);
    final row = await _db
        .customSelect(
          'SELECT COALESCE(SUM(t.base_amount_minor), 0) AS total '
          'FROM commitment_payments p '
          'JOIN commitment_schedules s ON s.id = p.schedule_id '
          'JOIN transactions t ON t.id = p.transaction_id '
          'WHERE p.deleted_at IS NULL AND s.deleted_at IS NULL '
          'AND t.deleted_at IS NULL AND s.skipped = 0 '
          'AND s.due_date >= ? AND s.due_date < ?',
          variables: [
            Variable.withString(formatIsoDate(first)),
            Variable.withString(formatIsoDate(firstOfNextMonth(first))),
          ],
        )
        .getSingle();
    return row.read<int>('total');
  }

  // ------------------------------------------------------------ commitments

  Future<Result<String>> create(
    CommitmentInput input, {
    required DateTime today,
  }) async {
    final checked = await _check(input);
    if (checked is Err<_Checked>) return Result.err(checked.failure);
    final currency = (checked as Ok<_Checked>).value.currencyCode;
    final id = newId();
    final ruleId = newId();
    await _db.transaction(() async {
      await _db
          .into(_db.recurrenceRules)
          .insert(_ruleCompanion(ruleId, input.rule));
      await _db
          .into(_db.commitments)
          .insert(
            CommitmentsCompanion(
              id: Value(id),
              name: Value(input.name.trim()),
              categoryId: Value(input.categoryId),
              description: Value(_blankToNull(input.description)),
              expectedAmountMinor: Value(input.expectedAmountMinor),
              currencyCode: Value(currency),
              frequency: Value(input.frequency.dbName),
              recurrenceRuleId: Value(ruleId),
              startDate: Value(formatIsoDate(input.startDate)),
              endDate: Value(
                input.endDate == null ? null : formatIsoDate(input.endDate!),
              ),
              dueDay: Value(input.rule.byMonthDay),
              accountId: Value(input.accountId),
              provider: Value(_blankToNull(input.provider)),
              paymentMethod: Value(_blankToNull(input.paymentMethod)),
              reminderJson: Value(input.reminderJson),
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

  /// Applies [input] to the commitment and brings its schedule in line.
  ///
  /// Rows that have no payment and are not skipped follow the change: they are
  /// removed when the new start date, end date or rule no longer produces
  /// their date (also overdue ones), and dates the new start date adds are
  /// created (also past ones, which then show as overdue). A new amount only
  /// reaches rows due today or later. Paid and skipped rows stay as they are.
  Future<Result<void>> update(
    String id,
    CommitmentInput input, {
    required DateTime today,
  }) async {
    final existing = await _liveCommitmentRow(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That commitment no longer exists'),
      );
    }
    final checked = await _check(input);
    if (checked is Err<_Checked>) return Result.err(checked.failure);
    final currency = (checked as Ok<_Checked>).value.currencyCode;
    if (currency != existing.read<String>('currency_code')) {
      final paid = await _db
          .customSelect(
            'SELECT COUNT(*) AS c FROM commitment_payments p '
            'JOIN commitment_schedules s ON s.id = p.schedule_id '
            'WHERE s.commitment_id = ? AND p.deleted_at IS NULL',
            variables: [Variable.withString(id)],
          )
          .getSingle();
      if (paid.read<int>('c') > 0) {
        return const Result.err(
          ConflictFailure(
            'The currency cannot change after payments were recorded',
          ),
        );
      }
    }

    final todayIso = formatIsoDate(today);
    await _db.transaction(() async {
      final now = nowUtcMillis();
      final ruleId = existing.readNullable<String>('recurrence_rule_id');
      if (ruleId == null) {
        final newRuleId = newId();
        await _db
            .into(_db.recurrenceRules)
            .insert(_ruleCompanion(newRuleId, input.rule));
        await _setRuleId(id, newRuleId);
      } else {
        await (_db.update(
          _db.recurrenceRules,
        )..where((r) => r.id.equals(ruleId))).write(
          _ruleCompanion(
            ruleId,
            input.rule,
            forUpdate: true,
          ).copyWith(updatedAt: Value(now)),
        );
      }
      await (_db.update(_db.commitments)..where((c) => c.id.equals(id))).write(
        CommitmentsCompanion(
          name: Value(input.name.trim()),
          categoryId: Value(input.categoryId),
          description: Value(_blankToNull(input.description)),
          expectedAmountMinor: Value(input.expectedAmountMinor),
          currencyCode: Value(currency),
          frequency: Value(input.frequency.dbName),
          startDate: Value(formatIsoDate(input.startDate)),
          endDate: Value(
            input.endDate == null ? null : formatIsoDate(input.endDate!),
          ),
          dueDay: Value(input.rule.byMonthDay),
          accountId: Value(input.accountId),
          provider: Value(_blankToNull(input.provider)),
          paymentMethod: Value(_blankToNull(input.paymentMethod)),
          reminderJson: Value(input.reminderJson),
          updatedAt: Value(now),
          rev: Value(existing.read<int>('rev') + 1),
        ),
      );

      final horizon = _horizon(input.endDate, today);
      final wanted = {
        for (final d in _service.expand(
          input.rule,
          start: input.startDate,
          to: horizon,
        ))
          formatIsoDate(d),
      };
      final rows = await _db
          .customSelect(
            'SELECT s.id, s.due_date, s.expected_amount_minor, s.skipped, s.rev, '
            '$_paidSubquery AS paid FROM commitment_schedules s '
            'WHERE s.commitment_id = ? AND s.deleted_at IS NULL',
            variables: [Variable.withString(id)],
          )
          .get();
      for (final row in rows) {
        final due = row.read<String>('due_date');
        final untouched =
            row.read<int>('paid') == 0 && row.read<int>('skipped') == 0;
        if (!untouched) continue;
        final rowId = row.read<String>('id');
        final rev = row.read<int>('rev') + 1;
        if (!wanted.contains(due)) {
          await (_db.update(
            _db.commitmentSchedules,
          )..where((s) => s.id.equals(rowId))).write(
            CommitmentSchedulesCompanion(
              deletedAt: Value(now),
              updatedAt: Value(now),
              rev: Value(rev),
            ),
          );
        } else if (due.compareTo(todayIso) >= 0 &&
            row.read<int>('expected_amount_minor') !=
                input.expectedAmountMinor) {
          await (_db.update(
            _db.commitmentSchedules,
          )..where((s) => s.id.equals(rowId))).write(
            CommitmentSchedulesCompanion(
              expectedAmountMinor: Value(input.expectedAmountMinor),
              updatedAt: Value(now),
              rev: Value(rev),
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
    final existing = await _liveCommitmentRow(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That commitment no longer exists'),
      );
    }
    await (_db.update(_db.commitments)..where((c) => c.id.equals(id))).write(
      CommitmentsCompanion(
        isActive: Value(active),
        updatedAt: Value(nowUtcMillis()),
        rev: Value(existing.read<int>('rev') + 1),
      ),
    );
    return const Result.ok(null);
  }

  /// Soft delete. The commitment, its schedule rows and its payment links go
  /// together; the expenses those payments created are kept as ordinary
  /// transactions. [restore] brings back exactly what this removed.
  Future<Result<void>> softDelete(String id) async {
    final existing = await _liveCommitmentRow(id);
    if (existing == null) {
      return const Result.err(
        NotFoundFailure('That commitment no longer exists'),
      );
    }
    final now = nowUtcMillis();
    await _db.transaction(() async {
      for (final table in const [
        'commitment_payments',
        'commitment_schedules',
      ]) {
        final where = table == 'commitment_payments'
            ? 'schedule_id IN (SELECT id FROM commitment_schedules '
                  'WHERE commitment_id = ?)'
            : 'commitment_id = ?';
        await _db.customUpdate(
          'UPDATE $table SET deleted_at = ?, updated_at = ?, rev = rev + 1 '
          'WHERE $where AND deleted_at IS NULL',
          variables: [
            Variable.withInt(now),
            Variable.withInt(now),
            Variable.withString(id),
          ],
          updates: {
            if (table == 'commitment_payments') _db.commitmentPayments,
            if (table == 'commitment_schedules') _db.commitmentSchedules,
          },
        );
      }
      await (_db.update(_db.commitments)..where((c) => c.id.equals(id))).write(
        CommitmentsCompanion(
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
          'SELECT deleted_at, rev FROM commitments '
          'WHERE id = ? AND deleted_at IS NOT NULL',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    if (row == null) {
      return const Result.err(
        NotFoundFailure('That commitment cannot be restored'),
      );
    }
    final stamp = row.read<int>('deleted_at');
    final now = nowUtcMillis();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE commitment_schedules SET deleted_at = NULL, updated_at = ?, '
        'rev = rev + 1 WHERE commitment_id = ? AND deleted_at = ?',
        variables: [
          Variable.withInt(now),
          Variable.withString(id),
          Variable.withInt(stamp),
        ],
        updates: {_db.commitmentSchedules},
      );
      await _db.customUpdate(
        'UPDATE commitment_payments SET deleted_at = NULL, updated_at = ?, '
        'rev = rev + 1 WHERE deleted_at = ? AND schedule_id IN '
        '(SELECT id FROM commitment_schedules WHERE commitment_id = ?)',
        variables: [
          Variable.withInt(now),
          Variable.withInt(stamp),
          Variable.withString(id),
        ],
        updates: {_db.commitmentPayments},
      );
      await (_db.update(_db.commitments)..where((c) => c.id.equals(id))).write(
        CommitmentsCompanion(
          deletedAt: const Value(null),
          updatedAt: Value(now),
          rev: Value(row.read<int>('rev') + 1),
        ),
      );
    });
    return const Result.ok(null);
  }

  // -------------------------------------------------------------- schedule

  /// Adds the schedule rows that are due to exist (the rolling 12 months) for
  /// every active commitment. Safe to run at every start; returns how many
  /// rows it added.
  Future<int> extendSchedules({required DateTime today}) async {
    final rows = await _db
        .customSelect(
          '$_commitmentSelect WHERE c.deleted_at IS NULL AND c.is_active = 1',
        )
        .get();
    var added = 0;
    await _db.transaction(() async {
      for (final row in rows) {
        final commitment = _commitmentFromRow(row);
        added += await _insertMissing(
          commitment.id,
          rule: commitment.rule,
          start: commitment.startDate,
          end: commitment.endDate,
          amountMinor: commitment.expectedAmountMinor,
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
    if (skipped && row.read<int>('paid') > 0) {
      return const Result.err(
        ConflictFailure('A due date with payments cannot be skipped'),
      );
    }
    await _writeSchedule(
      scheduleId,
      row,
      CommitmentSchedulesCompanion(skipped: Value(skipped)),
    );
    return const Result.ok(null);
  }

  Future<Result<void>> adjustDueDate(
    String scheduleId,
    DateTime newDate,
  ) async {
    final row = await _liveSchedule(scheduleId);
    if (row == null) {
      return const Result.err(
        NotFoundFailure('That due date no longer exists'),
      );
    }
    if (row.read<int>('paid') > 0) {
      return const Result.err(
        ConflictFailure('A due date with payments cannot be moved'),
      );
    }
    final iso = formatIsoDate(newDate);
    final clash = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM commitment_schedules WHERE commitment_id = ? '
          'AND due_date = ? AND id <> ? AND deleted_at IS NULL',
          variables: [
            Variable.withString(row.read<String>('commitment_id')),
            Variable.withString(iso),
            Variable.withString(scheduleId),
          ],
        )
        .getSingle();
    if (clash.read<int>('c') > 0) {
      return const Result.err(
        ConflictFailure('This commitment already has a due date on that day'),
      );
    }
    await _writeSchedule(
      scheduleId,
      row,
      CommitmentSchedulesCompanion(dueDate: Value(iso)),
    );
    return const Result.ok(null);
  }

  Future<Result<void>> setScheduleAmount(
    String scheduleId,
    int amountMinor,
  ) async {
    if (amountMinor <= 0) {
      return const Result.err(ValidationFailure('Enter an amount above zero'));
    }
    final row = await _liveSchedule(scheduleId);
    if (row == null) {
      return const Result.err(
        NotFoundFailure('That due date no longer exists'),
      );
    }
    if (row.read<int>('paid') > 0) {
      return const Result.err(
        ConflictFailure('A due date with payments cannot be changed'),
      );
    }
    await _writeSchedule(
      scheduleId,
      row,
      CommitmentSchedulesCompanion(expectedAmountMinor: Value(amountMinor)),
    );
    return const Result.ok(null);
  }

  // -------------------------------------------------------------- payments

  /// Records a payment: one expense transaction and one payment row, in one
  /// database transaction. Partial payments are simply several of these.
  Future<Result<String>> markPaid(PaymentInput input) async {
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
    final paid = schedule.read<int>('paid');
    final expected = schedule.read<int>('expected_amount_minor');
    if (paid >= expected) {
      return const Result.err(ConflictFailure('This due date is already paid'));
    }
    final commitmentRow = await _liveCommitmentRow(
      schedule.read<String>('commitment_id'),
    );
    if (commitmentRow == null) {
      return const Result.err(
        NotFoundFailure('That commitment no longer exists'),
      );
    }
    final accountId =
        input.accountId ?? commitmentRow.readNullable<String>('account_id');
    if (accountId == null) {
      return const Result.err(
        ValidationFailure('Choose an account to pay from'),
      );
    }
    final account = await _liveAccount(accountId);
    if (account == null) {
      return const Result.err(
        ValidationFailure('The account no longer exists'),
      );
    }
    final currency = commitmentRow.read<String>('currency_code');
    if (account.read<String>('currency_code') != currency) {
      return Result.err(ValidationFailure('Pay from an account in $currency'));
    }
    final paidOn = formatIsoDate(input.paidOn);
    final duplicate = await _db
        .customSelect(
          'SELECT COUNT(*) AS c FROM commitment_payments WHERE schedule_id = ? '
          'AND amount_minor = ? AND paid_on = ? AND deleted_at IS NULL',
          variables: [
            Variable.withString(input.scheduleId),
            Variable.withInt(input.amountMinor),
            Variable.withString(paidOn),
          ],
        )
        .getSingle();
    if (duplicate.read<int>('c') > 0) {
      return const Result.err(
        ConflictFailure('This payment is already recorded'),
      );
    }

    try {
      return await _db.transaction(() async {
        final created = await _transactions.create(
          TransactionInput(
            title: commitmentRow.read<String>('name'),
            type: TxType.expense,
            occurredOn: input.paidOn,
            accountId: accountId,
            categoryId: commitmentRow.readNullable<String>('category_id'),
            paymentMethod: commitmentRow.readNullable<String>('payment_method'),
            notes: _blankToNull(input.notes),
            manualAmountMinor: input.amountMinor,
          ),
        );
        if (created is Err<String>) throw _Abort(created.failure);
        final paymentId = newId();
        await _db
            .into(_db.commitmentPayments)
            .insert(
              CommitmentPaymentsCompanion(
                id: Value(paymentId),
                scheduleId: Value(input.scheduleId),
                paidOn: Value(paidOn),
                amountMinor: Value(input.amountMinor),
                transactionId: Value((created as Ok<String>).value),
              ),
            );
        return Result.ok(paymentId);
      });
    } on _Abort catch (abort) {
      return Result.err(abort.failure);
    }
  }

  /// Removes a payment and the expense it created, together.
  Future<Result<void>> undoPayment(String paymentId) async {
    final row = await _db
        .customSelect(
          'SELECT id, transaction_id, rev FROM commitment_payments '
          'WHERE id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(paymentId)],
        )
        .getSingleOrNull();
    if (row == null) {
      return const Result.err(NotFoundFailure('That payment no longer exists'));
    }
    try {
      return await _db.transaction(() async {
        final now = nowUtcMillis();
        await (_db.update(
          _db.commitmentPayments,
        )..where((p) => p.id.equals(paymentId))).write(
          CommitmentPaymentsCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
            rev: Value(row.read<int>('rev') + 1),
          ),
        );
        final removed = await _transactions.softDelete(
          row.read<String>('transaction_id'),
        );
        if (removed is Err<void>) throw _Abort(removed.failure);
        return const Result.ok(null);
      });
    } on _Abort catch (abort) {
      return Result.err(abort.failure);
    }
  }

  // --------------------------------------------------------------- helpers

  DateTime _horizon(DateTime? end, DateTime today) {
    final horizon = scheduleHorizon(today);
    if (end != null && dateOnly(end).isBefore(horizon)) return dateOnly(end);
    return horizon;
  }

  /// Inserts the rolling-window rows that do not exist yet. Dates before
  /// [notBefore] (when given) are left out.
  Future<int> _insertMissing(
    String commitmentId, {
    required RecurrenceRule rule,
    required DateTime start,
    required DateTime? end,
    required int amountMinor,
    required DateTime today,
    required DateTime? notBefore,
  }) async {
    final existingRows = await _db
        .customSelect(
          'SELECT due_date FROM commitment_schedules '
          'WHERE commitment_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(commitmentId)],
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
          .into(_db.commitmentSchedules)
          .insert(
            CommitmentSchedulesCompanion(
              id: Value(newId()),
              commitmentId: Value(commitmentId),
              dueDate: Value(formatIsoDate(date)),
              expectedAmountMinor: Value(amountMinor),
            ),
          );
      added++;
    }
    return added;
  }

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

  Future<void> _setRuleId(String commitmentId, String ruleId) =>
      (_db.update(_db.commitments)..where((c) => c.id.equals(commitmentId)))
          .write(CommitmentsCompanion(recurrenceRuleId: Value(ruleId)));

  Future<Result<_Checked>> _check(CommitmentInput input) async {
    if (input.name.trim().isEmpty) {
      return const Result.err(ValidationFailure('Enter a name'));
    }
    if (input.name.trim().length > 120) {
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
      final kind = CategoryKind.fromDb(row.read<String>('kind'));
      if (kind != CategoryKind.expense && kind != CategoryKind.commitment) {
        return const Result.err(
          ValidationFailure('That category does not fit a commitment'),
        );
      }
    }
    final String currency;
    if (input.accountId != null) {
      final account = await _liveAccount(input.accountId!);
      if (account == null) {
        return const Result.err(ValidationFailure('Choose an account'));
      }
      currency = account.read<String>('currency_code');
    } else {
      currency = await _profiles.defaultCurrency();
    }
    return Result.ok(_Checked(currencyCode: currency));
  }

  Future<QueryRow?> _liveAccount(String id) => _db
      .customSelect(
        'SELECT id, currency_code FROM accounts '
        'WHERE id = ? AND deleted_at IS NULL',
        variables: [Variable.withString(id)],
      )
      .getSingleOrNull();

  Future<QueryRow?> _liveCommitmentRow(String id) => _db
      .customSelect(
        'SELECT id, name, category_id, account_id, payment_method, '
        'currency_code, recurrence_rule_id, rev FROM commitments '
        'WHERE id = ? AND deleted_at IS NULL',
        variables: [Variable.withString(id)],
      )
      .getSingleOrNull();

  Future<QueryRow?> _liveSchedule(String id) => _db
      .customSelect(
        'SELECT s.id, s.commitment_id, s.due_date, s.expected_amount_minor, '
        's.skipped, s.rev, $_paidSubquery AS paid '
        'FROM commitment_schedules s WHERE s.id = ? AND s.deleted_at IS NULL',
        variables: [Variable.withString(id)],
      )
      .getSingleOrNull();

  Future<void> _writeSchedule(
    String id,
    QueryRow row,
    CommitmentSchedulesCompanion change,
  ) => (_db.update(_db.commitmentSchedules)..where((s) => s.id.equals(id)))
      .write(
        change.copyWith(
          updatedAt: Value(nowUtcMillis()),
          rev: Value(row.read<int>('rev') + 1),
        ),
      );
}

String? _blankToNull(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}
