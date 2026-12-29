import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/app_database.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/foundation/data/profile_repository.dart';
import 'package:finance_planner/features/savings/data/savings_repository.dart';
import 'package:finance_planner/features/simulator/domain/simulator_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reads the real figures the what-if simulator starts from: the average of
/// the last three full months (transfers left out, amounts in the default
/// currency) and today's balance of the accounts in that currency.
class SimulatorRepository {
  SimulatorRepository(this._db, this._profiles);

  final AppDatabase _db;
  final ProfileRepository _profiles;

  Future<SimBaseline> baseline({DateTime? today}) async {
    final currency = await _profiles.defaultCurrency();
    final end = firstOfMonth(today ?? DateTime.now());
    final start = DateTime(end.year, end.month - 3);
    final variables = [
      Variable.withString(formatIsoDate(start)),
      Variable.withString(formatIsoDate(end)),
    ];

    final monthRows = await _db
        .customSelect(
          'SELECT COUNT(DISTINCT substr(occurred_on, 1, 7)) AS n '
          'FROM transactions WHERE deleted_at IS NULL '
          "AND tx_type IN ('income', 'expense') "
          'AND occurred_on >= ? AND occurred_on < ?',
          variables: variables,
        )
        .getSingle();
    final months = monthRows.read<int>('n');

    var income = 0;
    final categories = <CategoryAverage>[];
    if (months > 0) {
      final incomeRow = await _db
          .customSelect(
            'SELECT COALESCE(SUM(base_amount_minor), 0) AS total '
            "FROM transactions WHERE deleted_at IS NULL AND tx_type = 'income' "
            'AND occurred_on >= ? AND occurred_on < ?',
            variables: variables,
          )
          .getSingle();
      income = (incomeRow.read<int>('total') / months).round();
      final rows = await _db
          .customSelect(
            'SELECT t.category_id AS category_id, c.name AS name, '
            'SUM(t.base_amount_minor) AS total '
            'FROM transactions t LEFT JOIN categories c '
            'ON c.id = t.category_id '
            "WHERE t.deleted_at IS NULL AND t.tx_type = 'expense' "
            'AND t.occurred_on >= ? AND t.occurred_on < ? '
            'GROUP BY t.category_id ORDER BY total DESC',
            variables: variables,
          )
          .get();
      for (final row in rows) {
        categories.add(
          CategoryAverage(
            key: row.readNullable<String>('category_id') ?? uncategorisedKey,
            name: row.readNullable<String>('name') ?? 'Uncategorised',
            minor: (row.read<int>('total') / months).round(),
          ),
        );
      }
    }

    final balance = await _db
        .customSelect(
          'SELECT COALESCE(SUM(a.opening_balance_minor '
          '+ COALESCE((SELECT SUM(CASE t.tx_type '
          "    WHEN 'income' THEN t.amount_minor ELSE -t.amount_minor END) "
          '  FROM transactions t '
          '  WHERE t.account_id = a.id AND t.deleted_at IS NULL), 0) '
          '+ COALESCE((SELECT SUM(t.amount_minor) FROM transactions t '
          "  WHERE t.to_account_id = a.id AND t.tx_type = 'transfer' "
          '  AND t.deleted_at IS NULL), 0)), 0) AS total '
          'FROM accounts a WHERE a.deleted_at IS NULL '
          'AND a.is_archived = 0 AND a.currency_code = ?',
          variables: [Variable.withString(currency)],
        )
        .getSingle();

    return SimBaseline(
      currencyCode: currency,
      monthsOfData: months,
      incomeMinor: income,
      categories: categories,
      startBalanceMinor: balance.read<int>('total'),
    );
  }
}

final simulatorRepositoryProvider = Provider<SimulatorRepository>(
  (ref) => SimulatorRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(profileRepositoryProvider),
  ),
);

/// What a commitment costs in an average month, or null for a custom
/// schedule that cannot be averaged simply.
int? monthlyEquivalent(int amountMinor, CommitmentFrequency frequency) {
  switch (frequency) {
    case CommitmentFrequency.weekly:
      return (amountMinor * 52 / 12).round();
    case CommitmentFrequency.biweekly:
      return (amountMinor * 26 / 12).round();
    case CommitmentFrequency.monthly:
      return amountMinor;
    case CommitmentFrequency.quarterly:
      return (amountMinor / 3).round();
    case CommitmentFrequency.yearly:
      return (amountMinor / 12).round();
    default:
      return null;
  }
}

final simulatorBaselineProvider = FutureProvider.autoDispose<SimBaseline>((
  ref,
) async {
  final base = await ref.watch(simulatorRepositoryProvider).baseline();
  final commitments = await ref.watch(commitmentRepositoryProvider).getList();
  final goals = await ref.watch(savingsRepositoryProvider).watchGoals().first;
  final today = dateOnly(DateTime.now());
  return base.withExtras(
    commitments: [
      for (final c in commitments)
        if (c.isActive &&
            c.currencyCode == base.currencyCode &&
            monthlyEquivalent(c.expectedAmountMinor, c.frequency) != null)
          SimCommitment(
            id: c.id,
            name: c.name,
            monthlyMinor: monthlyEquivalent(
              c.expectedAmountMinor,
              c.frequency,
            )!,
          ),
    ],
    goals: [
      for (final g in goals)
        if (!g.isReached && g.currencyCode == base.currencyCode)
          SimGoal(
            id: g.id,
            name: g.name,
            remainingMinor: g.remainingMinor,
            paceMinorPerMonth: g.paceMinorPerMonth(today) < 0
                ? 0
                : g.paceMinorPerMonth(today),
          ),
    ],
  );
});

/// A saved scenario.
class SavedScenario {
  const SavedScenario({
    required this.id,
    required this.name,
    required this.months,
    required this.levers,
  });

  final String id;
  final String name;
  final int months;
  final List<Lever> levers;
}

/// Saves and lists what-if scenarios (the changes only, never results).
class ScenarioRepository {
  ScenarioRepository(this._db);

  final AppDatabase _db;

  Stream<List<SavedScenario>> watch() => _db
      .customSelect(
        'SELECT id, name, months, levers_json FROM simulator_scenarios '
        'WHERE deleted_at IS NULL ORDER BY updated_at DESC',
        readsFrom: {_db.simulatorScenarios},
      )
      .watch()
      .map((rows) => [for (final row in rows) _fromRow(row)]);

  SavedScenario _fromRow(QueryRow row) {
    var levers = <Lever>[];
    try {
      final decoded = jsonDecode(row.read<String>('levers_json'));
      if (decoded is List) {
        levers = [
          for (final item in decoded)
            if (item is Map<String, Object?>) Lever.fromJson(item),
        ];
      }
    } on Object {
      levers = [];
    }
    return SavedScenario(
      id: row.read<String>('id'),
      name: row.read<String>('name'),
      months: row.read<int>('months'),
      levers: levers,
    );
  }

  Future<Result<String>> save({
    required String name,
    required int months,
    required List<Lever> levers,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.length > 60) {
      return Result.err(
        const ValidationFailure('Give the scenario a name of up to 60 letters'),
      );
    }
    if (levers.isEmpty) {
      return Result.err(const ValidationFailure('Add a change first'));
    }
    final id = newId();
    final now = nowUtcMillis();
    await _db.customInsert(
      'INSERT INTO simulator_scenarios (id, created_at, updated_at, name, '
      'months, levers_json) VALUES (?, ?, ?, ?, ?, ?)',
      variables: [
        Variable.withString(id),
        Variable.withInt(now),
        Variable.withInt(now),
        Variable.withString(trimmed),
        Variable.withInt(months),
        Variable.withString(jsonEncode([for (final l in levers) l.toJson()])),
      ],
      updates: {_db.simulatorScenarios},
    );
    return Result.ok(id);
  }

  Future<void> delete(String id) => _db.customUpdate(
    'UPDATE simulator_scenarios SET deleted_at = ?, updated_at = ?, '
    'rev = rev + 1 WHERE id = ? AND deleted_at IS NULL',
    variables: [
      Variable.withInt(nowUtcMillis()),
      Variable.withInt(nowUtcMillis()),
      Variable.withString(id),
    ],
    updates: {_db.simulatorScenarios},
    updateKind: UpdateKind.update,
  );
}

final scenarioRepositoryProvider = Provider<ScenarioRepository>(
  (ref) => ScenarioRepository(ref.watch(appDatabaseProvider)),
);

final savedScenariosProvider = StreamProvider<List<SavedScenario>>(
  (ref) => ref.watch(scenarioRepositoryProvider).watch(),
);

/// The changes being tried; kept only while the app runs.
class SimLeversNotifier extends Notifier<List<Lever>> {
  @override
  List<Lever> build() => const [];

  void add(Lever lever) => state = [...state, lever];

  void remove(String id) => state = [
    for (final lever in state)
      if (lever.id != id) lever,
  ];

  void clear() => state = const [];

  void replaceAll(List<Lever> levers) => state = levers;
}

final simLeversProvider = NotifierProvider<SimLeversNotifier, List<Lever>>(
  SimLeversNotifier.new,
);

/// How many months ahead to look: 6, 12 or 24.
class SimMonthsNotifier extends Notifier<int> {
  @override
  int build() => 12;

  void set(int months) => state = months;
}

final simMonthsProvider = NotifierProvider<SimMonthsNotifier, int>(
  SimMonthsNotifier.new,
);
