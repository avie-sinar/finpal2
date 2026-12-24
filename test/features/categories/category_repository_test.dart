import 'package:drift/drift.dart' show Variable;
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.seeded();
  });

  tearDown(() => env.close());

  test('creates a category and lists it', () async {
    final created = expectOk(
      await env.categories.create(
        name: '  Pets ',
        kind: CategoryKind.expense,
        iconKey: 'pets',
        colorValue: 0xFF123456,
      ),
    );
    expect(created.name, 'Pets');
    expect(created.isDefault, isFalse);
    expect(created.colorValue, 0xFF123456);
    final all = await env.categories.getAll();
    expect(all.map((c) => c.name), contains('Pets'));
  });

  test('rejects empty and duplicate names, ignoring case', () async {
    expect(
      expectErr(
        await env.categories.create(name: '  ', kind: CategoryKind.expense),
      ),
      isA<ValidationFailure>(),
    );
    expect(
      expectErr(
        await env.categories.create(
          name: 'groceries',
          kind: CategoryKind.expense,
        ),
      ),
      isA<ConflictFailure>(),
    );
  });

  test('the same name is allowed under another kind', () async {
    expectOk(
      await env.categories.create(name: 'Rent', kind: CategoryKind.income),
    );
  });

  test(
    'subcategories must match the parent kind and stay one level deep',
    () async {
      final food = await env.categoryId('Food & drinks', CategoryKind.expense);
      final salary = await env.categoryId('Salary', CategoryKind.income);

      final child = expectOk(
        await env.categories.create(
          name: 'Coffee',
          kind: CategoryKind.expense,
          parentId: food,
        ),
      );
      expect(child.isSubcategory, isTrue);

      expect(
        expectErr(
          await env.categories.create(
            name: 'Wrong',
            kind: CategoryKind.expense,
            parentId: salary,
          ),
        ),
        isA<ValidationFailure>(),
      );
      expect(
        expectErr(
          await env.categories.create(
            name: 'Too deep',
            kind: CategoryKind.expense,
            parentId: child.id,
          ),
        ),
        isA<ValidationFailure>(),
      );
      // A category that has subcategories cannot become one itself.
      final shopping = await env.categoryId('Shopping', CategoryKind.expense);
      expect(
        expectErr(
          await env.categories.update(
            food,
            name: 'Food & drinks',
            parentId: shopping,
          ),
        ),
        isA<ValidationFailure>(),
      );
    },
  );

  test('renaming keeps the kind and bumps the revision', () async {
    final id = await env.categoryId('Fuel', CategoryKind.expense);
    final updated = expectOk(
      await env.categories.update(id, name: 'Petrol', colorValue: 0xFF000001),
    );
    expect(updated.name, 'Petrol');
    expect(updated.kind, CategoryKind.expense);
    final rows = await env.db
        .customSelect(
          'SELECT rev FROM categories WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .get();
    expect(rows.single.data['rev'], 2);
  });

  test('deleting an unused category hides it', () async {
    final id = await env.categoryId('Travel', CategoryKind.expense);
    expectOk(await env.categories.delete(id));
    expect((await env.categories.getAll()).any((c) => c.id == id), isFalse);
    // The name can be used again.
    expectOk(
      await env.categories.create(name: 'Travel', kind: CategoryKind.expense),
    );
  });

  test('a category used by a transaction cannot be deleted', () async {
    final groceries = await env.categoryId('Groceries', CategoryKind.expense);
    final cash = await env.accountId('Cash');
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'Market',
          type: TxType.expense,
          occurredOn: DateTime(2026, 12, 17),
          accountId: cash,
          categoryId: groceries,
          manualAmountMinor: 1000,
        ),
      ),
    );
    expect(
      expectErr(await env.categories.delete(groceries)),
      isA<ConflictFailure>(),
    );
    expect(
      (await env.categories.getAll()).any((c) => c.id == groceries),
      isTrue,
    );
  });

  test('a category with subcategories cannot be deleted', () async {
    final food = await env.categoryId('Food & drinks', CategoryKind.expense);
    expectOk(
      await env.categories.create(
        name: 'Coffee',
        kind: CategoryKind.expense,
        parentId: food,
      ),
    );
    expect(
      expectErr(await env.categories.delete(food)),
      isA<ConflictFailure>(),
    );
  });
}
