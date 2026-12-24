import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/foundation/data/seeder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = TestEnv(createTestDatabase());
  });

  tearDown(() => env.close());

  test(
    'first run creates a profile, a Cash account and default categories',
    () async {
      await DatabaseSeeder(env.db).seedIfNeeded();

      expect(await env.profiles.defaultCurrency(), 'MYR');
      final accounts = await env.accounts.getWithBalances();
      expect(accounts.map((a) => a.account.name), ['Cash']);
      expect(accounts.single.balance.minorUnits, 0);

      final categories = await env.categories.getAll();
      for (final kind in CategoryKind.values) {
        expect(categories.where((c) => c.kind == kind), isNotEmpty);
      }
      expect(categories.every((c) => c.isDefault), isTrue);
    },
  );

  test('running it again changes nothing', () async {
    final seeder = DatabaseSeeder(env.db);
    await seeder.seedIfNeeded();
    final before = (await env.categories.getAll()).length;
    await seeder.seedIfNeeded();

    expect((await env.categories.getAll()).length, before);
    expect((await env.accounts.getWithBalances()).length, 1);
  });

  test('a deleted default category is not brought back', () async {
    final seeder = DatabaseSeeder(env.db);
    await seeder.seedIfNeeded();
    final id = await env.categoryId('Travel', CategoryKind.expense);
    expectOk(await env.categories.delete(id));

    await seeder.seedIfNeeded();
    final names = (await env.categories.getAll()).map((c) => c.name);
    expect(names, isNot(contains('Travel')));
  });
}
