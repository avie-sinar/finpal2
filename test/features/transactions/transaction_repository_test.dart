import 'package:drift/drift.dart' show Variable;
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_filter.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

void main() {
  late TestEnv env;
  late String cash;
  late String groceries;
  late String salary;

  setUp(() async {
    env = await TestEnv.seeded();
    cash = await env.accountId('Cash');
    groceries = await env.categoryId('Groceries', CategoryKind.expense);
    salary = await env.categoryId('Salary', CategoryKind.income);
  });

  tearDown(() => env.close());

  TransactionInput expense({
    String title = 'Market',
    int amount = 1000,
    DateTime? on,
    String? category,
    String? notes,
    String? accountId,
    List<ItemInput> items = const [],
    TotalMode mode = TotalMode.manual,
    int rounding = 0,
  }) {
    return TransactionInput(
      title: title,
      type: TxType.expense,
      occurredOn: on ?? DateTime(2026, 12, 17),
      accountId: accountId ?? cash,
      categoryId: category ?? groceries,
      notes: notes,
      manualAmountMinor: amount,
      items: items,
      totalMode: mode,
      roundingAdjustmentMinor: rounding,
    );
  }

  Future<List<LedgerTransaction>> list([
    TransactionFilter filter = const TransactionFilter(),
  ]) => env.transactions.watch(filter).first;

  test('creates an expense and reads it back with joined names', () async {
    final id = expectOk(await env.transactions.create(expense(amount: 1250)));
    final tx = (await list()).single;
    expect(tx.id, id);
    expect(tx.title, 'Market');
    expect(tx.type, TxType.expense);
    expect(tx.amount.minorUnits, 1250);
    expect(tx.amount.currencyCode, 'MYR');
    expect(tx.baseAmount.minorUnits, 1250);
    expect(tx.categoryName, 'Groceries');
    expect(tx.accountName, 'Cash');
    expect(tx.occurredOn, DateTime(2026, 12, 17));
  });

  test(
    'stores items and the computed total, and loads them for editing',
    () async {
      final id = expectOk(
        await env.transactions.create(
          expense(
            mode: TotalMode.fromItems,
            rounding: -1,
            items: const [
              ItemInput(name: 'Rice', quantityMilli: 2000, unitPriceMinor: 350),
              ItemInput(
                name: 'Oil',
                quantityMilli: 1000,
                unitPriceMinor: 1000,
                discountMinor: 100,
              ),
            ],
          ),
        ),
      );
      final tx = (await env.transactions.getById(id))!;
      expect(tx.amount.minorUnits, 700 + 900 - 1);
      expect(tx.totalMode, TotalMode.fromItems);
      expect(tx.roundingAdjustmentMinor, -1);
      expect(tx.items.map((i) => i.name), ['Rice', 'Oil']);
      expect(tx.items.map((i) => i.totalMinor), [700, 900]);
      expect((await list()).single.itemCount, 2);
    },
  );

  test('editing reconciles items: keep, change, add and remove', () async {
    final id = expectOk(
      await env.transactions.create(
        expense(
          mode: TotalMode.fromItems,
          items: const [
            ItemInput(name: 'A', quantityMilli: 1000, unitPriceMinor: 100),
            ItemInput(name: 'B', quantityMilli: 1000, unitPriceMinor: 200),
          ],
        ),
      ),
    );
    final before = (await env.transactions.getById(id))!;
    final keepId = before.items.first.id;

    expectOk(
      await env.transactions.update(
        id,
        expense(
          mode: TotalMode.fromItems,
          items: [
            ItemInput(
              id: keepId,
              name: 'A renamed',
              quantityMilli: 1000,
              unitPriceMinor: 150,
            ),
            const ItemInput(
              name: 'C',
              quantityMilli: 2000,
              unitPriceMinor: 300,
            ),
          ],
        ),
      ),
    );

    final after = (await env.transactions.getById(id))!;
    expect(after.items.map((i) => i.name), ['A renamed', 'C']);
    expect(after.items.first.id, keepId);
    expect(after.amount.minorUnits, 150 + 600);

    // The removed item is tombstoned, not erased.
    final rows = await env.db
        .customSelect(
          'SELECT COUNT(*) AS c FROM transaction_items '
          'WHERE transaction_id = ? AND deleted_at IS NOT NULL',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    expect(rows.data['c'], 1);
  });

  test('an update bumps the revision', () async {
    final id = expectOk(await env.transactions.create(expense()));
    expectOk(await env.transactions.update(id, expense(title: 'Renamed')));
    final rows = await env.db
        .customSelect(
          'SELECT rev FROM transactions WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    expect(rows.data['rev'], 2);
    expect((await list()).single.title, 'Renamed');
  });

  group('validation', () {
    test('needs a title and an account', () async {
      expect(
        expectErr(await env.transactions.create(expense(title: ' '))),
        isA<ValidationFailure>(),
      );
      expect(
        expectErr(await env.transactions.create(expense(accountId: 'missing'))),
        isA<ValidationFailure>(),
      );
    });

    test('the category must fit the transaction type', () async {
      expect(
        expectErr(await env.transactions.create(expense(category: salary))),
        isA<ValidationFailure>(),
      );
      final income = TransactionInput(
        title: 'Pay',
        type: TxType.income,
        occurredOn: DateTime(2026, 12, 1),
        accountId: cash,
        categoryId: groceries,
        manualAmountMinor: 100,
      );
      expect(
        expectErr(await env.transactions.create(income)),
        isA<ValidationFailure>(),
      );
    });

    test('a commitment category may be used for an expense', () async {
      final rent = await env.categoryId('Rent', CategoryKind.commitment);
      expectOk(await env.transactions.create(expense(category: rent)));
    });

    test(
      'transfers need two different accounts in the same currency',
      () async {
        final bank = expectOk(
          await env.accounts.create(
            name: 'Bank',
            type: AccountType.bank,
            currencyCode: 'MYR',
            openingBalanceMinor: 0,
          ),
        );
        final usd = expectOk(
          await env.accounts.create(
            name: 'Dollar',
            type: AccountType.bank,
            currencyCode: 'USD',
            openingBalanceMinor: 0,
          ),
        );
        TransactionInput transfer(String? to) => TransactionInput(
          title: 'Move',
          type: TxType.transfer,
          occurredOn: DateTime(2026, 12, 17),
          accountId: cash,
          toAccountId: to,
          manualAmountMinor: 500,
        );

        expect(
          expectErr(await env.transactions.create(transfer(null))),
          isA<ValidationFailure>(),
        );
        expect(
          expectErr(await env.transactions.create(transfer(cash))),
          isA<ValidationFailure>(),
        );
        expect(
          expectErr(await env.transactions.create(transfer(usd.id))).message,
          contains('different currencies'),
        );
        expectOk(await env.transactions.create(transfer(bank.id)));
      },
    );

    test('a transfer cannot carry a category, an expense cannot have a '
        'destination', () async {
      final bank = expectOk(
        await env.accounts.create(
          name: 'Bank',
          type: AccountType.bank,
          currencyCode: 'MYR',
          openingBalanceMinor: 0,
        ),
      );
      final withCategory = TransactionInput(
        title: 'Move',
        type: TxType.transfer,
        occurredOn: DateTime(2026, 12, 17),
        accountId: cash,
        toAccountId: bank.id,
        categoryId: groceries,
        manualAmountMinor: 500,
      );
      expect(
        expectErr(await env.transactions.create(withCategory)),
        isA<ValidationFailure>(),
      );
      final badExpense = TransactionInput(
        title: 'Odd',
        type: TxType.expense,
        occurredOn: DateTime(2026, 12, 17),
        accountId: cash,
        toAccountId: bank.id,
        manualAmountMinor: 500,
      );
      expect(
        expectErr(await env.transactions.create(badExpense)),
        isA<ValidationFailure>(),
      );
    });

    test(
      'a foreign-currency account needs a rate and stores the base value',
      () async {
        final usd = expectOk(
          await env.accounts.create(
            name: 'Dollar',
            type: AccountType.bank,
            currencyCode: 'USD',
            openingBalanceMinor: 0,
          ),
        );
        TransactionInput inUsd(int? rate) => TransactionInput(
          title: 'Online order',
          type: TxType.expense,
          occurredOn: DateTime(2026, 12, 17),
          accountId: usd.id,
          manualAmountMinor: 1000,
          exchangeRateMicro: rate,
        );
        expect(
          expectErr(await env.transactions.create(inUsd(null))).message,
          contains('exchange rate'),
        );
        expectOk(await env.transactions.create(inUsd(4450000)));
        final tx = (await list()).single;
        expect(tx.amount.currencyCode, 'USD');
        expect(tx.amount.minorUnits, 1000);
        expect(tx.baseAmount.currencyCode, 'MYR');
        expect(tx.baseAmount.minorUnits, 4450);
        expect(tx.exchangeRateMicro, 4450000);
      },
    );
  });

  group('latest exchange rate', () {
    late String usd;
    late String eur;

    setUp(() async {
      usd = expectOk(
        await env.accounts.create(
          name: 'Dollar',
          type: AccountType.bank,
          currencyCode: 'USD',
          openingBalanceMinor: 0,
        ),
      ).id;
      eur = expectOk(
        await env.accounts.create(
          name: 'Euro',
          type: AccountType.bank,
          currencyCode: 'EUR',
          openingBalanceMinor: 0,
        ),
      ).id;
    });

    Future<void> spend(String account, DateTime on, int rate) async {
      expectOk(
        await env.transactions.create(
          TransactionInput(
            title: 'Order',
            type: TxType.expense,
            occurredOn: on,
            accountId: account,
            manualAmountMinor: 1000,
            exchangeRateMicro: rate,
          ),
        ),
      );
    }

    test('is null when the currency has not been used', () async {
      expect(await env.transactions.latestExchangeRateMicro('USD'), isNull);
    });

    test('is the rate of the newest transaction in that currency', () async {
      await spend(usd, DateTime(2026, 12, 1), 4400000);
      await spend(usd, DateTime(2026, 12, 10), 4500000);
      await spend(eur, DateTime(2026, 12, 15), 4900000);
      // Entered later, but dated earlier: the newest date still wins.
      await spend(usd, DateTime(2026, 11, 20), 4300000);

      expect(await env.transactions.latestExchangeRateMicro('USD'), 4500000);
      expect(await env.transactions.latestExchangeRateMicro('EUR'), 4900000);
    });

    test('ignores deleted transactions', () async {
      await spend(usd, DateTime(2026, 12, 1), 4400000);
      await spend(usd, DateTime(2026, 12, 10), 4500000);
      final newest =
          (await env.transactions.watch(const TransactionFilter()).first).first;
      expectOk(await env.transactions.softDelete(newest.id));

      expect(await env.transactions.latestExchangeRateMicro('USD'), 4400000);
    });
  });

  group('search and filters', () {
    setUp(() async {
      final fuel = await env.categoryId('Fuel', CategoryKind.expense);
      expectOk(
        await env.transactions.create(
          expense(
            title: 'Weekly shop',
            on: DateTime(2026, 12, 3),
            notes: 'bought 100% cotton bags',
            mode: TotalMode.fromItems,
            items: const [
              ItemInput(
                name: 'Bananas',
                quantityMilli: 1000,
                unitPriceMinor: 500,
              ),
            ],
          ),
        ),
      );
      expectOk(
        await env.transactions.create(
          expense(title: 'Petrol', on: DateTime(2026, 11, 20), category: fuel),
        ),
      );
      expectOk(
        await env.transactions.create(
          TransactionInput(
            title: 'December pay',
            type: TxType.income,
            occurredOn: DateTime(2026, 12, 1),
            accountId: cash,
            categoryId: salary,
            manualAmountMinor: 500000,
          ),
        ),
      );
    });

    test('newest first', () async {
      final titles = (await list()).map((t) => t.title).toList();
      expect(titles, ['Weekly shop', 'December pay', 'Petrol']);
    });

    test('search matches title, notes, category name and item names', () async {
      Future<List<String>> find(String q) async => (await list(
        TransactionFilter(query: q),
      )).map((t) => t.title).toList();

      expect(await find('weekly'), ['Weekly shop']);
      expect(await find('cotton'), ['Weekly shop']);
      expect(await find('banana'), ['Weekly shop']);
      expect(await find('salary'), ['December pay']);
    });

    test('search finds amounts and understands comparisons', () async {
      Future<List<String>> find(String q) async => (await list(
        TransactionFilter(query: q),
      )).map((t) => t.title).toList();

      expect(await find('5'), ['Weekly shop']);
      expect(await find('RM 5.00'), ['Weekly shop']);
      expect(await find('10.00'), ['Petrol']);
      expect(await find('5000'), ['December pay']);
      expect(await find('<=5'), ['Weekly shop']);
      expect(await find('<10'), ['Weekly shop']);
      expect(await find('>10'), ['December pay']);
      expect(await find('>=10'), ['December pay', 'Petrol']);
      expect(await find('5..10'), ['Weekly shop', 'Petrol']);
      expect(await find('>100000'), isEmpty);
    });

    test('a plain number still searches text, a comparison does not', () async {
      Future<List<String>> find(String q) async => (await list(
        TransactionFilter(query: q),
      )).map((t) => t.title).toList();

      // "100" appears in a note, and is also the amount RM 1.00 (no match).
      expect(await find('100'), ['Weekly shop']);
      expect(await find('>=100'), ['December pay']);
    });

    test('LIKE wildcards in the search text are matched literally', () async {
      Future<List<String>> find(String q) async => (await list(
        TransactionFilter(query: q),
      )).map((t) => t.title).toList();

      expect(await find('100%'), ['Weekly shop']);
      expect(await find('%'), ['Weekly shop']);
      expect(await find('_'), isEmpty);
    });

    test('filters by type, category, account and date range', () async {
      expect(
        (await list(
          const TransactionFilter(type: TxType.income),
        )).map((t) => t.title),
        ['December pay'],
      );
      expect(
        (await list(
          TransactionFilter(categoryId: groceries),
        )).map((t) => t.title),
        ['Weekly shop'],
      );
      expect((await list(TransactionFilter(accountId: cash))).length, 3);
      expect(
        (await list(
          TransactionFilter(
            from: DateTime(2026, 12),
            to: DateTime(2026, 12, 31),
          ),
        )).map((t) => t.title),
        ['Weekly shop', 'December pay'],
      );
    });

    test('the limit caps the number of rows', () async {
      expect((await list(const TransactionFilter(limit: 2))).length, 2);
    });
  });

  group('deleting', () {
    test('a deleted transaction disappears and can be restored', () async {
      final id = expectOk(await env.transactions.create(expense()));
      expectOk(await env.transactions.softDelete(id));
      expect(await list(), isEmpty);
      expect(await env.transactions.getById(id), isNull);
      expect(
        expectErr(await env.transactions.softDelete(id)),
        isA<NotFoundFailure>(),
      );

      expectOk(await env.transactions.restore(id));
      expect((await list()).single.id, id);
    });

    test('restore fails when its category was deleted meanwhile', () async {
      final custom = expectOk(
        await env.categories.create(
          name: 'Temporary',
          kind: CategoryKind.expense,
        ),
      );
      final id = expectOk(
        await env.transactions.create(expense(category: custom.id)),
      );
      expectOk(await env.transactions.softDelete(id));
      expectOk(await env.categories.delete(custom.id));

      expect(
        expectErr(await env.transactions.restore(id)),
        isA<ConflictFailure>(),
      );
    });
  });

  group('changing categories in bulk', () {
    Future<String> income() async => expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'Pay',
          type: TxType.income,
          occurredOn: DateTime(2026, 12, 17),
          accountId: cash,
          categoryId: salary,
          manualAmountMinor: 5000,
        ),
      ),
    );

    test('changes fitting transactions, skips the rest, and undoes', () async {
      final fuel = await env.categoryId('Fuel', CategoryKind.expense);
      final a = expectOk(await env.transactions.create(expense(title: 'A')));
      final b = expectOk(await env.transactions.create(expense(title: 'B')));
      final pay = await income();

      final change = expectOk(
        await env.transactions.changeCategory([a, b, pay], fuel),
      );
      expect(change.changed, 2);
      expect(change.skipped, 1); // income does not fit an expense category
      expect((await env.transactions.getById(a))!.categoryId, fuel);
      expect((await env.transactions.getById(pay))!.categoryId, salary);

      await env.transactions.undoCategoryChange(change.previous);
      expect((await env.transactions.getById(a))!.categoryId, groceries);
      expect((await env.transactions.getById(b))!.categoryId, groceries);
    });

    test('a category can be cleared, and a missing one is refused', () async {
      final a = expectOk(await env.transactions.create(expense()));
      expectOk(await env.transactions.changeCategory([a], null));
      expect((await env.transactions.getById(a))!.categoryId, isNull);
      expect(
        expectErr(await env.transactions.changeCategory([a], 'nope')),
        isA<ValidationFailure>(),
      );
    });

    test('already having the category is not a change', () async {
      final a = expectOk(await env.transactions.create(expense()));
      final change = expectOk(
        await env.transactions.changeCategory([a], groceries),
      );
      expect(change.changed, 0);
      expect(change.skipped, 0);
    });
  });

  test('escapeLike escapes wildcards and backslashes', () {
    expect(escapeLike(r'50%_\'), r'50\%\_\\');
  });
}
