import 'package:drift/drift.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/foundation/data/currency_change_service.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

void main() {
  late TestEnv env;
  late CurrencyChangeService service;

  setUp(() async {
    env = await TestEnv.seeded();
    service = CurrencyChangeService(env.db, env.profiles);
  });

  tearDown(() => env.close());

  Future<Map<String, Object?>> row(String title) async {
    final result = await env.db
        .customSelect(
          'SELECT exchange_rate_micro, base_amount_minor FROM transactions '
          'WHERE title = ?',
          variables: [Variable.withString(title)],
        )
        .getSingle();
    return result.data;
  }

  test('re-values transactions and keeps exact amounts', () async {
    final dollar = expectOk(
      await env.accounts.create(
        name: 'Dollar',
        type: AccountType.values.first,
        currencyCode: 'USD',
        openingBalanceMinor: 0,
      ),
    );
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'ringgit',
          type: TxType.expense,
          occurredOn: DateTime(2026, 12, 10),
          accountId: await env.accountId('Cash'),
          manualAmountMinor: 10000,
        ),
      ),
    );
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: 'dollars',
          type: TxType.expense,
          occurredOn: DateTime(2026, 12, 11),
          accountId: dollar.id,
          manualAmountMinor: 1000,
          exchangeRateMicro: 4500000,
        ),
      ),
    );

    // 1 MYR = 0.22 USD
    final summary = expectOk(
      await service.change(newCurrency: 'USD', rateMicro: 220000),
    );

    expect(summary.transactions, 2);
    expect(await env.profiles.defaultCurrency(), 'USD');
    final ringgit = await row('ringgit');
    expect(ringgit['exchange_rate_micro'], 220000);
    expect(ringgit['base_amount_minor'], 2200);
    final dollars = await row('dollars');
    expect(dollars['exchange_rate_micro'], 1000000);
    expect(dollars['base_amount_minor'], 1000);
  });

  test('refuses the current currency and a rate of zero', () async {
    expectErr(await service.change(newCurrency: 'MYR', rateMicro: 1000000));
    expectErr(await service.change(newCurrency: 'USD', rateMicro: 0));
    expectErr(await service.change(newCurrency: 'XXX', rateMicro: 1000000));
    expect(await env.profiles.defaultCurrency(), 'MYR');
  });
}
