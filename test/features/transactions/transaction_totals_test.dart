import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

TransactionInput _input({
  TxType type = TxType.expense,
  TotalMode mode = TotalMode.manual,
  int manual = 1250,
  int rounding = 0,
  int? rate,
  List<ItemInput> items = const [],
}) {
  return TransactionInput(
    title: 'Test',
    type: type,
    occurredOn: DateTime(2026, 12, 17),
    accountId: 'a',
    totalMode: mode,
    manualAmountMinor: manual,
    roundingAdjustmentMinor: rounding,
    exchangeRateMicro: rate,
    items: items,
  );
}

Result<TransactionTotals> _compute(
  TransactionInput input, {
  String currency = 'MYR',
}) =>
    computeTransactionTotals(
      input,
      currencyCode: currency,
      baseCurrency: 'MYR',
    );

void main() {
  test('a typed total in the default currency needs no rate', () {
    final totals = expectOk(_compute(_input()));
    expect(totals.amountMinor, 1250);
    expect(totals.baseAmountMinor, 1250);
    expect(totals.exchangeRateMicro, 1000000);
    expect(totals.roundingAdjustmentMinor, 0);
  });

  test('a total from items adds the lines and the rounding line', () {
    final totals = expectOk(
      _compute(
        _input(
          mode: TotalMode.fromItems,
          rounding: 2,
          items: const [
            // 2 x 3.50 = 7.00
            ItemInput(name: 'Rice', quantityMilli: 2000, unitPriceMinor: 350),
            // 1 x 10.00 - 1.00 discount = 9.00
            ItemInput(
              name: 'Oil',
              quantityMilli: 1000,
              unitPriceMinor: 1000,
              discountMinor: 100,
            ),
          ],
        ),
      ),
    );
    expect(totals.itemTotalsMinor, [700, 900]);
    expect(totals.amountMinor, 1602);
    expect(totals.roundingAdjustmentMinor, 2);
  });

  test('a typed total ignores the rounding field', () {
    final totals = expectOk(_compute(_input(rounding: 5)));
    expect(totals.roundingAdjustmentMinor, 0);
    expect(totals.amountMinor, 1250);
  });

  test('a foreign currency is converted with the entered rate', () {
    final totals = expectOk(
      _compute(_input(manual: 1000, rate: 4450000), currency: 'USD'),
    );
    expect(totals.amountMinor, 1000);
    expect(totals.baseAmountMinor, 4450);
    expect(totals.exchangeRateMicro, 4450000);
  });

  test('a foreign currency without a rate is rejected', () {
    expect(
      expectErr(_compute(_input(manual: 1000), currency: 'USD')).message,
      contains('exchange rate'),
    );
  });

  test('rejects a zero amount', () {
    expect(expectErr(_compute(_input(manual: 0))), isA<ValidationFailure>());
  });

  test('rejects from-items mode with no items', () {
    expect(
      expectErr(_compute(_input(mode: TotalMode.fromItems))),
      isA<ValidationFailure>(),
    );
  });

  test('rejects bad item lines', () {
    final cases = <ItemInput>[
      const ItemInput(name: ' ', quantityMilli: 1000, unitPriceMinor: 100),
      const ItemInput(name: 'x', quantityMilli: 0, unitPriceMinor: 100),
      const ItemInput(name: 'x', quantityMilli: 1000, unitPriceMinor: -1),
      const ItemInput(
        name: 'x',
        quantityMilli: 1000,
        unitPriceMinor: 100,
        discountMinor: 101,
      ),
    ];
    for (final item in cases) {
      expect(
        expectErr(_compute(_input(items: [item]))),
        isA<ValidationFailure>(),
      );
    }
  });

  test('a transfer cannot have items or a computed total', () {
    expect(
      expectErr(
        _compute(
          _input(
            type: TxType.transfer,
            items: const [
              ItemInput(name: 'x', quantityMilli: 1000, unitPriceMinor: 100),
            ],
          ),
        ),
      ),
      isA<ValidationFailure>(),
    );
    expect(
      expectErr(
        _compute(_input(type: TxType.transfer, mode: TotalMode.fromItems)),
      ),
      isA<ValidationFailure>(),
    );
  });
}
