import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/calendar/data/calendar_repository.dart';
import 'package:finance_planner/features/calendar/domain/calendar_models.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late CalendarRepository calendar;
  late CommitmentRepository commitments;
  late IncomeRepository incomes;
  final today = DateTime(2026, 12, 20);
  final from = DateTime(2026, 12, 1);
  final to = DateTime(2026, 12, 31);

  setUp(() async {
    env = await TestEnv.seeded();
    calendar = CalendarRepository(env.db);
    commitments = CommitmentRepository(env.db, env.profiles, env.transactions);
    incomes = IncomeRepository(env.db, env.profiles, env.transactions);
  });

  tearDown(() => env.close());

  Future<List<CalendarEvent>> events() =>
      calendar.watch(from: from, to: to, clock: () => today).first;

  Future<String> commitment({String name = 'Electricity'}) async => expectOk(
    await commitments.create(
      CommitmentInput(
        name: name,
        expectedAmountMinor: 15000,
        frequency: CommitmentFrequency.monthly,
        rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
        startDate: DateTime(2026, 12, 25),
        accountId: await env.accountId('Cash'),
        categoryId: await env.categoryId(
          'Subscriptions',
          CategoryKind.commitment,
        ),
      ),
      today: today,
    ),
  );

  Future<String> income() async => expectOk(
    await incomes.create(
      IncomeInput(
        name: 'Salary',
        expectedAmountMinor: 500000,
        frequency: CommitmentFrequency.monthly,
        rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
        startDate: DateTime(2026, 12, 25),
        accountId: await env.accountId('Cash'),
        categoryId: await env.categoryId('Salary', CategoryKind.income),
      ),
      today: today,
    ),
  );

  test('an empty month has no events', () async {
    expect(await events(), isEmpty);
  });

  test('an unpaid commitment due date is listed with its status', () async {
    await commitment();
    final list = await events();
    expect(list.length, 1);
    final e = list.single;
    expect(e.kind, CalendarEventKind.commitmentDue);
    expect(e.title, 'Electricity');
    expect(formatIsoDate(e.date), '2026-12-25');
    expect(e.amount.minorUnits, 15000);
    expect(e.status, ScheduleStatus.upcoming);
  });

  test('a due date before today is overdue', () async {
    await commitment();
    final later = await calendar
        .watch(from: from, to: to, clock: () => DateTime(2026, 12, 30))
        .first;
    expect(later.single.status, ScheduleStatus.overdue);
  });

  test('a paid commitment shows only as its transaction', () async {
    final id = await commitment();
    final due = (await commitments.get(id))!.schedules.first;
    expectOk(
      await commitments.markPaid(
        PaymentInput(
          scheduleId: due.id,
          amountMinor: 15000,
          paidOn: DateTime(2026, 12, 24),
        ),
      ),
    );
    final list = await events();
    expect(
      list.where((e) => e.kind == CalendarEventKind.commitmentDue),
      isEmpty,
    );
    final tx = list.single;
    expect(tx.kind, CalendarEventKind.transaction);
    expect(tx.txType, TxType.expense);
    expect(formatIsoDate(tx.date), '2026-12-24');
  });

  test('a part-paid commitment stays listed with what is left', () async {
    final id = await commitment();
    final due = (await commitments.get(id))!.schedules.first;
    expectOk(
      await commitments.markPaid(
        PaymentInput(
          scheduleId: due.id,
          amountMinor: 5000,
          paidOn: DateTime(2026, 12, 24),
        ),
      ),
    );
    final dues = (await events()).where(
      (e) => e.kind == CalendarEventKind.commitmentDue,
    );
    expect(dues.length, 1);
    expect(dues.single.outstanding.minorUnits, 10000);
  });

  test('expected income is listed until it is received', () async {
    final id = await income();
    var list = await events();
    expect(list.single.kind, CalendarEventKind.incomeExpected);
    expect(list.single.amount.minorUnits, 500000);

    final due = (await incomes.getDetail(id))!.dues.first;
    expectOk(
      await incomes.markReceived(
        ReceiptInput(
          scheduleId: due.id,
          amountMinor: 500000,
          receivedOn: DateTime(2026, 12, 25),
        ),
      ),
    );
    list = await events();
    expect(
      list.where((e) => e.kind == CalendarEventKind.incomeExpected),
      isEmpty,
    );
    expect(list.single.txType, TxType.income);
  });

  test('skipped dates and paused commitments are hidden', () async {
    final id = await commitment();
    final due = (await commitments.get(id))!.schedules.first;
    expectOk(await commitments.skip(due.id, skipped: true));
    expect(await events(), isEmpty);

    expectOk(await commitments.skip(due.id, skipped: false));
    expect((await events()).length, 1);
    expectOk(await commitments.setActive(id, active: false));
    expect(await events(), isEmpty);
  });

  test('deleted commitments and transactions are hidden', () async {
    final id = await commitment();
    expectOk(await commitments.softDelete(id));
    expect(await events(), isEmpty);

    final txId = expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'Lunch',
          type: TxType.expense,
          occurredOn: DateTime(2026, 12, 3),
          accountId: await env.accountId('Cash'),
          manualAmountMinor: 1200,
        ),
      ),
    );
    expect((await events()).length, 1);
    expectOk(await env.transactions.softDelete(txId));
    expect(await events(), isEmpty);
  });

  test('only the requested range is returned', () async {
    await env.transactions.create(
      TransactionInput(
        title: 'Lunch',
        type: TxType.expense,
        occurredOn: DateTime(2026, 11, 30),
        accountId: await env.accountId('Cash'),
        manualAmountMinor: 1200,
      ),
    );
    expect(await events(), isEmpty);
    final wider = await calendar
        .watch(from: DateTime(2026, 11, 30), to: to, clock: () => today)
        .first;
    expect(wider.length, 1);
  });
}
