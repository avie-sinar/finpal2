import 'package:drift/native.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/accounts/data/account_repository.dart';
import 'package:finance_planner/features/categories/data/category_repository.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/foundation/data/seeder.dart';
import 'package:finance_planner/features/transactions/data/transaction_repository.dart';

/// An in-memory database with foreign keys enforced, like the real one.
AppDatabase createTestDatabase() => AppDatabase(
      NativeDatabase.memory(
        setup: (raw) => raw.execute('PRAGMA foreign_keys = ON'),
      ),
    );

/// The value inside an [Ok]; fails the test if the result is an error.
T expectOk<T>(Result<T> result) {
  if (result is Ok<T>) return result.value;
  throw StateError('Expected Ok but got ${(result as Err<T>).failure.message}');
}

/// The failure inside an [Err]; fails the test if the result succeeded.
Failure expectErr<T>(Result<T> result) {
  if (result is Err<T>) return result.failure;
  throw StateError('Expected an error but the operation succeeded');
}

/// Repositories over one seeded test database.
class TestEnv {
  TestEnv(this.db)
      : profiles = ProfileRepository(db),
        accounts = AccountRepository(db),
        categories = CategoryRepository(db) {
    transactions = TransactionRepository(db, profiles);
  }

  final AppDatabase db;
  final ProfileRepository profiles;
  final AccountRepository accounts;
  final CategoryRepository categories;
  late final TransactionRepository transactions;

  /// Seeds first-run data and returns the environment.
  static Future<TestEnv> seeded() async {
    final env = TestEnv(createTestDatabase());
    await DatabaseSeeder(env.db).seedIfNeeded();
    return env;
  }

  Future<String> accountId(String name) async {
    final all = await accounts.getWithBalances();
    return all.firstWhere((item) => item.account.name == name).account.id;
  }

  Future<String> categoryId(String name, CategoryKind kind) async {
    final all = await categories.getAll();
    return all.firstWhere((c) => c.name == name && c.kind == kind).id;
  }

  Future<void> close() => db.close();
}
