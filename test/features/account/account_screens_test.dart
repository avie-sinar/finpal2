import 'dart:async';

import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/theme/app_theme.dart';
import 'package:finance_planner/core/theme/appearance_controller.dart';
import 'package:finance_planner/core/theme/appearance_settings.dart';
import 'package:finance_planner/features/account/data/account_controller.dart';
import 'package:finance_planner/features/account/domain/account_models.dart';
import 'package:finance_planner/features/account/presentation/account_details_screen.dart';
import 'package:finance_planner/features/account/presentation/account_header.dart';
import 'package:finance_planner/features/backup/data/drive_sync_controller.dart';
import 'package:finance_planner/features/backup/presentation/drive_sync_screen.dart';
import 'package:finance_planner/features/more/presentation/more_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_drive_sync.dart';
import '../../support/fake_google_auth.dart';

final ThemeData _theme = AppTheme.build(
  const AppearanceSettings(),
  Brightness.light,
);

Future<FakeGoogleAuth> _open(
  WidgetTester tester, {
  required String initial,
  GoogleAccount? session,
  bool drivePermission = true,
  bool hold = false,
}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final auth = FakeGoogleAuth()
    ..session = session
    ..drivePermission = drivePermission;
  if (hold) {
    auth.restoreGate = Completer<void>();
    addTearDown(() {
      if (!auth.restoreGate!.isCompleted) auth.restoreGate!.complete();
    });
  }
  final router = GoRouter(
    initialLocation: initial,
    routes: [
      GoRoute(
        path: '/header',
        builder: (context, state) => const Scaffold(body: AccountHeader()),
      ),
      GoRoute(
        path: '/more-screen',
        builder: (context, state) => const MoreScreen(),
      ),
      GoRoute(
        path: AppRoutes.account,
        builder: (context, state) => const AccountDetailsScreen(),
      ),
      GoRoute(
        path: AppRoutes.driveSync,
        builder: (context, state) => const DriveSyncScreen(),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        googleAuthProvider.overrideWithValue(auth),
        sharedPreferencesProvider.overrideWithValue(prefs),
        driveSyncProvider.overrideWith(FakeDriveSync.new),
      ],
      child: MaterialApp.router(theme: _theme, routerConfig: router),
    ),
  );
  return auth;
}

void main() {
  group('the profile header on More', () {
    testWidgets('says it is checking, not Guest, while starting', (
      tester,
    ) async {
      final auth = await _open(tester, initial: '/header', hold: true);
      await tester.pump();
      expect(find.text('Checking Google account…'), findsOneWidget);
      expect(find.text('Guest'), findsNothing);
      // Let the check finish so no timer is left running.
      auth.restoreGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Guest'), findsOneWidget);
    });

    testWidgets('shows Guest when no account is connected', (tester) async {
      await _open(tester, initial: '/header');
      await tester.pumpAndSettle();
      expect(find.text('Guest'), findsOneWidget);
      expect(find.text('Google account not connected'), findsOneWidget);
      expect(find.byIcon(Icons.person_outline), findsOneWidget);
    });

    testWidgets('shows the name and address when connected', (tester) async {
      await _open(tester, initial: '/header', session: avie);
      await tester.pumpAndSettle();
      expect(find.text('Avie Sinar'), findsOneWidget);
      expect(find.text('avie@example.com'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Guest'), findsNothing);
    });

    testWidgets('a picture that cannot load falls back to the avatar icon', (
      tester,
    ) async {
      await _open(
        tester,
        initial: '/header',
        session: const GoogleAccount(
          email: 'avie@example.com',
          displayName: 'Avie Sinar',
          photoUrl: 'https://example.invalid/me.png',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.person_outline), findsOneWidget);
    });

    testWidgets('tapping Guest signs in, and the header updates by itself', (
      tester,
    ) async {
      final auth = await _open(tester, initial: '/header');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guest'));
      await tester.pumpAndSettle();
      expect(auth.signIns, 1);
      expect(find.text('Avie Sinar'), findsOneWidget);
      expect(find.text('Guest'), findsNothing);
    });

    testWidgets('a failed sign-in explains and stays Guest', (tester) async {
      final auth = await _open(tester, initial: '/header');
      auth.signInError = const AccountException('Sign-in did not finish.');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guest'));
      await tester.pumpAndSettle();
      expect(find.text('Sign-in did not finish.'), findsOneWidget);
      expect(find.text('Guest'), findsOneWidget);
    });

    testWidgets('warns when Drive access is still needed', (tester) async {
      await _open(
        tester,
        initial: '/header',
        session: avie,
        drivePermission: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Drive access needed'), findsOneWidget);
      expect(find.text('avie@example.com'), findsOneWidget);
    });
  });

  group('the More screen', () {
    testWidgets('signed out: the account card invites sign-in', (tester) async {
      final auth = await _open(tester, initial: '/more-screen');
      await tester.pumpAndSettle();
      expect(find.text('Guest'), findsOneWidget);
      expect(find.text('Sign in to enable backup'), findsOneWidget);
      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();
      expect(auth.signIns, 1);
      expect(find.text('Avie Sinar'), findsOneWidget);
      expect(
        find.text('Back up and restore with Google Drive'),
        findsOneWidget,
      );
    });

    testWidgets('lists every destination', (tester) async {
      await _open(tester, initial: '/more-screen', session: avie);
      await tester.pumpAndSettle();
      for (final title in [
        'Google Drive Sync',
        'Planner',
        'Budgets',
        'Reports',
        'Accounts',
        'Categories',
        'Settings',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
    });

    testWidgets('a problem with the account shows on the Drive row', (
      tester,
    ) async {
      await _open(
        tester,
        initial: '/more-screen',
        session: avie,
        drivePermission: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Allow Drive access to back up'), findsOneWidget);
    });
  });

  group('Account details', () {
    testWidgets('shows the account and what it allows, no secrets', (
      tester,
    ) async {
      await _open(tester, initial: AppRoutes.account, session: avie);
      await tester.pumpAndSettle();
      expect(find.text('Avie Sinar'), findsOneWidget);
      expect(find.text('avie@example.com'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Allowed'), findsOneWidget);
      expect(find.text('Disconnect Google account'), findsOneWidget);
    });

    testWidgets('says when Drive access is not allowed yet', (tester) async {
      await _open(
        tester,
        initial: AppRoutes.account,
        session: avie,
        drivePermission: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Not allowed yet'), findsOneWidget);
      expect(find.text('Allow Google Drive access'), findsOneWidget);
    });

    testWidgets('a guest is offered sign-in', (tester) async {
      await _open(tester, initial: AppRoutes.account);
      await tester.pumpAndSettle();
      expect(find.text('Guest'), findsOneWidget);
      expect(find.text('Sign in with Google'), findsOneWidget);
    });
  });

  group('Google Drive Sync', () {
    testWidgets('not connected: explains and offers sign-in only', (
      tester,
    ) async {
      await _open(tester, initial: AppRoutes.driveSync);
      await tester.pumpAndSettle();
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(
        find.textContaining('Connect your Google account to back up'),
        findsOneWidget,
      );
      expect(
        find.text('The app works fully without a Google account.'),
        findsOneWidget,
      );
      expect(find.text('Disconnect Google account'), findsNothing);
    });

    testWidgets('signing in connects and does nothing else', (tester) async {
      final auth = await _open(tester, initial: AppRoutes.driveSync);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign in with Google'));
      await tester.pumpAndSettle();
      expect(auth.signIns, 1);
      expect(find.text('avie@example.com'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Sign in with Google'), findsNothing);
    });

    testWidgets('connected without Drive access asks to allow it', (
      tester,
    ) async {
      final auth = await _open(
        tester,
        initial: AppRoutes.driveSync,
        session: avie,
        drivePermission: false,
      );
      await tester.pumpAndSettle();
      expect(find.text('Allow access'), findsOneWidget);
      await tester.tap(find.text('Allow access'));
      await tester.pumpAndSettle();
      expect(find.text('Allow access'), findsNothing);
      expect(find.text('Connected'), findsOneWidget);
      expect(auth.signIns, 0);
    });

    testWidgets('disconnecting asks first and then shows the sign-in again', (
      tester,
    ) async {
      final auth = await _open(
        tester,
        initial: AppRoutes.driveSync,
        session: avie,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect Google account'));
      await tester.pumpAndSettle();
      expect(find.textContaining('will not be deleted'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(auth.signOuts, 0);
      expect(find.text('avie@example.com'), findsOneWidget);

      await tester.tap(find.text('Disconnect Google account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disconnect'));
      await tester.pumpAndSettle();
      expect(auth.signOuts, 1);
      expect(find.text('Sign in with Google'), findsOneWidget);
    });
  });
}
