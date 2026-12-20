import 'dart:convert';

import 'package:finance_planner/features/budgets/domain/budget_calculator.dart';

/// A budget notification to show.
class BudgetAlert {
  const BudgetAlert({required this.categoryId, required this.status});

  final String categoryId;

  /// [BudgetStatus.near] or [BudgetStatus.over].
  final BudgetStatus status;
}

/// Decides which alerts to show now. Pure.
///
/// Each category gets at most one "near" and one "over" alert per month:
/// [alreadySent] holds the highest level already shown. Changing a limit
/// afterwards does not bring an alert back for the same month.
List<BudgetAlert> decideBudgetAlerts({
  required List<BudgetLine> lines,
  required Map<String, BudgetStatus> alreadySent,
  required bool nearEnabled,
  required bool overEnabled,
}) {
  final alerts = <BudgetAlert>[];
  for (final line in lines) {
    final sent = alreadySent[line.categoryId];
    switch (line.status) {
      case BudgetStatus.over:
        if (overEnabled && sent != BudgetStatus.over) {
          alerts.add(
            BudgetAlert(categoryId: line.categoryId, status: BudgetStatus.over),
          );
        }
      case BudgetStatus.near:
        if (nearEnabled && sent == null) {
          alerts.add(
            BudgetAlert(categoryId: line.categoryId, status: BudgetStatus.near),
          );
        }
      case BudgetStatus.ok:
        break;
    }
  }
  return alerts;
}

/// A positive 31-bit notification id for a category, month and level
/// (FNV-1a).
int budgetAlertId(String monthKey, String categoryId, BudgetStatus status) {
  var hash = 0x811c9dc5;
  for (final byte
      in utf8.encode('budget:$monthKey:$categoryId:${status.name}')) {
    hash ^= byte;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// Text for an alert: the category name and the level, never an amount.
({String title, String body}) budgetAlertText(
        String category, BudgetStatus s) =>
    (
      title: '$category budget',
      body: s == BudgetStatus.over
          ? 'Over budget this month'
          : 'Nearly used up this month',
    );
