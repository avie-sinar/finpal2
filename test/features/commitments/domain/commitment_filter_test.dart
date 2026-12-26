import 'package:finance_planner/features/commitments/domain/commitment_filter.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:flutter_test/flutter_test.dart';

LedgerCommitment _c(
  String name, {
  int amount = 15000,
  String currency = 'MYR',
  DateTime? next,
  bool active = true,
  CommitmentFrequency frequency = CommitmentFrequency.monthly,
  String? provider,
  String? categoryId,
  String? categoryName,
  String? accountId,
}) => LedgerCommitment(
  id: name,
  name: name,
  expectedAmountMinor: amount,
  currencyCode: currency,
  frequency: frequency,
  rule: RecurrenceRule.forFrequency(frequency),
  startDate: DateTime(2026, 1, 1),
  isActive: active,
  nextDueDate: next,
  provider: provider,
  categoryId: categoryId,
  categoryName: categoryName,
  accountId: accountId,
);

void main() {
  final today = DateTime(2026, 12, 20);
  final items = [
    _c(
      'Car loan',
      amount: 85000,
      next: DateTime(2026, 12, 1),
      provider: 'Maybank',
      categoryId: 'loans',
      categoryName: 'Loans',
      accountId: 'bank',
    ),
    _c('Netflix', amount: 5500, next: DateTime(2026, 12, 25), provider: 'NFLX'),
    _c('Gym', amount: 15000, next: today, categoryId: 'health'),
    _c('Insurance', amount: 120000, frequency: CommitmentFrequency.yearly),
    _c('Old phone plan', amount: 5000, active: false),
    _c('Tokyo hotel', amount: 200, currency: 'JPY', next: DateTime(2027, 1, 5)),
  ];

  List<String> names(CommitmentFilter filter) => [
    for (final c in filter.apply(items, today)) c.name,
  ];

  test('no filter keeps everything in order', () {
    expect(names(const CommitmentFilter()), [for (final c in items) c.name]);
    expect(const CommitmentFilter().isFiltered, isFalse);
  });

  group('text search', () {
    test('matches name, provider and category, ignoring case', () {
      expect(names(const CommitmentFilter(query: 'NETFLIX')), ['Netflix']);
      expect(names(const CommitmentFilter(query: 'maybank')), ['Car loan']);
      expect(names(const CommitmentFilter(query: 'loans')), ['Car loan']);
      expect(names(const CommitmentFilter(query: 'zzz')), isEmpty);
    });
  });

  group('amount search', () {
    test('an exact amount', () {
      expect(names(const CommitmentFilter(query: '55')), ['Netflix']);
      expect(names(const CommitmentFilter(query: '150')), ['Gym']);
    });

    test('less than and less or equal', () {
      expect(names(const CommitmentFilter(query: '<55')), ['Old phone plan']);
      expect(names(const CommitmentFilter(query: '<=55')), [
        'Netflix',
        'Old phone plan',
      ]);
    });

    test('more than and more or equal', () {
      expect(names(const CommitmentFilter(query: '>850')), ['Insurance']);
      expect(names(const CommitmentFilter(query: '>=850')), [
        'Car loan',
        'Insurance',
      ]);
    });

    test('a range', () {
      expect(names(const CommitmentFilter(query: '50..150')), [
        'Netflix',
        'Gym',
        'Old phone plan',
      ]);
    });

    test('a zero-decimal currency compares in whole units', () {
      expect(names(const CommitmentFilter(query: '200')), ['Tokyo hotel']);
      expect(names(const CommitmentFilter(query: '>=200')), [
        'Car loan',
        'Insurance',
        'Tokyo hotel',
      ]);
    });

    test('a plain number also searches text', () {
      final hit = const CommitmentFilter(
        query: '2026',
      ).apply([_c('Plan 2026', amount: 100), _c('Other', amount: 100)], today);
      expect(hit.map((c) => c.name), ['Plan 2026']);
    });
  });

  group('status', () {
    test('overdue, due today, coming up, nothing left and paused', () {
      expect(
        names(const CommitmentFilter(status: CommitmentStatusFilter.overdue)),
        ['Car loan'],
      );
      expect(
        names(const CommitmentFilter(status: CommitmentStatusFilter.dueToday)),
        ['Gym'],
      );
      expect(
        names(const CommitmentFilter(status: CommitmentStatusFilter.comingUp)),
        ['Netflix', 'Tokyo hotel'],
      );
      expect(
        names(const CommitmentFilter(status: CommitmentStatusFilter.finished)),
        ['Insurance'],
      );
      expect(
        names(const CommitmentFilter(status: CommitmentStatusFilter.paused)),
        ['Old phone plan'],
      );
    });
  });

  test('frequency, category and account filters combine', () {
    expect(
      names(const CommitmentFilter(frequency: CommitmentFrequency.yearly)),
      ['Insurance'],
    );
    expect(names(const CommitmentFilter(categoryId: 'health')), ['Gym']);
    expect(names(const CommitmentFilter(accountId: 'bank')), ['Car loan']);
    expect(
      names(
        const CommitmentFilter(
          query: '>=100',
          frequency: CommitmentFrequency.monthly,
          categoryId: 'health',
        ),
      ),
      ['Gym'],
    );
    expect(
      names(const CommitmentFilter(query: '<10', categoryId: 'health')),
      isEmpty,
    );
  });

  test('copyWith can clear single filters', () {
    const filter = CommitmentFilter(
      frequency: CommitmentFrequency.yearly,
      categoryId: 'x',
      accountId: 'y',
    );
    expect(filter.copyWith(clearFrequency: true).frequency, isNull);
    expect(filter.copyWith(clearCategory: true).categoryId, isNull);
    expect(filter.copyWith(clearAccount: true).accountId, isNull);
    expect(filter.hasFilters, isTrue);
    expect(const CommitmentFilter(query: 'a').hasFilters, isFalse);
  });
}
