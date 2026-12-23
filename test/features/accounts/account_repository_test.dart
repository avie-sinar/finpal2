import 'package:finance_planner/core/errors/result.dart';
import 'package:finance_planner/features/accounts/domain/finance_account.dart';
import 'package:finance_planner/features/transactions/domain/ledger_transaction.dart';
import 'package:finance_planner/features/transactions/domain/transaction_input.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/test_database.dart';

void main() {
  late TestEnv env;

  setUp(() async {
    env = await TestEnv.seeded();
  });

  tearDown(() => env.close());

  Future<FinanceAccount> newAccount(
    String name, {
    int opening = 0,
    String currency = 'MYR',
  }) async {
    return expectOk(
      await env.accounts.create(
        name: name,
        type: AccountType.bank,
        currencyCode: currency,
        openingBalanceMinor: opening,
      ),
    );
  }

  Future<void> add(
    String accountId,
    TxType type,
    int amount, {
    String? toAccountId,
  }) async {
    expectOk(
      await env.transactions.create(
        TransactionInput(
          title: type.label,
          type: type,
          occurredOn: DateTime(2026, 12, 17),
          accountId: accountId,
          toAccountId: toAccountId,
          manualAmountMinor: amount,
        ),
      ),
    );
  }

  Future<int> balanceOf(String id) async {
    final all = await env.accounts.getWithBalances();
    return all.firstWhere((i) => i.account.id == id).balance.minorUnits;
  }

  test('balance follows income, expenses and transfers', () async {
    final bank = await newAccount('Bank', opening: 50000);
    final savings = await newAccount('Savings');

    await add(bank.id, TxType.income, 10000);
    await add(bank.id, TxType.expense, 2500);
    await add(bank.id, TxType.transfer, 3000, toAccountId: savings.id);

    expect(await balanceOf(bank.id), 50000 + 10000 - 2500 - 3000);
    expect(await balanceOf(savings.id), 3000);
  });

  test(
    'a deleted transaction no longer counts, and undo brings it back',
    () async {
      final bank = await newAccount('Bank', opening: 1000);
      await add(bank.id, TxType.expense, 400);
      final list = await env.db
          .customSelect('SELECT id FROM transactions')
          .get();
      final txId = list.single.data['id']! as String;

      expectOk(await env.transactions.softDelete(txId));
      expect(await balanceOf(bank.id), 1000);

      expectOk(await env.transactions.restore(txId));
      expect(await balanceOf(bank.id), 600);
    },
  );

  test('names must be unique ignoring case', () async {
    await newAccount('Bank');
    expect(
      expectErr(
        await env.accounts.create(
          name: 'BANK',
          type: AccountType.cash,
          currencyCode: 'MYR',
          openingBalanceMinor: 0,
        ),
      ),
      isA<ConflictFailure>(),
    );
  });

  test('the currency is locked once an account has transactions', () async {
    final bank = await newAccount('Bank');
    // Free to change while empty.
    expectOk(
      await env.accounts.update(
        bank.id,
        name: 'Bank',
        type: AccountType.bank,
        currencyCode: 'SGD',
        openingBalanceMinor: 0,
      ),
    );
    expectOk(
      await env.accounts.update(
        bank.id,
        name: 'Bank',
        type: AccountType.bank,
        currencyCode: 'MYR',
        openingBalanceMinor: 0,
      ),
    );
    await add(bank.id, TxType.expense, 100);
    expect(
      expectErr(
        await env.accounts.update(
          bank.id,
          name: 'Bank',
          type: AccountType.bank,
          currencyCode: 'USD',
          openingBalanceMinor: 0,
        ),
      ),
      isA<ConflictFailure>(),
    );
  });

  test('an account with transactions is archived, not deleted', () async {
    final bank = await newAccount('Bank');
    await add(bank.id, TxType.expense, 100);
    expect(
      expectErr(await env.accounts.delete(bank.id)),
      isA<ConflictFailure>(),
    );

    expectOk(await env.accounts.setArchived(bank.id, archived: true));
    final all = await env.accounts.getWithBalances();
    final item = all.firstWhere((i) => i.account.id == bank.id);
    expect(item.account.isArchived, isTrue);
    expect(item.balance.minorUnits, -100);
  });

  test('an empty account can be deleted', () async {
    final bank = await newAccount('Bank');
    expectOk(await env.accounts.delete(bank.id));
    final all = await env.accounts.getWithBalances();
    expect(all.any((i) => i.account.id == bank.id), isFalse);
  });
}
