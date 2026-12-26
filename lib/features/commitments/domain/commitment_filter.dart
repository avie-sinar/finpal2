import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/search/amount_query.dart';
import 'package:finance_planner/features/commitments/domain/commitment_models.dart';
import 'package:finance_planner/features/commitments/domain/recurrence.dart';

/// Which of the list's sections to show.
enum CommitmentStatusFilter {
  all('All'),
  overdue('Overdue'),
  dueToday('Due today'),
  comingUp('Coming up'),
  finished('Nothing left'),
  paused('Paused');

  const CommitmentStatusFilter(this.label);
  final String label;
}

/// What the commitments list shows: a search and a few filters.
class CommitmentFilter {
  const CommitmentFilter({
    this.query = '',
    this.status = CommitmentStatusFilter.all,
    this.frequency,
    this.categoryId,
    this.accountId,
  });

  /// Matched against name, provider, category, account, payment method and
  /// notes; or against the amount when it reads as one (`50`, `<=50`).
  final String query;
  final CommitmentStatusFilter status;
  final CommitmentFrequency? frequency;
  final String? categoryId;
  final String? accountId;

  bool get isFiltered =>
      query.trim().isNotEmpty ||
      status != CommitmentStatusFilter.all ||
      frequency != null ||
      categoryId != null ||
      accountId != null;

  /// Filters other than the search text, for the badge on the filter button.
  bool get hasFilters =>
      status != CommitmentStatusFilter.all ||
      frequency != null ||
      categoryId != null ||
      accountId != null;

  CommitmentFilter copyWith({
    String? query,
    CommitmentStatusFilter? status,
    CommitmentFrequency? frequency,
    String? categoryId,
    String? accountId,
    bool clearFrequency = false,
    bool clearCategory = false,
    bool clearAccount = false,
  }) {
    return CommitmentFilter(
      query: query ?? this.query,
      status: status ?? this.status,
      frequency: clearFrequency ? null : (frequency ?? this.frequency),
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      accountId: clearAccount ? null : (accountId ?? this.accountId),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CommitmentFilter &&
      other.query == query &&
      other.status == status &&
      other.frequency == frequency &&
      other.categoryId == categoryId &&
      other.accountId == accountId;

  @override
  int get hashCode =>
      Object.hash(query, status, frequency, categoryId, accountId);

  /// The commitments in [items] that pass, in their original order.
  List<LedgerCommitment> apply(List<LedgerCommitment> items, DateTime today) {
    final text = query.trim().toLowerCase();
    final amount = AmountQuery.parse(query);
    bool textMatches(LedgerCommitment c) {
      for (final field in [
        c.name,
        c.provider,
        c.categoryName,
        c.accountName,
        c.paymentMethod,
        c.description,
      ]) {
        if (field != null && field.toLowerCase().contains(text)) return true;
      }
      return false;
    }

    bool queryMatches(LedgerCommitment c) {
      if (text.isEmpty) return true;
      if (amount != null) {
        final exponent = currencyExponent(c.currencyCode);
        if (amount.matches(c.expectedAmountMinor, exponent: exponent)) {
          return true;
        }
        return amount.alsoMatchesText && textMatches(c);
      }
      return textMatches(c);
    }

    return [
      for (final item in items)
        if (queryMatches(item) &&
            _statusMatches(item, today) &&
            (frequency == null || item.frequency == frequency) &&
            (categoryId == null || item.categoryId == categoryId) &&
            (accountId == null || item.accountId == accountId))
          item,
    ];
  }

  bool _statusMatches(LedgerCommitment item, DateTime today) {
    if (status == CommitmentStatusFilter.all) return true;
    final next = item.nextDueDate;
    return switch (status) {
      CommitmentStatusFilter.all => true,
      CommitmentStatusFilter.paused => !item.isActive,
      CommitmentStatusFilter.finished => item.isActive && next == null,
      CommitmentStatusFilter.overdue =>
        item.isActive && next != null && next.isBefore(today),
      CommitmentStatusFilter.dueToday =>
        item.isActive && next != null && next == today,
      CommitmentStatusFilter.comingUp =>
        item.isActive && next != null && next.isAfter(today),
    };
  }
}
