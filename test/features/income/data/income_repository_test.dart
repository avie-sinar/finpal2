import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late IncomeRepository repo;
  final today = DateTime(2026, 12, 20);

  setUp(() async {
    env = await TestEnv.seeded();
    repo = IncomeRepository(env.db, env.profiles, env.transactions);
  });

  tearDown(() => env.close());

  Future<IncomeInput> input({
    String name = 'Salary',
    int amount = 500000,
    DateTime? start,
    DateTime? end,
    bool salary = true,
    CommitmentFrequency frequency = CommitmentFrequency.monthly,
  }) async => IncomeInput(
    name: name,
    expectedAmountMinor: amount,
    frequency: frequency,
    rule: RecurrenceRule.forFrequency(frequency),
    startDate: start ?? DateTime(2026, 12, 25),
    endDate: end,
    accountId: await env.accountId('Cash'),
    categoryId: await env.categoryId('Salary', CategoryKind.income),
    isSalary: salary,
  );

  Future<String> create([IncomeInput? data]) async =>
      expectOk(await repo.create(data ?? await input(), today: today));

  Future<IncomeDetail> detail(String id) async => (await repo.getDetail(id))!;

  Future<int> count(String sql) async =>
      (await env.db.customSelect(sql).getSingle()).read<int>('c');

  Future<int> incomeTransactions() => count(
    "SELECT COUNT(*) AS c FROM transactions WHERE tx_type = 'income' "
    'AND deleted_at IS NULL',
  );

  test('creating builds the rolling schedule from the start date', () async {
    final id = await create();
    final d = await detail(id);
    expect(d.item.name, 'Salary');
    expect(d.item.isSalary, isTrue);
    expect(d.item.currencyCode, 'MYR');
    expect(formatIsoDate(d.dues.first.dueDate), '2026-12-25');
    expect(d.dues.length, greaterThanOrEqualTo(12));
    expect(d.dues.every((x) => x.open), isTrue);
    expect(formatIsoDate(d.item.nextDue!), '2026-12-25');
    // Nothing is posted by itself.
    expect(await incomeTransactions(), 0);
  });

  test('a name and a positive amount are required', () async {
    expectErr(await repo.create(await input(name: '  '), today: today));
    expectErr(await repo.create(await input(amount: 0), today: today));
  });

  test('only an income category is accepted', () async {
    final data = await input();
    final wrong = IncomeInput(
      name: data.name,
      expectedAmountMinor: data.expectedAmountMinor,
      frequency: data.frequency,
      rule: data.rule,
      startDate: data.startDate,
      accountId: data.accountId,
      categoryId: await env.categoryId(
        'Subscriptions',
        CategoryKind.commitment,
      ),
    );
    expectErr(await repo.create(wrong, today: today));
  });

  test(
    'marking received creates one income transaction and links it',
    () async {
      final id = await create();
      final due = (await detail(id)).dues.first;
      final txId = expectOk(
        await repo.markReceived(
          ReceiptInput(
            scheduleId: due.id,
            amountMinor: 520000,
            receivedOn: DateTime(2026, 12, 25),
          ),
        ),
      );
      expect(await incomeTransactions(), 1);
      final after = (await detail(id)).dues.first;
      expect(after.received, isTrue);
      expect(after.transactionId, txId);
      expect(after.receivedAmountMinor, 520000);
      expect(formatIsoDate(after.receivedOn!), '2026-12-25');
      expect(formatIsoDate((await detail(id)).item.nextDue!), '2027-01-25');
    },
  );

  test('a due date cannot be received twice', () async {
    final id = await create();
    final due = (await detail(id)).dues.first;
    final receipt = ReceiptInput(
      scheduleId: due.id,
      amountMinor: 500000,
      receivedOn: DateTime(2026, 12, 25),
    );
    expectOk(await repo.markReceived(receipt));
    expectErr(await repo.markReceived(receipt));
    expect(await incomeTransactions(), 1);
  });

  test('an amount above zero is required to receive', () async {
    final id = await create();
    final due = (await detail(id)).dues.first;
    expectErr(
      await repo.markReceived(
        ReceiptInput(
          scheduleId: due.id,
          amountMinor: 0,
          receivedOn: DateTime(2026, 12, 25),
        ),
      ),
    );
    expect(await incomeTransactions(), 0);
  });

  test(
    'undoing a receipt removes the transaction and re-opens the date',
    () async {
      final id = await create();
      final due = (await detail(id)).dues.first;
      expectOk(
        await repo.markReceived(
          ReceiptInput(
            scheduleId: due.id,
            amountMinor: 500000,
            receivedOn: DateTime(2026, 12, 25),
          ),
        ),
      );
      expectOk(await repo.undoReceived(due.id));
      expect(await incomeTransactions(), 0);
      final after = (await detail(id)).dues.first;
      expect(after.open, isTrue);
      expect(after.transactionId, isNull);
      // It can be received again.
      expectOk(
        await repo.markReceived(
          ReceiptInput(
            scheduleId: due.id,
            amountMinor: 500000,
            receivedOn: DateTime(2026, 12, 26),
          ),
        ),
      );
      expect(await incomeTransactions(), 1);
    },
  );

  test('skipping works until the money is received', () async {
    final id = await create();
    final dues = (await detail(id)).dues;
    expectOk(await repo.skip(dues[0].id, skipped: true));
    expect((await detail(id)).dues[0].skipped, isTrue);
    expectErr(
      await repo.markReceived(
        ReceiptInput(scheduleId: dues[0].id, amountMinor: 1, receivedOn: today),
      ),
    );
    expectOk(await repo.skip(dues[0].id, skipped: false));
    expectOk(
      await repo.markReceived(
        ReceiptInput(scheduleId: dues[1].id, amountMinor: 1, receivedOn: today),
      ),
    );
    expectErr(await repo.skip(dues[1].id, skipped: true));
  });

  group('update', () {
    test('a new amount reaches future open dates only', () async {
      final id = await create();
      final first = (await detail(id)).dues.first;
      expectOk(
        await repo.markReceived(
          ReceiptInput(
            scheduleId: first.id,
            amountMinor: 500000,
            receivedOn: DateTime(2026, 12, 25),
          ),
        ),
      );
      expectOk(
        await repo.update(id, await input(amount: 600000), today: today),
      );
      final dues = (await detail(id)).dues;
      expect(dues.first.expectedAmountMinor, 500000);
      expect(dues.first.received, isTrue);
      expect(dues[1].expectedAmountMinor, 600000);
    });

    test('moving the start later removes earlier open dates', () async {
      final id = await create(await input(start: DateTime(2026, 10, 25)));
      expectOk(
        await repo.update(
          id,
          await input(start: DateTime(2027, 2, 25)),
          today: today,
        ),
      );
      expect(
        formatIsoDate((await detail(id)).dues.first.dueDate),
        '2027-02-25',
      );
    });

    test('moving the start earlier adds the earlier dates', () async {
      final id = await create();
      final before = (await detail(id)).dues.length;
      expectOk(
        await repo.update(
          id,
          await input(start: DateTime(2026, 9, 25)),
          today: today,
        ),
      );
      final dues = (await detail(id)).dues;
      expect(formatIsoDate(dues.first.dueDate), '2026-09-25');
      expect(dues, hasLength(before + 3));
    });

    test('a received date survives moving the start later', () async {
      final id = await create(await input(start: DateTime(2026, 10, 25)));
      final first = (await detail(id)).dues.first;
      expectOk(
        await repo.markReceived(
          ReceiptInput(
            scheduleId: first.id,
            amountMinor: 500000,
            receivedOn: DateTime(2026, 10, 25),
          ),
        ),
      );
      expectOk(
        await repo.update(
          id,
          await input(start: DateTime(2027, 2, 25)),
          today: today,
        ),
      );
      final dues = (await detail(id)).dues;
      expect(formatIsoDate(dues.first.dueDate), '2026-10-25');
      expect(dues.first.received, isTrue);
      expect(formatIsoDate(dues[1].dueDate), '2027-02-25');
    });
  });

  test('one date can have its own amount until it is received', () async {
    final id = await create();
    final dues = (await detail(id)).dues;
    expectOk(await repo.setDueAmount(dues[0].id, 650000));
    final after = (await detail(id)).dues;
    expect(after[0].expectedAmountMinor, 650000);
    expect(after[1].expectedAmountMinor, 500000);
    expectErr(await repo.setDueAmount(dues[0].id, 0));
    expectOk(
      await repo.markReceived(
        ReceiptInput(
          scheduleId: dues[0].id,
          amountMinor: 650000,
          receivedOn: DateTime(2026, 12, 25),
        ),
      ),
    );
    expectErr(await repo.setDueAmount(dues[0].id, 1));
  });

  test('extendSchedules adds nothing when the window is full', () async {
    await create();
    expect(await repo.extendSchedules(today: today), 0);
    expect(
      await repo.extendSchedules(today: today.add(const Duration(days: 90))),
      greaterThan(0),
    );
  });

  test('watchExpectedForMonth emits the month and follows changes', () async {
    final id = await create();
    final first = await repo.watchExpectedForMonth(DateTime(2026, 12)).first;
    expect(first, hasLength(1));
    expect(first.single.currencyCode, isNotEmpty);
    expectOk(await repo.setActive(id, active: false));
    final after = await repo.watchExpectedForMonth(DateTime(2026, 12)).first;
    expect(after, isEmpty);
  });

  test('an inactive income is left out of the month figures', () async {
    final id = await create();
    expect((await repo.expectedForMonth(DateTime(2026, 12))), hasLength(1));
    expectOk(await repo.setActive(id, active: false));
    expect(await repo.expectedForMonth(DateTime(2026, 12)), isEmpty);
    final planned = await repo.plannedForMonth(DateTime(2026, 12));
    expect(planned.salaryMinor, 0);
  });

  test('plannedForMonth splits salary from other income', () async {
    await create();
    await create(await input(name: 'Rental', amount: 120000, salary: false));
    final planned = await repo.plannedForMonth(DateTime(2026, 12));
    expect(planned.salaryMinor, 500000);
    expect(planned.extraMinor, 120000);
  });

  test('plannedForMonth uses the received amount once it is known', () async {
    final id = await create();
    final first = (await detail(id)).dues.first;
    expectOk(
      await repo.markReceived(
        ReceiptInput(
          scheduleId: first.id,
          amountMinor: 530000,
          receivedOn: DateTime(2026, 12, 25),
        ),
      ),
    );
    final planned = await repo.plannedForMonth(DateTime(2026, 12));
    expect(planned.salaryMinor, 530000);
  });

  test('a skipped date is not part of the month figures', () async {
    final id = await create();
    final first = (await detail(id)).dues.first;
    expectOk(await repo.skip(first.id, skipped: true));
    expect((await repo.plannedForMonth(DateTime(2026, 12))).salaryMinor, 0);
    expect(await repo.expectedForMonth(DateTime(2026, 12)), isEmpty);
  });

  test('delete and restore bring back the same due dates', () async {
    final id = await create();
    final before = (await detail(id)).dues.length;
    expectOk(await repo.softDelete(id));
    expect(await repo.getDetail(id), isNull);
    expect(await repo.getList(), isEmpty);
    expectOk(await repo.restore(id));
    expect((await detail(id)).dues, hasLength(before));
  });

  test('deleting keeps income transactions already created', () async {
    final id = await create();
    final first = (await detail(id)).dues.first;
    expectOk(
      await repo.markReceived(
        ReceiptInput(
          scheduleId: first.id,
          amountMinor: 500000,
          receivedOn: DateTime(2026, 12, 25),
        ),
      ),
    );
    expectOk(await repo.softDelete(id));
    expect(await incomeTransactions(), 1);
  });

  test('the list stream updates when an income is added', () async {
    final seen = <int>[];
    final sub = repo.watchList().listen((l) => seen.add(l.length));
    addTearDown(sub.cancel);
    await pumpEventQueue();
    await create();
    await pumpEventQueue();
    expect(seen.last, 1);
  });
}
