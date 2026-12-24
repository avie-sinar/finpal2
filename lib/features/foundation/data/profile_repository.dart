import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The currency used when nothing else is chosen: reports, budgets and the
/// base value of foreign-currency transactions are all expressed in it.
const String fallbackDefaultCurrency = 'MYR';

class ProfileRepository {
  ProfileRepository(this._db);

  final AppDatabase _db;

  Future<String> defaultCurrency() async {
    final rows = await _db
        .customSelect(
          'SELECT currency_code FROM profiles WHERE deleted_at IS NULL '
          'ORDER BY created_at LIMIT 1',
          readsFrom: {_db.profiles},
        )
        .get();
    if (rows.isEmpty) return fallbackDefaultCurrency;
    return rows.first.data['currency_code']! as String;
  }
}

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(appDatabaseProvider)),
);

final defaultCurrencyProvider = FutureProvider<String>(
  (ref) => ref.watch(profileRepositoryProvider).defaultCurrency(),
);
