import 'package:drift/drift.dart';
import 'package:finance_planner/core/database/custom_indexes.dart';
import 'package:finance_planner/core/database/migrations.dart';
import 'package:finance_planner/core/database/tables/commitment_tables.dart';
// Needed by the generated part file, which calls newId and nowUtcMillis
// directly for the clientDefault columns.
import 'package:finance_planner/core/database/tables/common.dart';
import 'package:finance_planner/core/database/tables/document_tables.dart';
import 'package:finance_planner/core/database/tables/foundation_tables.dart';
import 'package:finance_planner/core/database/tables/income_tables.dart';
import 'package:finance_planner/core/database/tables/planning_tables.dart';
import 'package:finance_planner/core/database/tables/savings_tables.dart';
import 'package:finance_planner/core/database/tables/simulator_tables.dart';
import 'package:finance_planner/core/database/tables/system_tables.dart';
import 'package:finance_planner/core/database/tables/transaction_tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Profiles,
    AppFiles,
    Accounts,
    Categories,
    Transactions,
    TransactionItems,
    Documents,
    DocumentPages,
    DocumentLabels,
    DocumentLabelLinks,
    TransactionDocuments,
    RecurrenceRules,
    Commitments,
    CommitmentSchedules,
    CommitmentPayments,
    CommitmentDocuments,
    RecurringIncomes,
    IncomeSchedules,
    Budgets,
    BudgetCategories,
    MonthlyPlans,
    PlannedExpenses,
    SimulatorScenarios,
    SavingsGoals,
    SavingsGoalEntries,
    NotificationSettings,
    ApplicationPreferences,
    SyncMetadata,
    ChangeLog,
    BackupHistory,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Current schema version. Bump together with a [migrationSteps] entry.
  static const int currentSchemaVersion = 8;

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      for (final statement in customIndexStatements) {
        await customStatement(statement);
      }
    },
    onUpgrade: (m, from, to) => runMigrations(m, this, from, to),
    beforeOpen: (details) async {
      // SQLite ignores foreign keys unless this is set per connection.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
