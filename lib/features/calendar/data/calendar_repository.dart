import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/features/calendar/domain/calendar_models.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads what happens on each day, from three places in one query:
///
/// * commitment due dates that still need money (paid ones show as the
///   transaction the payment made, so nothing appears twice);
/// * income expected and not yet marked received (same reason);
/// * every transaction.
///
/// Skipped dates, and anything of a deleted or paused commitment or income,
/// are left out.
class CalendarRepository {
  CalendarRepository(this._db);

  final AppDatabase _db;

  /// Events from [from] to [to], both included, kept up to date.
  ///
  /// The dates go into the SQL text (they are formatted by us, never typed
  /// by a person), so each range is its own query and never shares a stream
  /// with another one.
  Stream<List<CalendarEvent>> watch({
    required DateTime from,
    required DateTime to,
    DateTime Function()? clock,
  }) {
    final a = formatIsoDate(from);
    final b = formatIsoDate(to);
    final sql =
        "SELECT 'commitment' AS kind, s.id AS id, s.commitment_id AS ref_id, "
        's.due_date AS day, c.name AS title, '
        's.expected_amount_minor AS amount, c.currency_code AS currency, '
        '(SELECT COALESCE(SUM(p.amount_minor), 0) FROM commitment_payments p '
        ' WHERE p.schedule_id = s.id AND p.deleted_at IS NULL) AS paid, '
        'NULL AS tx_type, NULL AS category_name, NULL AS category_color, '
        'NULL AS category_icon '
        'FROM commitment_schedules s '
        'JOIN commitments c ON c.id = s.commitment_id '
        'WHERE s.deleted_at IS NULL AND c.deleted_at IS NULL '
        'AND c.is_active = 1 AND s.skipped = 0 '
        "AND s.due_date BETWEEN '$a' AND '$b' "
        'AND s.expected_amount_minor > (SELECT COALESCE(SUM(p.amount_minor), 0) '
        ' FROM commitment_payments p '
        ' WHERE p.schedule_id = s.id AND p.deleted_at IS NULL) '
        'UNION ALL '
        "SELECT 'income', s.id, s.income_id, s.due_date, r.name, "
        's.expected_amount_minor, r.currency_code, 0, '
        'NULL, NULL, NULL, NULL '
        'FROM income_schedules s '
        'JOIN recurring_incomes r ON r.id = s.income_id '
        'WHERE s.deleted_at IS NULL AND r.deleted_at IS NULL '
        'AND r.is_active = 1 AND s.skipped = 0 AND s.received_on IS NULL '
        "AND s.due_date BETWEEN '$a' AND '$b' "
        'UNION ALL '
        "SELECT 'transaction', t.id, t.id, t.occurred_on, t.title, "
        't.amount_minor, t.currency_code, 0, t.tx_type, '
        'k.name, k.color_value, k.icon_key '
        'FROM transactions t '
        'LEFT JOIN categories k ON k.id = t.category_id '
        'WHERE t.deleted_at IS NULL '
        "AND t.occurred_on BETWEEN '$a' AND '$b' "
        'ORDER BY 4, 1, 5';
    final today = dateOnly((clock ?? DateTime.now)());
    return _db
        .customSelect(
          sql,
          readsFrom: {
            _db.commitmentSchedules,
            _db.commitmentPayments,
            _db.commitments,
            _db.incomeSchedules,
            _db.recurringIncomes,
            _db.transactions,
            _db.categories,
          },
        )
        .watch()
        .map((rows) => [for (final row in rows) _event(row, today)]);
  }

  CalendarEvent _event(QueryRow row, DateTime today) {
    final kindName = row.read<String>('kind');
    final date = parseIsoDate(row.read<String>('day'));
    final currency = row.read<String>('currency');
    final amount = Money(row.read<int>('amount'), currencyCode: currency);
    switch (kindName) {
      case 'commitment':
        final paid = row.read<int>('paid');
        return CalendarEvent(
          kind: CalendarEventKind.commitmentDue,
          id: row.read<String>('id'),
          refId: row.read<String>('ref_id'),
          date: date,
          title: row.read<String>('title'),
          amount: amount,
          paidMinor: paid,
          status: deriveScheduleStatus(
            skipped: false,
            expectedMinor: amount.minorUnits,
            paidMinor: paid,
            dueDate: date,
            today: today,
          ),
        );
      case 'income':
        return CalendarEvent(
          kind: CalendarEventKind.incomeExpected,
          id: row.read<String>('id'),
          refId: row.read<String>('ref_id'),
          date: date,
          title: row.read<String>('title'),
          amount: amount,
          status: deriveScheduleStatus(
            skipped: false,
            expectedMinor: amount.minorUnits,
            paidMinor: 0,
            dueDate: date,
            today: today,
          ),
        );
      default:
        final type = row.read<String>('tx_type');
        return CalendarEvent(
          kind: CalendarEventKind.transaction,
          id: row.read<String>('id'),
          refId: row.read<String>('ref_id'),
          date: date,
          title: row.read<String>('title'),
          amount: amount,
          txType: TxType.values.firstWhere(
            (t) => t.name == type,
            orElse: () => TxType.expense,
          ),
          categoryName: row.readNullable<String>('category_name'),
          categoryColor: row.readNullable<int>('category_color'),
          categoryIconKey: row.readNullable<String>('category_icon'),
        );
    }
  }
}

final calendarRepositoryProvider = Provider<CalendarRepository>(
  (ref) => CalendarRepository(ref.watch(appDatabaseProvider)),
);

/// The events of the month grid that contains [month] (any day of it).
final calendarEventsProvider = StreamProvider.autoDispose
    .family<List<CalendarEvent>, DateTime>((ref, month) {
      final days = calendarGridDays(month);
      return ref
          .watch(calendarRepositoryProvider)
          .watch(from: days.first, to: days.last);
    });
