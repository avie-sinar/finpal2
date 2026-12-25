import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/income/domain/income_models.dart';
import 'package:finance_planner/features/planner/data/plan_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late CommitmentRepository commitments;
  late PlanRepository repo;
  final december = DateTime(2026, 12);
  final today = DateTime(2026, 12, 20);

  setUp(() async {
    env = await TestEnv.seeded();
    commitments = CommitmentRepository(env.db, env.profiles, env.transactions);
    repo = PlanRepository(env.db, env.profiles, commitments);
  });

  tearDown(() => env.close());

  Future<String> commitment(
    String name, {
    int amount = 15000,
    DateTime? start,
    String? accountId,
  }) async => expectOk(
    await commitments.create(
      CommitmentInput(
        name: name,
        expectedAmountMinor: amount,
        frequency: CommitmentFrequency.monthly,
        rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
        startDate: start ?? DateTime(2026, 12, 25),
        accountId: accountId ?? await env.accountId('Cash'),
        categoryId: await env.categoryId(
          'Subscriptions',
          CategoryKind.commitment,
        ),
      ),
      today: today,
    ),
  );

  Future<void> save({
    int salary = 500000,
    int extra = 0,
    int savings = 0,
    int investment = 0,
  }) async => expectOk(
    await repo.saveFigures(
      december,
      salaryMinor: salary,
      extraIncomeMinor: extra,
      savingsTargetMinor: savings,
      investmentTargetMinor: investment,
    ),
  );

  test('a month with no plan is all zero', () async {
    final view = await repo.getMonth(december);
    expect(view.figures.salaryMinor, 0);
    expect(view.figures.items, isEmpty);
    expect(view.summary.leftMinor, 0);
    expect(view.currencyCode, 'MYR');
  });

  test('saved figures come back and are replaced by a later save', () async {
    await save(salary: 500000, extra: 20000, savings: 50000, investment: 10000);
    var f = (await repo.getMonth(december)).figures;
    expect(f.salaryMinor, 500000);
    expect(f.extraIncomeMinor, 20000);
    expect(f.savingsTargetMinor, 50000);
    expect(f.investmentTargetMinor, 10000);
    await save(salary: 600000);
    f = (await repo.getMonth(december)).figures;
    expect(f.salaryMinor, 600000);
    expect(f.savingsTargetMinor, 0);
    final plans = await env.db
        .customSelect('SELECT COUNT(*) AS n FROM monthly_plans')
        .getSingle();
    expect(plans.read<int>('n'), 1);
  });

  test('refuses negative figures', () async {
    expect(
      (await repo.saveFigures(
        december,
        salaryMinor: -1,
        extraIncomeMinor: 0,
        savingsTargetMinor: 0,
        investmentTargetMinor: 0,
      )).isOk,
      isFalse,
    );
  });

  group('items', () {
    test('add, change and delete', () async {
      final id = expectOk(
        await repo.addItem(december, name: ' Groceries ', amountMinor: 80000),
      );
      var items = (await repo.getMonth(december)).figures.items;
      expect(items.single.id, id);
      expect(items.single.name, 'Groceries');
      expectOk(await repo.updateItem(id, name: 'Food', amountMinor: 90000));
      items = (await repo.getMonth(december)).figures.items;
      expect(items.single.name, 'Food');
      expect(items.single.amountMinor, 90000);
      await repo.deleteItem(id);
      expect((await repo.getMonth(december)).figures.items, isEmpty);
    });

    test('adding an item creates the plan with zero figures', () async {
      expectOk(await repo.addItem(december, name: 'Fuel', amountMinor: 3000));
      final view = await repo.getMonth(december);
      expect(view.figures.salaryMinor, 0);
      expect(view.summary.plannedMinor, 3000);
    });

    test('items keep the order they were added in', () async {
      for (final n in ['A', 'B', 'C']) {
        expectOk(await repo.addItem(december, name: n, amountMinor: 1));
      }
      final names = (await repo.getMonth(
        december,
      )).figures.items.map((i) => i.name);
      expect(names, ['A', 'B', 'C']);
    });

    test('validation', () async {
      expect(
        (await repo.addItem(december, name: '  ', amountMinor: 1)).isOk,
        isFalse,
      );
      expect(
        (await repo.addItem(december, name: 'x', amountMinor: -5)).isOk,
        isFalse,
      );
      expect(
        (await repo.updateItem('nope', name: 'x', amountMinor: 1)).isOk,
        isFalse,
      );
    });
  });

  group('commitments in the plan', () {
    test('unpaid due dates in the month are included automatically', () async {
      await commitment('Rent', amount: 120000);
      await commitment('Netflix', amount: 5000, start: DateTime(2026, 12, 5));
      await commitment('Later', start: DateTime(2027, 1, 5));
      await save(salary: 400000);
      final view = await repo.getMonth(december);
      expect(view.commitments.map((c) => c.name), ['Netflix', 'Rent']);
      expect(view.summary.commitmentsMinor, 125000);
      expect(view.summary.leftMinor, 275000);
    });

    test('a paid due date leaves the plan and shows as paid', () async {
      final id = await commitment('Rent', amount: 120000);
      await save(salary: 400000);
      expectOk(
        await commitments.markPaid(
          PaymentInput(
            scheduleId: (await commitments.get(id))!.schedules.first.id,
            amountMinor: 120000,
            paidOn: today,
          ),
        ),
      );
      final view = await repo.getMonth(december);
      expect(view.commitments, isEmpty);
      expect(view.paidCommitmentsMinor, 120000);
      expect(view.actualSpentMinor, 120000);
      // Planned spending 120000 (paid) vs actual 120000.
      expect(view.comparison.spendingVarianceMinor, 0);
    });

    test('a part-paid due date counts what is still to pay', () async {
      final id = await commitment('Rent', amount: 120000);
      expectOk(
        await commitments.markPaid(
          PaymentInput(
            scheduleId: (await commitments.get(id))!.schedules.first.id,
            amountMinor: 20000,
            paidOn: today,
          ),
        ),
      );
      final view = await repo.getMonth(december);
      expect(view.summary.commitmentsMinor, 100000);
      expect(view.paidCommitmentsMinor, 20000);
    });

    test('a skipped due date is not included', () async {
      final id = await commitment('Rent');
      expectOk(
        await commitments.skip(
          (await commitments.get(id))!.schedules.first.id,
          skipped: true,
        ),
      );
      expect((await repo.getMonth(december)).commitments, isEmpty);
    });

    test('a commitment in another currency is listed but not added', () async {
      final usd = expectOk(
        await env.accounts.create(
          name: 'USD wallet',
          type: AccountType.ewallet,
          currencyCode: 'USD',
          openingBalanceMinor: 0,
        ),
      );
      await commitment('Hosting', amount: 9900, accountId: usd.id);
      await commitment('Rent', amount: 100000);
      final view = await repo.getMonth(december);
      expect(view.commitments, hasLength(2));
      expect(view.summary.commitmentsMinor, 100000);
      expect(view.summary.excludedCommitments, 1);
    });
  });

  test('actual income and spending come from transactions', () async {
    Future<void> add(TxType type, int amount, DateTime on) async {
      expectOk(
        await env.transactions.create(
          TransactionInput(
            title: 'x',
            type: type,
            occurredOn: on,
            accountId: await env.accountId('Cash'),
            manualAmountMinor: amount,
          ),
        ),
      );
    }

    await add(TxType.income, 500000, DateTime(2026, 12, 1));
    await add(TxType.expense, 30000, DateTime(2026, 12, 3));
    await add(TxType.expense, 99999, DateTime(2026, 11, 30));
    await save(salary: 480000);
    final view = await repo.getMonth(december);
    expect(view.actualIncomeMinor, 500000);
    expect(view.actualSpentMinor, 30000);
    expect(view.comparison.incomeVarianceMinor, 20000);
  });

  group('carry-forward', () {
    test(
      'a later month with no plan shows the latest earlier figures',
      () async {
        await save(
          salary: 500000,
          extra: 20000,
          savings: 40000,
          investment: 10000,
        );
        expectOk(
          await repo.addItem(december, name: 'Fuel', amountMinor: 20000),
        );
        final march = DateTime(2027, 3);
        final f = (await repo.getMonth(march)).figures;
        expect(f.salaryMinor, 500000);
        expect(f.extraIncomeMinor, 20000);
        expect(f.savingsTargetMinor, 40000);
        expect(f.investmentTargetMinor, 10000);
        expect(f.carriedFrom, december);
        expect(f.items, isEmpty);
      },
    );

    test('an earlier month does not borrow from a later one', () async {
      await save(salary: 500000);
      final view = await repo.getMonth(DateTime(2026, 11));
      expect(view.figures.salaryMinor, 0);
      expect(view.figures.carriedFrom, isNull);
    });

    test('editing the month gives it its own figures', () async {
      await save(salary: 500000, savings: 40000);
      final january = DateTime(2027);
      expectOk(
        await repo.saveFigures(
          january,
          salaryMinor: 600000,
          extraIncomeMinor: 0,
          savingsTargetMinor: 40000,
          investmentTargetMinor: 0,
        ),
      );
      final f = (await repo.getMonth(january)).figures;
      expect(f.salaryMinor, 600000);
      expect(f.carriedFrom, isNull);
      // The next month now carries from January, not December.
      final next = (await repo.getMonth(DateTime(2027, 2))).figures;
      expect(next.salaryMinor, 600000);
      expect(next.carriedFrom, january);
    });

    test('adding an item first keeps the carried figures', () async {
      await save(salary: 500000);
      final january = DateTime(2027);
      expectOk(await repo.addItem(january, name: 'Fuel', amountMinor: 100));
      final f = (await repo.getMonth(january)).figures;
      expect(f.salaryMinor, 500000);
      expect(f.carriedFrom, isNull);
      expect(f.items, hasLength(1));
    });

    test('copyMonth still copies the items of the carried month', () async {
      await save(salary: 500000);
      expectOk(await repo.addItem(december, name: 'Fuel', amountMinor: 20000));
      final march = DateTime(2027, 3);
      expectOk(await repo.copyMonth(from: december, to: march));
      final view = await repo.getMonth(march);
      expect(view.figures.items.single.name, 'Fuel');
      expect(view.figures.carriedFrom, isNull);
    });
  });

  group('copyMonth', () {
    test('copies figures and items into an empty month', () async {
      await save(salary: 500000, savings: 40000);
      expectOk(await repo.addItem(december, name: 'Fuel', amountMinor: 20000));
      final january = DateTime(2027);
      expectOk(await repo.copyMonth(from: december, to: january));
      final view = await repo.getMonth(january);
      expect(view.figures.salaryMinor, 500000);
      expect(view.figures.savingsTargetMinor, 40000);
      expect(view.figures.items.single.name, 'Fuel');
      // The source is unchanged.
      expect((await repo.getMonth(december)).figures.items, hasLength(1));
    });

    test('refuses when the target month already has a plan', () async {
      await save();
      final january = DateTime(2027);
      expectOk(await repo.addItem(january, name: 'x', amountMinor: 1));
      expect((await repo.copyMonth(from: december, to: january)).isOk, isFalse);
    });
  });

  test('the stream updates after the figures change', () async {
    final lefts = <int>[];
    final sub = repo
        .watchMonth(december)
        .listen((v) => lefts.add(v.summary.leftMinor));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await save(salary: 100000);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await sub.cancel();
    expect(lefts.first, 0);
    expect(lefts.last, 100000);
  });

  test('uses the same month key as budgets', () {
    expect(BudgetRepository.monthKey(december), '2026-12');
  });

  test(
    'the watched month updates even while another screen is watching',
    () async {
      // Streams are shared by their SQL text; each one must keep its own tables.
      final budgets = BudgetRepository(env.db, env.profiles);
      final budgetSub = budgets.watchMonth(december).listen((_) {});
      addTearDown(budgetSub.cancel);
      final seen = <int>[];
      final sub = repo
          .watchMonth(december)
          .listen((v) => seen.add(v.figures.items.length));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expectOk(await repo.addItem(december, name: 'Rent', amountMinor: 100000));
      await pumpEventQueue();
      expect(seen.last, 1);
    },
  );

  group('recurring income', () {
    late IncomeRepository incomes;
    late PlanRepository withIncome;

    setUp(() {
      incomes = IncomeRepository(env.db, env.profiles, env.transactions);
      withIncome = PlanRepository(
        env.db,
        env.profiles,
        commitments,
        incomes: incomes,
      );
    });

    Future<String> income(
      String name, {
      required int amount,
      required bool salary,
    }) async => expectOk(
      await incomes.create(
        IncomeInput(
          name: name,
          expectedAmountMinor: amount,
          frequency: CommitmentFrequency.monthly,
          rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
          startDate: DateTime(2026, 12, 25),
          accountId: await env.accountId('Cash'),
          categoryId: await env.categoryId('Salary', CategoryKind.income),
          isSalary: salary,
        ),
        today: today,
      ),
    );

    test(
      'expected income replaces the typed salary and extra income',
      () async {
        await income('Salary', amount: 500000, salary: true);
        await income('Rental', amount: 120000, salary: false);
        expectOk(
          await withIncome.saveFigures(
            december,
            salaryMinor: 111,
            extraIncomeMinor: 222,
            savingsTargetMinor: 40000,
            investmentTargetMinor: 0,
          ),
        );
        final f = (await withIncome.getMonth(december)).figures;
        expect(f.salaryMinor, 500000);
        expect(f.extraIncomeMinor, 120000);
        expect(f.salaryFromIncome, isTrue);
        expect(f.extraFromIncome, isTrue);
        expect(f.storedSalaryMinor, 111);
        expect(f.storedExtraMinor, 222);
        expect(f.savingsTargetMinor, 40000);
      },
    );

    test('later months get the income too, without any plan', () async {
      await income('Salary', amount: 500000, salary: true);
      final f = (await withIncome.getMonth(DateTime(2027, 3))).figures;
      expect(f.salaryMinor, 500000);
      expect(f.salaryFromIncome, isTrue);
      expect(f.extraFromIncome, isFalse);
    });

    test('typed figures are used when there is no recurring income', () async {
      expectOk(
        await withIncome.saveFigures(
          december,
          salaryMinor: 300000,
          extraIncomeMinor: 0,
          savingsTargetMinor: 0,
          investmentTargetMinor: 0,
        ),
      );
      final f = (await withIncome.getMonth(december)).figures;
      expect(f.salaryMinor, 300000);
      expect(f.salaryFromIncome, isFalse);
    });

    test('skipping the date leaves it out of that month only', () async {
      final id = await income('Salary', amount: 500000, salary: true);
      final dues = (await incomes.getDetail(id))!.dues;
      expectOk(await incomes.skip(dues.first.id, skipped: true));
      final dec = (await withIncome.getMonth(december)).figures;
      expect(dec.salaryMinor, 0);
      expect(dec.salaryFromIncome, isFalse);
      final jan = (await withIncome.getMonth(DateTime(2027))).figures;
      expect(jan.salaryMinor, 500000);
    });

    test('changing one date changes that month only', () async {
      final id = await income('Salary', amount: 500000, salary: true);
      final dues = (await incomes.getDetail(id))!.dues;
      expectOk(await incomes.setDueAmount(dues.first.id, 650000));
      expect((await withIncome.getMonth(december)).figures.salaryMinor, 650000);
      expect(
        (await withIncome.getMonth(DateTime(2027))).figures.salaryMinor,
        500000,
      );
    });

    test(
      'copyMonth copies the stored figures, not the recurring ones',
      () async {
        await income('Salary', amount: 500000, salary: true);
        expectOk(
          await withIncome.saveFigures(
            december,
            salaryMinor: 111,
            extraIncomeMinor: 0,
            savingsTargetMinor: 0,
            investmentTargetMinor: 0,
          ),
        );
        final jan = DateTime(2027);
        expectOk(await withIncome.copyMonth(from: december, to: jan));
        final f = (await withIncome.getMonth(jan)).figures;
        expect(f.storedSalaryMinor, 111);
        expect(f.salaryMinor, 500000);
      },
    );

    test('the month stream updates when a date is received', () async {
      final id = await income('Salary', amount: 500000, salary: true);
      final seen = <int>[];
      final sub = withIncome
          .watchMonth(december)
          .listen((v) => seen.add(v.figures.salaryMinor));
      addTearDown(sub.cancel);
      await pumpEventQueue();
      final due = (await incomes.getDetail(id))!.dues.first;
      expectOk(
        await incomes.markReceived(
          ReceiptInput(
            scheduleId: due.id,
            amountMinor: 530000,
            receivedOn: DateTime(2026, 12, 25),
          ),
        ),
      );
      await pumpEventQueue();
      expect(seen.last, 530000);
    });
  });

  group('outlook', () {
    test('lists the asked number of months from the first one', () async {
      final outlook = await repo.getOutlook(december, 6);
      expect(outlook.rows, hasLength(6));
      expect(outlook.rows.first.month, december);
      expect(outlook.rows.last.month, DateTime(2027, 5));
    });

    test(
      'carries figures forward and counts each month\'s commitments',
      () async {
        await save(salary: 500000, savings: 50000);
        await commitment('Gym', amount: 15000);
        final outlook = await repo.getOutlook(december, 3);
        final rows = outlook.rows;
        expect(rows[0].summary.incomeMinor, 500000);
        expect(rows[1].summary.incomeMinor, 500000);
        expect(rows[2].summary.targetsMinor, 50000);
        for (final row in rows) {
          expect(row.summary.commitmentsMinor, 15000);
          expect(row.summary.leftMinor, 500000 - 15000 - 50000);
        }
      },
    );

    test(
      'a month with its own plan is not replaced by the carried one',
      () async {
        await save(salary: 500000);
        expectOk(
          await repo.saveFigures(
            DateTime(2027, 1),
            salaryMinor: 300000,
            extraIncomeMinor: 0,
            savingsTargetMinor: 0,
            investmentTargetMinor: 0,
          ),
        );
        final rows = (await repo.getOutlook(december, 3)).rows;
        expect(rows[1].summary.incomeMinor, 300000);
        expect(rows[2].summary.incomeMinor, 300000);
      },
    );

    test('the stream emits and follows a change', () async {
      final stream = repo.watchOutlook(december, 3);
      expect((await stream.first).rows.first.summary.incomeMinor, 0);
      await save(salary: 400000);
      expect(
        (await repo.watchOutlook(december, 3).first)
            .rows
            .first
            .summary
            .incomeMinor,
        400000,
      );
    });
  });
}
