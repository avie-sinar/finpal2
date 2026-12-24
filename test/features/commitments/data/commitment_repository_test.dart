import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late CommitmentRepository repo;
  final today = DateTime(2026, 12, 20);

  setUp(() async {
    env = await TestEnv.seeded();
    repo = CommitmentRepository(env.db, env.profiles, env.transactions);
  });

  tearDown(() => env.close());

  Future<CommitmentInput> input({
    String name = 'Electricity',
    int amount = 15000,
    CommitmentFrequency frequency = CommitmentFrequency.monthly,
    DateTime? start,
    DateTime? end,
    bool withAccount = true,
    bool withCategory = true,
    int? dueDay,
  }) async => CommitmentInput(
    name: name,
    expectedAmountMinor: amount,
    frequency: frequency,
    rule: RecurrenceRule.forFrequency(frequency, dueDay: dueDay),
    startDate: start ?? DateTime(2026, 12, 25),
    endDate: end,
    accountId: withAccount ? await env.accountId('Cash') : null,
    categoryId: withCategory
        ? await env.categoryId('Subscriptions', CategoryKind.commitment)
        : null,
  );

  Future<String> create([CommitmentInput? data]) async =>
      expectOk(await repo.create(data ?? await input(), today: today));

  Future<CommitmentDetail> detail(String id) async => (await repo.get(id))!;

  Future<int> count(String table, {bool live = true}) async {
    final row = await env.db
        .customSelect(
          'SELECT COUNT(*) AS c FROM $table'
          '${live ? ' WHERE deleted_at IS NULL' : ''}',
        )
        .getSingle();
    return row.read<int>('c');
  }

  group('create', () {
    test('stores the commitment and a year of schedule rows', () async {
      final id = await create();
      final d = await detail(id);
      expect(d.commitment.name, 'Electricity');
      expect(d.commitment.currencyCode, 'MYR');
      expect(d.commitment.frequency, CommitmentFrequency.monthly);
      expect(d.commitment.rule.unit, RecurrenceUnit.monthly);
      expect(d.commitment.categoryName, 'Subscriptions');
      expect(d.schedules, hasLength(12));
      expect(formatIsoDate(d.schedules.first.dueDate), '2026-12-25');
      expect(formatIsoDate(d.schedules.last.dueDate), '2027-11-25');
      expect(d.schedules.every((s) => s.expectedMinor == 15000), isTrue);
      expect(d.commitment.nextDueDate, DateTime(2026, 12, 25));
    });

    test('a one-time commitment has a single row', () async {
      final id = await create(
        await input(frequency: CommitmentFrequency.oneTime),
      );
      expect((await detail(id)).schedules, hasLength(1));
    });

    test('works without an account or category (default currency)', () async {
      final id = await create(
        await input(withAccount: false, withCategory: false),
      );
      expect((await detail(id)).commitment.currencyCode, 'MYR');
    });

    test('a start date in the past produces overdue rows', () async {
      final id = await create(await input(start: DateTime(2026, 10, 25)));
      final d = await detail(id);
      expect(formatIsoDate(d.schedules.first.dueDate), '2026-10-25');
      expect(d.schedules.first.statusOn(today), ScheduleStatus.overdue);
    });

    test('rejects invalid input', () async {
      Future<void> bad(CommitmentInput data, String fragment) async {
        final failure = expectErr(await repo.create(data, today: today));
        expect(failure, isA<ValidationFailure>());
        expect(failure.message, contains(fragment));
      }

      await bad(await input(name: '  '), 'name');
      await bad(await input(amount: 0), 'above zero');
      await bad(await input(end: DateTime(2026, 12, 1)), 'end date');
      await bad(
        CommitmentInput(
          name: 'X',
          expectedAmountMinor: 100,
          frequency: CommitmentFrequency.oneTime,
          rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
          startDate: today,
        ),
        'does not match',
      );
      final income = await env.categoryId('Salary', CategoryKind.income);
      final data = await input(withCategory: false);
      await bad(
        CommitmentInput(
          name: data.name,
          expectedAmountMinor: data.expectedAmountMinor,
          frequency: data.frequency,
          rule: data.rule,
          startDate: data.startDate,
          categoryId: income,
        ),
        'category',
      );
      expect(await count('commitments'), 0);
      expect(await count('commitment_schedules'), 0);
    });
  });

  group('extendSchedules', () {
    test('adds nothing when the window is full', () async {
      await create();
      expect(await repo.extendSchedules(today: today), 0);
    });

    test('adds the newly reachable dates later', () async {
      final id = await create();
      final added = await repo.extendSchedules(today: DateTime(2027, 3, 1));
      expect(added, 3); // 2027-12-25, 2028-01-25, 2028-02-25
      expect((await detail(id)).schedules, hasLength(15));
    });

    test('skips inactive commitments', () async {
      final id = await create();
      expectOk(await repo.setActive(id, active: false));
      expect(await repo.extendSchedules(today: DateTime(2028, 6, 1)), 0);
    });
  });

  group('markPaid', () {
    test('creates exactly one expense and one payment', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      final paymentId = expectOk(
        await repo.markPaid(
          PaymentInput(
            scheduleId: row.id,
            amountMinor: 15000,
            paidOn: DateTime(2026, 12, 24),
          ),
        ),
      );
      expect(paymentId, isNotEmpty);
      expect(await count('transactions'), 1);
      expect(await count('commitment_payments'), 1);

      final tx = await env.db
          .customSelect(
            'SELECT title, tx_type, amount_minor, occurred_on, category_id, '
            'account_id FROM transactions',
          )
          .getSingle();
      expect(tx.read<String>('title'), 'Electricity');
      expect(tx.read<String>('tx_type'), 'expense');
      expect(tx.read<int>('amount_minor'), 15000);
      expect(tx.read<String>('occurred_on'), '2026-12-24');
      expect(
        tx.read<String>('category_id'),
        await env.categoryId('Subscriptions', CategoryKind.commitment),
      );

      final after = (await detail(id)).schedules.first;
      expect(after.paidMinor, 15000);
      expect(after.statusOn(today), ScheduleStatus.paid);
      expect(after.payments.single.id, paymentId);
      expect((await detail(id)).commitment.nextDueDate, DateTime(2027, 1, 25));
    });

    test('an identical second submit is refused', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      final pay = PaymentInput(
        scheduleId: row.id,
        amountMinor: 5000,
        paidOn: DateTime(2026, 12, 24),
      );
      expectOk(await repo.markPaid(pay));
      expect(expectErr(await repo.markPaid(pay)), isA<ConflictFailure>());
      expect(await count('transactions'), 1);
      expect(await count('commitment_payments'), 1);
    });

    test('partial payments add up, then the row is paid', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      expectOk(
        await repo.markPaid(
          PaymentInput(
            scheduleId: row.id,
            amountMinor: 6000,
            paidOn: DateTime(2026, 12, 21),
          ),
        ),
      );
      var now = (await detail(id)).schedules.first;
      expect(now.statusOn(today), ScheduleStatus.partial);
      expect(now.outstanding, 9000);

      expectOk(
        await repo.markPaid(
          PaymentInput(
            scheduleId: row.id,
            amountMinor: 9000,
            paidOn: DateTime(2026, 12, 22),
          ),
        ),
      );
      now = (await detail(id)).schedules.first;
      expect(now.statusOn(today), ScheduleStatus.paid);
      expect(now.payments, hasLength(2));
      expect(await count('transactions'), 2);

      final more = await repo.markPaid(
        PaymentInput(
          scheduleId: row.id,
          amountMinor: 100,
          paidOn: DateTime(2026, 12, 23),
        ),
      );
      expect(expectErr(more), isA<ConflictFailure>());
      expect(await count('transactions'), 2);
    });

    test('needs an account, and one in the commitment currency', () async {
      final id = await create(await input(withAccount: false));
      final row = (await detail(id)).schedules.first;
      final failure = expectErr(
        await repo.markPaid(
          PaymentInput(scheduleId: row.id, amountMinor: 100, paidOn: today),
        ),
      );
      expect(failure.message, contains('account'));

      final usd = expectOk(
        await env.accounts.create(
          name: 'Dollar',
          type: AccountType.bank,
          currencyCode: 'USD',
          openingBalanceMinor: 0,
        ),
      );
      final wrong = expectErr(
        await repo.markPaid(
          PaymentInput(
            scheduleId: row.id,
            amountMinor: 100,
            paidOn: today,
            accountId: usd.id,
          ),
        ),
      );
      expect(wrong.message, contains('MYR'));
      expect(await count('transactions'), 0);
    });

    test('rejects zero amounts and skipped rows', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      expect(
        expectErr(
          await repo.markPaid(
            PaymentInput(scheduleId: row.id, amountMinor: 0, paidOn: today),
          ),
        ),
        isA<ValidationFailure>(),
      );
      expectOk(await repo.skip(row.id, skipped: true));
      expect(
        expectErr(
          await repo.markPaid(
            PaymentInput(scheduleId: row.id, amountMinor: 100, paidOn: today),
          ),
        ),
        isA<ConflictFailure>(),
      );
    });

    test('a failed expense leaves no payment behind', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      final category = await env.categoryId(
        'Subscriptions',
        CategoryKind.commitment,
      );
      await env.db.customStatement(
        'UPDATE categories SET deleted_at = 1 WHERE id = ?',
        [category],
      );
      final failure = expectErr(
        await repo.markPaid(
          PaymentInput(scheduleId: row.id, amountMinor: 15000, paidOn: today),
        ),
      );
      expect(failure, isA<ValidationFailure>());
      expect(await count('transactions'), 0);
      expect(await count('commitment_payments'), 0);
    });
  });

  group('undoPayment', () {
    test('removes the payment and its expense together', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      final paymentId = expectOk(
        await repo.markPaid(
          PaymentInput(scheduleId: row.id, amountMinor: 15000, paidOn: today),
        ),
      );
      expectOk(await repo.undoPayment(paymentId));
      expect(await count('transactions'), 0);
      expect(await count('commitment_payments'), 0);
      expect(
        (await detail(id)).schedules.first.statusOn(today),
        ScheduleStatus.upcoming,
      );
      // It can be paid again afterwards.
      expectOk(
        await repo.markPaid(
          PaymentInput(scheduleId: row.id, amountMinor: 15000, paidOn: today),
        ),
      );
      expect(await count('transactions'), 1);
    });

    test('the expense cannot be deleted while the payment exists', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      expectOk(
        await repo.markPaid(
          PaymentInput(scheduleId: row.id, amountMinor: 15000, paidOn: today),
        ),
      );
      final txId =
          (await env.db.customSelect('SELECT id FROM transactions').getSingle())
              .read<String>('id');
      expect(
        expectErr(await env.transactions.softDelete(txId)),
        isA<ConflictFailure>(),
      );
    });

    test('an unknown payment is not found', () async {
      expect(expectErr(await repo.undoPayment('nope')), isA<NotFoundFailure>());
    });
  });

  group('skip, move and amount', () {
    test('skip and unskip', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      expectOk(await repo.skip(row.id, skipped: true));
      var now = (await detail(id)).schedules.first;
      expect(now.statusOn(today), ScheduleStatus.skipped);
      expect((await detail(id)).commitment.nextDueDate, DateTime(2027, 1, 25));
      expectOk(await repo.skip(row.id, skipped: false));
      now = (await detail(id)).schedules.first;
      expect(now.statusOn(today), ScheduleStatus.upcoming);
    });

    test('a row with payments cannot be skipped, moved or changed', () async {
      final id = await create();
      final row = (await detail(id)).schedules.first;
      expectOk(
        await repo.markPaid(
          PaymentInput(scheduleId: row.id, amountMinor: 100, paidOn: today),
        ),
      );
      expect(
        expectErr(await repo.skip(row.id, skipped: true)),
        isA<ConflictFailure>(),
      );
      expect(
        expectErr(await repo.adjustDueDate(row.id, DateTime(2026, 12, 30))),
        isA<ConflictFailure>(),
      );
      expect(
        expectErr(await repo.setScheduleAmount(row.id, 200)),
        isA<ConflictFailure>(),
      );
    });

    test('moving a due date, and refusing a clash', () async {
      final id = await create();
      final rows = (await detail(id)).schedules;
      expectOk(await repo.adjustDueDate(rows[0].id, DateTime(2026, 12, 28)));
      expect(
        formatIsoDate((await detail(id)).schedules.first.dueDate),
        '2026-12-28',
      );
      expect(
        expectErr(await repo.adjustDueDate(rows[0].id, DateTime(2027, 1, 25))),
        isA<ConflictFailure>(),
      );
    });

    test('one row amount can differ from the rest', () async {
      final id = await create();
      final rows = (await detail(id)).schedules;
      expectOk(await repo.setScheduleAmount(rows[1].id, 20000));
      final after = (await detail(id)).schedules;
      expect(after[0].expectedMinor, 15000);
      expect(after[1].expectedMinor, 20000);
      expect(
        expectErr(await repo.setScheduleAmount(rows[1].id, 0)),
        isA<ValidationFailure>(),
      );
    });
  });

  group('update', () {
    test('future unpaid rows follow the new amount; paid rows stay', () async {
      final id = await create();
      final first = (await detail(id)).schedules.first;
      expectOk(
        await repo.markPaid(
          PaymentInput(scheduleId: first.id, amountMinor: 15000, paidOn: today),
        ),
      );
      expectOk(await repo.update(id, await input(amount: 18000), today: today));
      final rows = (await detail(id)).schedules;
      expect(rows.first.expectedMinor, 15000);
      expect(rows.skip(1).every((s) => s.expectedMinor == 18000), isTrue);
      expect(rows, hasLength(12));
    });

    test('rows the new rule no longer produces are removed', () async {
      final id = await create();
      expectOk(
        await repo.update(
          id,
          await input(frequency: CommitmentFrequency.quarterly),
          today: today,
        ),
      );
      final rows = (await detail(id)).schedules;
      expect(rows.map((s) => formatIsoDate(s.dueDate)), [
        '2026-12-25',
        '2027-03-25',
        '2027-06-25',
        '2027-09-25',
      ]);
    });

    test('an earlier end date trims future rows', () async {
      final id = await create();
      expectOk(
        await repo.update(
          id,
          await input(end: DateTime(2027, 2, 28)),
          today: today,
        ),
      );
      expect((await detail(id)).schedules, hasLength(3));
    });

    test('past unpaid rows are never rewritten or removed', () async {
      final id = await create(await input(start: DateTime(2026, 10, 25)));
      expectOk(
        await repo.update(
          id,
          await input(start: DateTime(2026, 10, 25), amount: 99000),
          today: today,
        ),
      );
      final rows = (await detail(id)).schedules;
      expect(formatIsoDate(rows.first.dueDate), '2026-10-25');
      expect(rows.first.expectedMinor, 15000);
      expect(rows.last.expectedMinor, 99000);
    });

    test('moving the start earlier adds the earlier rows as overdue', () async {
      final id = await create();
      final before = (await detail(id)).schedules.length;
      expectOk(
        await repo.update(
          id,
          await input(start: DateTime(2026, 9, 25)),
          today: today,
        ),
      );
      final rows = (await detail(id)).schedules;
      expect(formatIsoDate(rows.first.dueDate), '2026-09-25');
      expect(rows, hasLength(before + 3));
    });

    test('moving the start later removes the earlier unpaid rows', () async {
      final id = await create(await input(start: DateTime(2026, 10, 25)));
      expectOk(
        await repo.update(
          id,
          await input(start: DateTime(2027, 2, 25)),
          today: today,
        ),
      );
      final rows = (await detail(id)).schedules;
      expect(formatIsoDate(rows.first.dueDate), '2027-02-25');
    });

    test('moving the start later keeps a paid earlier row', () async {
      final id = await create(await input(start: DateTime(2026, 10, 25)));
      final first = (await detail(id)).schedules.first;
      expectOk(
        await repo.markPaid(
          PaymentInput(scheduleId: first.id, amountMinor: 15000, paidOn: today),
        ),
      );
      expectOk(
        await repo.update(
          id,
          await input(start: DateTime(2027, 2, 25)),
          today: today,
        ),
      );
      final rows = (await detail(id)).schedules;
      expect(formatIsoDate(rows.first.dueDate), '2026-10-25');
      expect(rows.first.paidMinor, 15000);
      expect(formatIsoDate(rows[1].dueDate), '2027-02-25');
    });

    test('an unknown commitment is not found', () async {
      expect(
        expectErr(await repo.update('nope', await input(), today: today)),
        isA<NotFoundFailure>(),
      );
    });
  });

  group('delete and restore', () {
    test(
      'delete hides everything; restore brings back what it removed',
      () async {
        final id = await create();
        final row = (await detail(id)).schedules.first;
        expectOk(
          await repo.markPaid(
            PaymentInput(scheduleId: row.id, amountMinor: 15000, paidOn: today),
          ),
        );
        expectOk(await repo.softDelete(id));
        expect(await repo.get(id), isNull);
        expect(await repo.getList(), isEmpty);
        // The expense stays and is now an ordinary transaction.
        expect(await count('transactions'), 1);
        final txId =
            (await env.db
                    .customSelect('SELECT id FROM transactions')
                    .getSingle())
                .read<String>('id');
        expectOk(await env.transactions.softDelete(txId));
        expectOk(await env.transactions.restore(txId));

        expectOk(await repo.restore(id));
        final d = await detail(id);
        expect(d.schedules, hasLength(12));
        expect(d.schedules.first.paidMinor, 15000);
      },
    );

    test('restoring something that is not deleted fails', () async {
      final id = await create();
      expect(expectErr(await repo.restore(id)), isA<NotFoundFailure>());
    });
  });

  test('the list shows active commitments first, then by next due', () async {
    final a = await create(await input(name: 'B bill'));
    await create(await input(name: 'A bill', start: DateTime(2026, 12, 22)));
    final off = await create(await input(name: 'Old'));
    expectOk(await repo.setActive(off, active: false));
    final list = await repo.getList();
    expect(list.map((c) => c.name), ['A bill', 'B bill', 'Old']);
    expect(list.last.isActive, isFalse);
    expect(list[1].id, a);
  });
}
