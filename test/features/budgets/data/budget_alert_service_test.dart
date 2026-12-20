import 'dart:async';

import 'package:finance_planner/features/budgets/data/budget_alert_service.dart';
import 'package:finance_planner/features/budgets/data/budget_repository.dart';
import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';
import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/reminders/data/notification_settings_repository.dart';
import 'package:finance_planner/features/reminders/data/reminder_scheduler.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

class _Scheduler implements ReminderScheduler {
  final List<({int id, String title, String body, String payload})> shown = [];
  bool allowed = true;
  Object? failShowWith;

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) async {
    if (failShowWith != null) throw failShowWith!;
    shown.add((id: id, title: title, body: body, payload: payload));
  }

  @override
  Future<bool> notificationsAllowed() async => allowed;

  @override
  Future<bool> requestPermission() async => allowed;

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {}

  @override
  Stream<String> get taps => const Stream.empty();

  @override
  Future<String?> launchCommitmentId() async => null;
}

void main() {
  late TestEnv env;
  late BudgetRepository budgets;
  late NotificationSettingsRepository settings;
  late BudgetAlertStore store;
  late _Scheduler scheduler;
  late BudgetAlertService service;
  late String groceries;
  final now = DateTime(2026, 12, 20, 10);

  setUp(() async {
    env = await TestEnv.seeded();
    budgets = BudgetRepository(env.db, env.profiles);
    settings = NotificationSettingsRepository(env.db);
    store = BudgetAlertStore(env.db);
    scheduler = _Scheduler();
    service = BudgetAlertService(
      budgets: budgets,
      settings: settings,
      store: store,
      scheduler: scheduler,
      clock: () => now,
    );
    groceries = await env.categoryId('Groceries', CategoryKind.expense);
    expectOk(await budgets.setLimit(categoryId: groceries, limitMinor: 10000));
  });

  tearDown(() => env.close());

  Future<void> spend(int amount) async => expectOk(
        await env.transactions.create(
          TransactionInput(
            title: 'x',
            type: TxType.expense,
            occurredOn: DateTime(2026, 12, 10),
            accountId: await env.accountId('Cash'),
            categoryId: groceries,
            manualAmountMinor: amount,
          ),
        ),
      );

  Future<void> setEnabled(NotificationKind kind,
          {required bool enabled}) async =>
      expectOk(
        await settings.save(
          KindSetting(
            kind: kind,
            enabled: enabled,
            leadDays: 0,
            time: const ReminderTime(9, 0),
          ),
        ),
      );

  test('nothing is shown while spending is low', () async {
    await spend(1000);
    await service.check();
    expect(scheduler.shown, isEmpty);
  });

  test('crossing 80 percent shows one near alert with no amounts', () async {
    await spend(8500);
    await service.check();
    expect(scheduler.shown, hasLength(1));
    final alert = scheduler.shown.single;
    expect(alert.title, 'Groceries budget');
    expect(alert.body, 'Nearly used up this month');
    expect(alert.payload, budgetsPayload);
    expect(alert.title + alert.body, isNot(contains(RegExp(r'\d'))));
  });

  test('checking again does not repeat the alert', () async {
    await spend(8500);
    await service.check();
    await service.check();
    expect(scheduler.shown, hasLength(1));
  });

  test('going over later shows one more alert', () async {
    await spend(8500);
    await service.check();
    await spend(3000);
    await service.check();
    await service.check();
    expect(scheduler.shown.map((a) => a.body), [
      'Nearly used up this month',
      'Over budget this month',
    ]);
    expect(scheduler.shown.first.id, isNot(scheduler.shown.last.id));
  });

  test('a new month alerts again', () async {
    await spend(8500);
    await service.check();
    final january = BudgetAlertService(
      budgets: budgets,
      settings: settings,
      store: store,
      scheduler: scheduler,
      clock: () => DateTime(2027, 1, 20),
    );
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'x',
          type: TxType.expense,
          occurredOn: DateTime(2027, 1, 5),
          accountId: await env.accountId('Cash'),
          categoryId: groceries,
          manualAmountMinor: 9000,
        ),
      ),
    );
    await january.check();
    expect(scheduler.shown, hasLength(2));
  });

  test('turning a kind off silences it', () async {
    await setEnabled(NotificationKind.budgetNearLimit, enabled: false);
    await spend(8500);
    await service.check();
    expect(scheduler.shown, isEmpty);
    await setEnabled(NotificationKind.budgetExceeded, enabled: false);
    await spend(5000);
    await service.check();
    expect(scheduler.shown, isEmpty);
  });

  test('without permission nothing is shown or marked as sent', () async {
    scheduler.allowed = false;
    await spend(8500);
    await service.check();
    expect(scheduler.shown, isEmpty);
    expect(await store.sentFor('2026-12'), isEmpty);
    scheduler.allowed = true;
    await service.check();
    expect(scheduler.shown, hasLength(1));
  });

  test('a failure while showing is swallowed and retried next time', () async {
    await spend(8500);
    scheduler.failShowWith = StateError('plugin missing');
    await service.check();
    expect(await store.sentFor('2026-12'), isEmpty);
    scheduler.failShowWith = null;
    await service.check();
    expect(scheduler.shown, hasLength(1));
  });

  test('overlapping checks merge', () async {
    await spend(8500);
    await Future.wait([service.check(), service.check(), service.check()]);
    expect(scheduler.shown, hasLength(1));
  });

  group('BudgetAlertStore', () {
    test('remembers the level per category and month', () async {
      await store.markSent('2026-12', 'a', BudgetStatus.near);
      await store.markSent('2026-12', 'b', BudgetStatus.over);
      await store.markSent('2027-01', 'a', BudgetStatus.over);
      expect(await store.sentFor('2026-12'), {
        'a': BudgetStatus.near,
        'b': BudgetStatus.over,
      });
      expect(await store.sentFor('2027-01'), {'a': BudgetStatus.over});
      expect(await store.sentFor('2027-02'), isEmpty);
    });

    test('marking again replaces the level without a second row', () async {
      await store.markSent('2026-12', 'a', BudgetStatus.near);
      await store.markSent('2026-12', 'a', BudgetStatus.over);
      expect(await store.sentFor('2026-12'), {'a': BudgetStatus.over});
      final rows = await env.db
          .customSelect(
            'SELECT COUNT(*) AS n FROM application_preferences '
            "WHERE key LIKE 'budget_alert:%'",
          )
          .getSingle();
      expect(rows.read<int>('n'), 1);
    });
  });
}
