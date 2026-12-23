import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/core/money/exchange_rate.dart';
import 'package:finance_planner/core/money/money.dart';
import 'package:finance_planner/core/money/quantity.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';

/// One item line as entered. [id] is set when editing an existing line.
class ItemInput {
  const ItemInput({
    required this.name,
    required this.quantityMilli,
    required this.unitPriceMinor,
    this.discountMinor = 0,
    this.id,
    this.categoryId,
    this.notes,
  });

  final String? id;
  final String name;
  final int quantityMilli;
  final int unitPriceMinor;
  final int discountMinor;
  final String? categoryId;
  final String? notes;
}

/// Everything the user enters for a transaction. The currency is not part of
/// it: a transaction always uses its account's currency.
class TransactionInput {
  const TransactionInput({
    required this.title,
    required this.type,
    required this.occurredOn,
    required this.accountId,
    this.toAccountId,
    this.categoryId,
    this.paymentMethod,
    this.notes,
    this.totalMode = TotalMode.manual,
    this.manualAmountMinor = 0,
    this.roundingAdjustmentMinor = 0,
    this.exchangeRateMicro,
    this.items = const [],
  });

  final String title;
  final TxType type;
  final DateTime occurredOn;
  final String accountId;
  final String? toAccountId;
  final String? categoryId;
  final String? paymentMethod;
  final String? notes;
  final TotalMode totalMode;

  /// The typed-in total; used when [totalMode] is manual.
  final int manualAmountMinor;

  /// Receipt rounding line; used when [totalMode] is from-items.
  final int roundingAdjustmentMinor;

  /// Minor-unit rate to the default currency. Required only when the
  /// account's currency differs from the default currency.
  final int? exchangeRateMicro;
  final List<ItemInput> items;
}

/// The amounts worked out from a [TransactionInput].
class TransactionTotals {
  const TransactionTotals({
    required this.amountMinor,
    required this.baseAmountMinor,
    required this.exchangeRateMicro,
    required this.roundingAdjustmentMinor,
    required this.itemTotalsMinor,
  });

  final int amountMinor;
  final int baseAmountMinor;
  final int exchangeRateMicro;
  final int roundingAdjustmentMinor;
  final List<int> itemTotalsMinor;
}

/// Works out the stored amounts and checks the numeric rules. Pure, so it is
/// tested without a database.
Result<TransactionTotals> computeTransactionTotals(
  TransactionInput input, {
  required String currencyCode,
  required String baseCurrency,
}) {
  if (input.type == TxType.transfer) {
    if (input.items.isNotEmpty) {
      return const Result.err(
        ValidationFailure('A transfer cannot have items'),
      );
    }
    if (input.totalMode != TotalMode.manual) {
      return const Result.err(
        ValidationFailure('A transfer needs a typed-in amount'),
      );
    }
  }

  final itemTotals = <int>[];
  for (final item in input.items) {
    if (item.name.trim().isEmpty) {
      return const Result.err(ValidationFailure('Every item needs a name'));
    }
    if (item.quantityMilli <= 0) {
      return const Result.err(
        ValidationFailure('Item quantities must be greater than zero'),
      );
    }
    if (item.unitPriceMinor < 0 || item.discountMinor < 0) {
      return const Result.err(
        ValidationFailure('Item prices and discounts cannot be negative'),
      );
    }
    final total = itemLineTotalMinor(
      quantityMilli: item.quantityMilli,
      unitPriceMinor: item.unitPriceMinor,
      discountMinor: item.discountMinor,
    );
    if (total < 0) {
      return const Result.err(
        ValidationFailure('An item discount is larger than the item price'),
      );
    }
    itemTotals.add(total);
  }

  final int amount;
  final int rounding;
  if (input.totalMode == TotalMode.fromItems) {
    if (input.items.isEmpty) {
      return const Result.err(
        ValidationFailure('Add at least one item, or type the total yourself'),
      );
    }
    rounding = input.roundingAdjustmentMinor;
    amount = itemTotals.fold<int>(0, (sum, total) => sum + total) + rounding;
  } else {
    rounding = 0;
    amount = input.manualAmountMinor;
  }
  if (amount <= 0) {
    return const Result.err(
      ValidationFailure('Enter an amount greater than zero'),
    );
  }

  final int rate;
  final int base;
  if (currencyCode == baseCurrency) {
    rate = rateScale;
    base = amount;
  } else {
    final entered = input.exchangeRateMicro;
    if (entered == null || entered <= 0) {
      return Result.err(
        ValidationFailure('Enter the exchange rate to $baseCurrency'),
      );
    }
    rate = entered;
    base = Money(
      amount,
      currencyCode: currencyCode,
    ).convertTo(baseCurrency, rateMicro: rate).minorUnits;
  }

  return Result.ok(
    TransactionTotals(
      amountMinor: amount,
      baseAmountMinor: base,
      exchangeRateMicro: rate,
      roundingAdjustmentMinor: rounding,
      itemTotalsMinor: itemTotals,
    ),
  );
}
