import 'dart:async';
import 'dart:convert';

import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_google_auth.dart';

void main() {
  late FakeGoogleAuth auth;
  late SharedPreferences prefs;

  Future<ProviderContainer> start({GoogleAccount? cached}) async {
    SharedPreferences.setMockInitialValues({
      if (cached != null) 'google_account_profile': jsonEncode(cached.toJson()),
    });
    prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        googleAuthProvider.overrideWithValue(auth),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  setUp(() => auth = FakeGoogleAuth());

  group('starting the app', () {
    test('with no account: checking first, then Guest', () async {
      auth.restoreGate = Completer<void>();
      final container = await start();
      expect(
        container.read(accountProvider).status,
        AccountStatus.initialising,
      );
      auth.restoreGate!.complete();
      await pumpEventQueue();
      expect(
        container.read(accountProvider).status,
        AccountStatus.notConnected,
      );
      expect(container.read(accountProvider).account, isNull);
    });

    test('an earlier sign-in is restored without asking anything', () async {
      auth.session = avie;
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final state = container.read(accountProvider);
      expect(state.status, AccountStatus.connected);
      expect(state.account!.email, 'avie@example.com');
      expect(auth.signIns, 0);
    });

    test('a remembered account shows at once instead of Guest', () async {
      auth.session = avie;
      auth.restoreGate = Completer<void>();
      final container = await start(cached: avie);
      final state = container.read(accountProvider);
      expect(state.status, AccountStatus.reconnecting);
      expect(state.account!.name, 'Avie Sinar');
      auth.restoreGate!.complete();
      await pumpEventQueue();
      expect(container.read(accountProvider).status, AccountStatus.connected);
    });

    test(
      'a sign-in that no longer exists clears the remembered account',
      () async {
        auth.session = null;
        final container = await start(cached: avie);
        container.read(accountProvider);
        await pumpEventQueue();
        expect(
          container.read(accountProvider).status,
          AccountStatus.notConnected,
        );
        expect(prefs.getString('google_account_profile'), isNull);
      },
    );

    test('signed in without Drive permission is its own state', () async {
      auth
        ..session = avie
        ..drivePermission = false;
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final state = container.read(accountProvider);
      expect(state.status, AccountStatus.needsDrivePermission);
      expect(state.account, isNotNull);
      expect(state.canUseDrive, isFalse);
    });

    test('an offline start keeps the remembered account and says so', () async {
      auth.restoreError = Exception('offline');
      final container = await start(cached: avie);
      container.read(accountProvider);
      await pumpEventQueue();
      final state = container.read(accountProvider);
      expect(state.status, AccountStatus.error);
      expect(state.account!.email, 'avie@example.com');
      expect(state.message, isNotNull);
    });

    test('a failed check with nothing remembered is just Guest', () async {
      auth.restoreError = Exception('not configured');
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      expect(
        container.read(accountProvider).status,
        AccountStatus.notConnected,
      );
    });

    test('a failed Drive permission check is an error, not Guest', () async {
      auth
        ..session = avie
        ..permissionCheckError = Exception('offline');
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final state = container.read(accountProvider);
      expect(state.status, AccountStatus.error);
      expect(state.account, isNotNull);
    });
  });

  group('signing in', () {
    test('connects and remembers only the profile', () async {
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final problem = await container.read(accountProvider.notifier).signIn();
      expect(problem, isNull);
      expect(container.read(accountProvider).status, AccountStatus.connected);
      final stored =
          jsonDecode(prefs.getString('google_account_profile')!)
              as Map<String, Object?>;
      expect(stored.keys.toSet(), {'email', 'name', 'photo'});
    });

    test('a failure returns a message and keeps Guest', () async {
      auth.signInError = const AccountException('Sign-in did not finish.');
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final problem = await container.read(accountProvider.notifier).signIn();
      expect(problem, 'Sign-in did not finish.');
      expect(
        container.read(accountProvider).status,
        AccountStatus.notConnected,
      );
      expect(prefs.getString('google_account_profile'), isNull);
    });

    test('an unexpected failure is reported plainly', () async {
      auth.signInError = StateError('boom');
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final problem = await container.read(accountProvider.notifier).signIn();
      expect(problem, isNotNull);
      expect(problem, isNot(contains('boom')));
      expect(
        container.read(accountProvider).status,
        AccountStatus.notConnected,
      );
    });

    test('allowing Drive access finishes the connection', () async {
      auth
        ..session = avie
        ..drivePermission = false;
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final problem = await container
          .read(accountProvider.notifier)
          .allowDrive();
      expect(problem, isNull);
      expect(container.read(accountProvider).status, AccountStatus.connected);
      expect(auth.signIns, 0, reason: 'no new account choice is needed');
    });

    test('declining Drive access keeps the signed-in account', () async {
      auth
        ..session = avie
        ..drivePermission = false
        ..permissionRequestError = const AccountException('Not allowed.');
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      final problem = await container
          .read(accountProvider.notifier)
          .allowDrive();
      expect(problem, 'Not allowed.');
      expect(
        container.read(accountProvider).status,
        AccountStatus.needsDrivePermission,
      );
    });
  });

  group('after problems and disconnecting', () {
    test('an expired sign-in keeps the profile', () async {
      auth.session = avie;
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      container.read(accountProvider.notifier).markExpired();
      final state = container.read(accountProvider);
      expect(state.status, AccountStatus.expired);
      expect(state.account, isNotNull);
    });

    test('missing Drive access is its own state', () async {
      auth.session = avie;
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      container.read(accountProvider.notifier).markNeedsDrivePermission();
      expect(
        container.read(accountProvider).status,
        AccountStatus.needsDrivePermission,
      );
    });

    test('marking does nothing without an account', () async {
      final container = await start();
      container.read(accountProvider);
      await pumpEventQueue();
      container.read(accountProvider.notifier)
        ..markExpired()
        ..markNeedsDrivePermission();
      expect(
        container.read(accountProvider).status,
        AccountStatus.notConnected,
      );
    });

    test(
      'disconnecting signs out, forgets the profile and shows Guest',
      () async {
        auth.session = avie;
        final container = await start(cached: avie);
        container.read(accountProvider);
        await pumpEventQueue();
        await container.read(accountProvider.notifier).disconnect();
        expect(auth.signOuts, 1);
        expect(
          container.read(accountProvider).status,
          AccountStatus.notConnected,
        );
        expect(container.read(accountProvider).account, isNull);
        expect(prefs.getString('google_account_profile'), isNull);
      },
    );
  });

  group('the account', () {
    test('uses the address when Google gives no name', () {
      expect(const GoogleAccount(email: 'a@b.c').name, 'a@b.c');
      expect(
        const GoogleAccount(email: 'a@b.c', displayName: '  ').name,
        'a@b.c',
      );
    });
  });
}
