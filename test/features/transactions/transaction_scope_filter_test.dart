import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_filter.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

void main() {
  late TestEnv env;
  late String groceries;
  late String fuel;
  late String snacks;

  setUp(() async {
    env = await TestEnv.seeded();
    groceries = await env.categoryId('Groceries', CategoryKind.expense);
    fuel = await env.categoryId('Fuel', CategoryKind.expense);
    snacks = expectOk(
      await env.categories.create(
        name: 'Snacks',
        kind: CategoryKind.expense,
        parentId: groceries,
      ),
    ).id;
    Future<void> add(String title, String? category) async {
      expectOk(
        await env.transactions.create(
          TransactionInput(
            title: title,
            type: TxType.expense,
            occurredOn: DateTime(2026, 12, 10),
            accountId: await env.accountId('Cash'),
            categoryId: category,
            manualAmountMinor: 100,
          ),
        ),
      );
    }

    await add('Rice', groceries);
    await add('Crisps', snacks);
    await add('Petrol', fuel);
    await add('Mystery', null);
  });

  tearDown(() => env.close());

  Future<List<String>> titles(TransactionFilter filter) async =>
      (await env.transactions.watch(filter).first).map((t) => t.title).toList()
        ..sort();

  test('a set of categories matches any of them', () async {
    expect(
      await titles(TransactionFilter(categoryIds: {groceries, snacks})),
      ['Crisps', 'Rice'],
    );
    expect(await titles(TransactionFilter(categoryIds: {fuel})), ['Petrol']);
  });

  test('uncategorised only matches transactions with no category', () async {
    expect(
      await titles(const TransactionFilter(uncategorisedOnly: true)),
      ['Mystery'],
    );
  });

  test('no set means no restriction', () async {
    expect(await titles(const TransactionFilter()), hasLength(4));
  });

  test('the scope counts as a filter and can be cleared', () {
    final scoped = TransactionFilter(
      categoryIds: {groceries},
      scopeLabel: 'Groceries',
    );
    expect(scoped.isFiltered, isTrue);
    final cleared = scoped.copyWith(clearScope: true);
    expect(cleared.isFiltered, isFalse);
    expect(cleared.categoryIds, isEmpty);
    expect(cleared.scopeLabel, isNull);
  });

  test('changing another filter keeps the scope', () {
    final scoped = TransactionFilter(
      categoryIds: {groceries},
      uncategorisedOnly: false,
      scopeLabel: 'Groceries',
    ).copyWith(type: TxType.expense);
    expect(scoped.categoryIds, {groceries});
    expect(scoped.scopeLabel, 'Groceries');
  });
}
