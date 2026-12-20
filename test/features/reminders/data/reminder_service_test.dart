import 'dart:async';

import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/reminders/data/notification_settings_repository.dart';
import 'package:finance_planner/features/reminders/data/reminder_scheduler.dart';
import 'package:finance_planner/features/reminders/data/reminder_service.dart';
import 'package:finance_planner/features/reminders/domain/reminder_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

class _FakeScheduler implements ReminderScheduler {
  final List<List<PlannedReminder>> calls = [];
  bool allowed = false;
  bool grants = true;
  int permissionRequests = 0;
  Object? failWith;
  Completer<void>? hold;

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {
    calls.add(reminders);
    final gate = hold;
    if (gate != null) await gate.future;
    if (failWith != null) throw failWith!;
  }

  final List<({int id, String title, String body, String payload})> shown = [];

  @override
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required String payload,
  }) async {
    shown.add((id: id, title: title, body: body, payload: payload));
  }

  @override
  Future<bool> notificationsAllowed() async {
    if (failWith != null) throw failWith!;
    return allowed;
  }

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    allowed = grants;
    return grants;
  }

  @override
  Stream<String> get taps => const Stream.empty();

  @override
  Future<String?> launchCommitmentId() async => null;
}

void main() {
  late TestEnv env;
  late NotificationSettingsRepository settings;
  late CommitmentRepository commitments;
  late _FakeScheduler scheduler;
  late ReminderService service;
  final now = DateTime(2026, 12, 20, 8);

  setUp(() async {
    env = await TestEnv.seeded();
    settings = NotificationSettingsRepository(env.db);
    commitments = CommitmentRepository(env.db, env.profiles, env.transactions);
    scheduler = _FakeScheduler();
    service = ReminderService(
      settings: settings,
      commitments: commitments,
      scheduler: scheduler,
      clock: () => now,
    );
  });

  tearDown(() => env.close());

  Future<String> createRent() async => expectOk(
        await commitments.create(
          CommitmentInput(
            name: 'Rent',
            expectedAmountMinor: 120000,
            frequency: CommitmentFrequency.monthly,
            rule: RecurrenceRule.forFrequency(CommitmentFrequency.monthly),
            startDate: DateTime(2026, 12, 25),
            accountId: await env.accountId('Cash'),
            categoryId:
                await env.categoryId('Subscriptions', CategoryKind.commitment),
          ),
          today: now,
        ),
      );

  test('plans the reminders for upcoming due dates', () async {
    await createRent();
    await service.replan();
    final planned = scheduler.calls.single;
    expect(planned, hasLength(12)); // 4 due dates in range, 3 kinds each
    expect(planned.first.title, 'Rent');
    expect(planned.first.at, DateTime(2026, 12, 22, 9));
    expect(planned.first.body, 'Due in 3 days, 25 Dec 2026');
    expect(planned.every((r) => r.at.isAfter(now)), isTrue);
  });

  test('never puts an amount in a notification', () async {
    await createRent();
    await service.replan();
    for (final r in scheduler.calls.single) {
      expect('${r.title} ${r.body}', isNot(contains('1200')));
      expect('${r.title} ${r.body}', isNot(contains('RM')));
    }
  });

  test('a paid due date is no longer reminded', () async {
    final id = await createRent();
    final first = (await commitments.get(id))!.schedules.first;
    expectOk(
      await commitments.markPaid(
        PaymentInput(
          scheduleId: first.id,
          amountMinor: 120000,
          paidOn: now,
        ),
      ),
    );
    await service.replan();
    final planned = scheduler.calls.single;
    expect(planned, hasLength(9));
    expect(planned.first.at, DateTime(2027, 1, 22, 9));
  });

  test('a part-paid due date is still reminded', () async {
    final id = await createRent();
    final first = (await commitments.get(id))!.schedules.first;
    expectOk(
      await commitments.markPaid(
        PaymentInput(scheduleId: first.id, amountMinor: 1000, paidOn: now),
      ),
    );
    await service.replan();
    expect(scheduler.calls.single, hasLength(12));
  });

  test('turning every kind off plans nothing', () async {
    await createRent();
    for (final kind in NotificationKind.values) {
      expectOk(
        await settings.save(
          KindSetting(
            kind: kind,
            enabled: false,
            leadDays: 3,
            time: const ReminderTime(9, 0),
          ),
        ),
      );
    }
    await service.replan();
    expect(scheduler.calls.single, isEmpty);
  });

  test('an empty plan still replaces what the system holds', () async {
    await service.replan();
    expect(scheduler.calls, hasLength(1));
    expect(scheduler.calls.single, isEmpty);
  });

  test('a scheduler failure is swallowed', () async {
    await createRent();
    scheduler.failWith = StateError('plugin missing');
    await service.replan();
    expect(scheduler.calls, hasLength(1));
  });

  test('overlapping calls merge into one follow-up plan', () async {
    await createRent();
    final gate = Completer<void>();
    scheduler.hold = gate;
    final a = service.replan();
    final b = service.replan();
    final c = service.replan();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(scheduler.calls, hasLength(1)); // still inside the first plan
    scheduler.hold = null;
    gate.complete();
    await Future.wait([a, b, c]);
    expect(scheduler.calls, hasLength(2)); // not three
  });

  test('a later call plans again once the first has finished', () async {
    await service.replan();
    await service.replan();
    expect(scheduler.calls, hasLength(2));
  });

  group('ensurePermission', () {
    test('does not ask when already allowed', () async {
      scheduler.allowed = true;
      expect(await service.ensurePermission(), isTrue);
      expect(scheduler.permissionRequests, 0);
    });

    test('asks once when not allowed', () async {
      expect(await service.ensurePermission(), isTrue);
      expect(scheduler.permissionRequests, 1);
    });

    test('reports a refusal', () async {
      scheduler.grants = false;
      expect(await service.ensurePermission(), isFalse);
    });

    test('a failing plugin means no permission, not a crash', () async {
      scheduler.failWith = StateError('plugin missing');
      expect(await service.ensurePermission(), isFalse);
    });
  });
}
