import 'dart:async';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/database/database_provider.dart';
import 'package:finance_planner/core/dates/local_date.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/backup/data/restore_gate.dart';
import 'package:finance_planner/features/budgets/data/budget_alert_service.dart';
import 'package:finance_planner/features/commitments/data/commitment_providers.dart';
import 'package:finance_planner/features/documents/data/document_providers.dart';
import 'package:finance_planner/features/foundation/data/seeder.dart';
import 'package:finance_planner/features/income/data/income_repository.dart';
import 'package:finance_planner/features/reminders/data/reminder_service.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the database and creates first-run data before the app is shown, so
/// a failure produces a clear screen instead of a broken first query later.
final databaseReadyProvider = FutureProvider<void>((ref) async {
  final database = ref.watch(appDatabaseProvider);
  await database.customSelect('SELECT 1').get();
  await DatabaseSeeder(database).seedIfNeeded();
  // Keep every active commitment's schedule 12 months ahead. Never blocks or
  // fails startup.
  unawaited(
    ref
        .read(commitmentRepositoryProvider)
        .extendSchedules(today: dateOnly(DateTime.now()))
        .then<void>((_) {}, onError: (Object _) {}),
  );
  // Same for recurring incomes: their expected dates stay 12 months ahead.
  unawaited(
    ref
        .read(incomeRepositoryProvider)
        .extendSchedules(today: dateOnly(DateTime.now()))
        .then<void>((_) {}, onError: (Object _) {}),
  );
  // Reminder notifications: keep them planned, and open the commitment (or the
  // budgets) when one is tapped. Never blocks or fails startup.
  startReminders(
    ref,
    open: (payload) => unawaited(
      ref
          .read(appRouterProvider)
          .push<void>(
            payload == budgetsPayload
                ? AppRoutes.budgets
                : payload == savingsPayload
                ? AppRoutes.savings
                : payload.startsWith(documentPayloadPrefix)
                ? AppRoutes.document(
                    payload.substring(documentPayloadPrefix.length),
                  )
                : AppRoutes.commitment(payload),
          ),
    ),
  );
  // Budget alerts: shown when spending crosses a line. Never fails startup.
  startBudgetAlerts(ref);
  // Looks for an earlier Google sign-in without showing anything, so More
  // shows the account straight away. Never blocks or fails startup.
  try {
    ref.read(accountProvider);
  } on Object {
    // The app works without a Google account.
  }
  // Housekeeping for scanned files. Never blocks or fails startup.
  unawaited(
    ref
        .read(documentRepositoryProvider)
        .reconcileFiles()
        .then<void>((_) {}, onError: (Object _) {}),
  );
});

class StartupGate extends ConsumerWidget {
  const StartupGate({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // While a restore replaces the data, nothing may be on screen reading it.
    if (ref.watch(restoreInProgressProvider)) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Restoring your data…'),
            ],
          ),
        ),
      );
    }
    final ready = ref.watch(databaseReadyProvider);
    return ready.when(
      data: (_) => child,
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, stack) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 48),
                const SizedBox(height: 16),
                Text(
                  'The app could not open its database.',
                  style: Theme.of(context).textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your data has not been changed. Restart the app; if this '
                  'continues, restore from a backup.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(databaseReadyProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
