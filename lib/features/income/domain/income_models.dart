import 'package:finance_planner/features/commitments/domain/recurrence.dart';

/// Everything the user enters for a recurring income.
class IncomeInput {
  const IncomeInput({
    required this.name,
    required this.expectedAmountMinor,
    required this.frequency,
    required this.rule,
    required this.startDate,
    required this.accountId,
    this.endDate,
    this.categoryId,
    this.note,
    this.isSalary = false,
  });

  final String name;
  final int expectedAmountMinor;
  final CommitmentFrequency frequency;
  final RecurrenceRule rule;
  final DateTime startDate;
  final DateTime? endDate;
  final String accountId;
  final String? categoryId;
  final String? note;
  final bool isSalary;
}

/// A recurring income as listed.
class IncomeItem {
  const IncomeItem({
    required this.id,
    required this.name,
    required this.expectedAmountMinor,
    required this.currencyCode,
    required this.frequency,
    required this.rule,
    required this.startDate,
    required this.endDate,
    required this.accountId,
    required this.accountName,
    required this.categoryId,
    required this.note,
    required this.isSalary,
    required this.isActive,
    required this.nextDue,
  });

  final String id;
  final String name;
  final int expectedAmountMinor;
  final String currencyCode;
  final CommitmentFrequency frequency;
  final RecurrenceRule rule;
  final DateTime startDate;
  final DateTime? endDate;
  final String? accountId;
  final String? accountName;
  final String? categoryId;
  final String? note;
  final bool isSalary;
  final bool isActive;

  /// The earliest due date that is neither received nor skipped.
  final DateTime? nextDue;
}

/// One expected receipt.
class IncomeDue {
  const IncomeDue({
    required this.id,
    required this.incomeId,
    required this.dueDate,
    required this.expectedAmountMinor,
    required this.skipped,
    required this.receivedOn,
    required this.receivedAmountMinor,
    required this.transactionId,
  });

  final String id;
  final String incomeId;
  final DateTime dueDate;
  final int expectedAmountMinor;
  final bool skipped;
  final DateTime? receivedOn;
  final int? receivedAmountMinor;
  final String? transactionId;

  bool get received => transactionId != null;

  /// Still waiting for the money: not received and not skipped.
  bool get open => !received && !skipped;
}

/// A recurring income with its due dates.
class IncomeDetail {
  const IncomeDetail({required this.item, required this.dues});

  final IncomeItem item;
  final List<IncomeDue> dues;
}

/// An open due date that falls in a month, for the Planner and Dashboard.
class ExpectedIncome {
  const ExpectedIncome({
    required this.incomeId,
    required this.scheduleId,
    required this.name,
    required this.dueDate,
    required this.amountMinor,
    required this.isSalary,
    required this.received,
    required this.currencyCode,
  });

  final String incomeId;
  final String scheduleId;
  final String currencyCode;
  final String name;
  final DateTime dueDate;
  final int amountMinor;
  final bool isSalary;
  final bool received;
}

/// What the user confirms when marking a due date received.
class ReceiptInput {
  const ReceiptInput({
    required this.scheduleId,
    required this.amountMinor,
    required this.receivedOn,
    this.accountId,
    this.notes,
  });

  final String scheduleId;
  final int amountMinor;
  final DateTime receivedOn;

  /// Overrides the income's account for this receipt.
  final String? accountId;
  final String? notes;
}
