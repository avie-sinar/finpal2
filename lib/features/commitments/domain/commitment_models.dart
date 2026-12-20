import 'package:finance_planner/features/commitments/domain/recurrence.dart';
import 'package:finance_planner/features/commitments/domain/schedule_status.dart';

/// Everything the user enters for a commitment. The currency is not part of
/// it: it follows the chosen account, or the default currency without one.
class CommitmentInput {
  const CommitmentInput({
    required this.name,
    required this.expectedAmountMinor,
    required this.frequency,
    required this.rule,
    required this.startDate,
    this.endDate,
    this.accountId,
    this.categoryId,
    this.description,
    this.provider,
    this.paymentMethod,
    this.reminderJson,
  });

  final String name;

  /// Must be above zero.
  final int expectedAmountMinor;
  final CommitmentFrequency frequency;
  final RecurrenceRule rule;

  /// The first due date (on or after this day the rule produces dates).
  final DateTime startDate;
  final DateTime? endDate;
  final String? accountId;
  final String? categoryId;
  final String? description;
  final String? provider;
  final String? paymentMethod;

  /// Reminder settings; written and read by the reminder delivery (4d).
  final String? reminderJson;
}

/// A commitment as listed and shown.
class LedgerCommitment {
  const LedgerCommitment({
    required this.id,
    required this.name,
    required this.expectedAmountMinor,
    required this.currencyCode,
    required this.frequency,
    required this.rule,
    required this.startDate,
    required this.isActive,
    this.endDate,
    this.categoryId,
    this.categoryName,
    this.accountId,
    this.accountName,
    this.description,
    this.provider,
    this.paymentMethod,
    this.reminderJson,
    this.nextDueDate,
  });

  final String id;
  final String name;
  final int expectedAmountMinor;
  final String currencyCode;
  final CommitmentFrequency frequency;
  final RecurrenceRule rule;
  final DateTime startDate;
  final DateTime? endDate;
  final bool isActive;
  final String? categoryId;
  final String? categoryName;
  final String? accountId;
  final String? accountName;
  final String? description;
  final String? provider;
  final String? paymentMethod;
  final String? reminderJson;

  /// The earliest due date that is not skipped and not fully paid, if any.
  final DateTime? nextDueDate;
}

/// One recorded payment against a schedule row.
class PaymentItem {
  const PaymentItem({
    required this.id,
    required this.scheduleId,
    required this.paidOn,
    required this.amountMinor,
    required this.transactionId,
  });

  final String id;
  final String scheduleId;
  final DateTime paidOn;
  final int amountMinor;
  final String transactionId;
}

/// One due date of a commitment, with what has been paid against it.
class ScheduleItem {
  const ScheduleItem({
    required this.id,
    required this.commitmentId,
    required this.dueDate,
    required this.expectedMinor,
    required this.skipped,
    required this.paidMinor,
    this.payments = const [],
  });

  final String id;
  final String commitmentId;
  final DateTime dueDate;
  final int expectedMinor;
  final bool skipped;
  final int paidMinor;
  final List<PaymentItem> payments;

  ScheduleStatus statusOn(DateTime today) => deriveScheduleStatus(
        skipped: skipped,
        expectedMinor: expectedMinor,
        paidMinor: paidMinor,
        dueDate: dueDate,
        today: today,
      );

  /// What is still to pay on this row; never negative.
  int get outstanding =>
      outstandingMinor(expectedMinor: expectedMinor, paidMinor: paidMinor);
}

/// An unpaid due date shown on the dashboard.
class DueSoonItem {
  const DueSoonItem({
    required this.scheduleId,
    required this.commitmentId,
    required this.name,
    required this.currencyCode,
    required this.dueDate,
    required this.outstandingMinor,
    required this.status,
  });

  final String scheduleId;
  final String commitmentId;
  final String name;
  final String currencyCode;
  final DateTime dueDate;

  /// What is still to pay on this row; above zero.
  final int outstandingMinor;
  final ScheduleStatus status;
}

class CommitmentDetail {
  const CommitmentDetail({required this.commitment, required this.schedules});

  final LedgerCommitment commitment;

  /// Oldest due date first.
  final List<ScheduleItem> schedules;
}

/// A payment the user records against a schedule row.
class PaymentInput {
  const PaymentInput({
    required this.scheduleId,
    required this.amountMinor,
    required this.paidOn,
    this.accountId,
    this.notes,
  });

  final String scheduleId;
  final int amountMinor;
  final DateTime paidOn;

  /// Overrides the commitment's own account.
  final String? accountId;
  final String? notes;
}
