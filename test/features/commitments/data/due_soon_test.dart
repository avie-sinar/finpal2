import 'package:finance_planner/features/categories/domain/category.dart';
import 'package:finance_planner/features/commitments/data/commitment_repository.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../support/test_database.dart';

void main() {
  late TestEnv env;
  late CommitmentRepository repo;
  final today = DateTime(2026, 12, 20);

  setUp(() async {
    env = await TestEnv.seeded();
    repo = CommitmentRepository(env.db, env.profiles, env.transactions);
  });

  tearDown(() => env.close());

  Future<String> create(
    String name, {
    required DateTime start,
    CommitmentFrequency frequency = CommitmentFrequency.monthly,
    int amount = 10000,
  }) async =>
      expectOk(
        await repo.create(
          CommitmentInput(
            name: name,
            expectedAmountMinor: amount,
            frequency: frequency,
            rule: RecurrenceRule.forFrequency(frequency),
            startDate: start,
            accountId: await env.accountId('Cash'),
            categoryId:
                await env.categoryId('Subscriptions', CategoryKind.commitment),
          ),
          today: today,
        ),
      );

  test('lists overdue and soon-due rows, oldest first', () async {
    await create('Later', start: DateTime(2027, 1, 5));
    await create('Soon', start: DateTime(2026, 12, 25));
    await create('Late', start: DateTime(2026, 12, 10));
    final items = await repo.dueSoon(today: today);
    expect(items.map((i) => i.name), ['Late', 'Soon']);
    expect(items.first.status, ScheduleStatus.overdue);
    expect(items.last.status, ScheduleStatus.upcoming);
    expect(items.first.currencyCode, isNotEmpty);
  });

  test('a row exactly at the end of the window is included', () async {
    await create('Edge', start: DateTime(2027, 1, 3));
    expect(await repo.dueSoon(today: today), hasLength(1));
    expect(await repo.dueSoon(today: today, withinDays: 13), isEmpty);
  });

  test('paid, skipped, paused and deleted rows are left out', () async {
    final paid = await create('Paid', start: DateTime(2026, 12, 21));
    final skipped = await create('Skipped', start: DateTime(2026, 12, 21));
    final paused = await create('Paused', start: DateTime(2026, 12, 21));
    final gone = await create('Gone', start: DateTime(2026, 12, 21));
    expectOk(
      await repo.markPaid(
        PaymentInput(
          scheduleId: (await repo.get(paid))!.schedules.first.id,
          amountMinor: 10000,
          paidOn: today,
        ),
      ),
    );
    expectOk(
      await repo.skip((await repo.get(skipped))!.schedules.first.id,
          skipped: true),
    );
    expectOk(await repo.setActive(paused, active: false));
    expectOk(await repo.softDelete(gone));
    final names = (await repo.dueSoon(today: today)).map((i) => i.name);
    // Paid and skipped first rows are gone, but their later rows are far off.
    expect(names, isEmpty);
  });

  test('a part-paid row shows what is still to pay', () async {
    final id = await create('Rent', start: DateTime(2026, 12, 21));
    expectOk(
      await repo.markPaid(
        PaymentInput(
          scheduleId: (await repo.get(id))!.schedules.first.id,
          amountMinor: 4000,
          paidOn: today,
        ),
      ),
    );
    final item = (await repo.dueSoon(today: today)).single;
    expect(item.outstandingMinor, 6000);
    expect(item.status, ScheduleStatus.partial);
  });

  test('the limit caps the list', () async {
    for (var i = 0; i < 4; i++) {
      await create('C$i', start: DateTime(2026, 12, 21 + i));
    }
    expect(await repo.dueSoon(today: today, limit: 3), hasLength(3));
  });

  test('the stream updates when a payment is recorded', () async {
    final id = await create('Rent', start: DateTime(2026, 12, 21));
    final stream = repo.watchDueSoon(clock: () => today);
    final emissions = <int>[];
    final sub = stream.listen((items) => emissions.add(items.length));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expectOk(
      await repo.markPaid(
        PaymentInput(
          scheduleId: (await repo.get(id))!.schedules.first.id,
          amountMinor: 10000,
          paidOn: today,
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await sub.cancel();
    expect(emissions.first, 1);
    expect(emissions.last, 0);
  });
}
