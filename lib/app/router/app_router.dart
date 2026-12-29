import 'package:finance_planner/app/router/app_shell.dart';
import 'package:finance_planner/features/account/presentation/account_details_screen.dart';
import 'package:finance_planner/features/accounts/presentation/accounts_screen.dart';
import 'package:finance_planner/features/backup/presentation/backup_screen.dart';
import 'package:finance_planner/features/backup/presentation/drive_sync_screen.dart';
import 'package:finance_planner/features/budgets/presentation/budgets_screen.dart';
import 'package:finance_planner/features/calculators/presentation/affordability_screen.dart';
import 'package:finance_planner/features/calculators/presentation/calculators_screen.dart';
import 'package:finance_planner/features/calculators/presentation/epf_calculator_screen.dart';
import 'package:finance_planner/features/calculators/presentation/inflation_screen.dart';
import 'package:finance_planner/features/calculators/presentation/interest_calculator_screen.dart';
import 'package:finance_planner/features/calculators/presentation/loan_calculator_screen.dart';
import 'package:finance_planner/features/calculators/presentation/property_costs_screen.dart';
import 'package:finance_planner/features/calculators/presentation/rate_converter_screen.dart';
import 'package:finance_planner/features/calculators/presentation/savings_goal_screen.dart';
import 'package:finance_planner/features/calendar/presentation/calendar_screen.dart';
import 'package:finance_planner/features/categories/presentation/categories_screen.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_detail_screen.dart';
import 'package:finance_planner/features/commitments/presentation/commitment_form_screen.dart';
import 'package:finance_planner/features/commitments/presentation/commitments_screen.dart';
import 'package:finance_planner/features/dashboard/presentation/dashboard_screen.dart';
import 'package:finance_planner/features/documents/presentation/document_detail_screen.dart';
import 'package:finance_planner/features/documents/presentation/documents_screen.dart';
import 'package:finance_planner/features/documents/presentation/missing_files_screen.dart';
import 'package:finance_planner/features/documents/presentation/receipt_review_screen.dart';
import 'package:finance_planner/features/documents/presentation/scan_receipt_screen.dart';
import 'package:finance_planner/features/income/presentation/income_detail_screen.dart';
import 'package:finance_planner/features/income/presentation/income_form_screen.dart';
import 'package:finance_planner/features/income/presentation/income_screen.dart';
import 'package:finance_planner/features/more/presentation/more_screen.dart';
import 'package:finance_planner/features/planner/presentation/planner_screen.dart';
import 'package:finance_planner/features/reminders/presentation/reminder_settings_screen.dart';
import 'package:finance_planner/features/reports/presentation/reports_screen.dart';
import 'package:finance_planner/features/savings/domain/savings_models.dart';
import 'package:finance_planner/features/savings/presentation/goal_detail_screen.dart';
import 'package:finance_planner/features/savings/presentation/goal_editor_screen.dart';
import 'package:finance_planner/features/savings/presentation/savings_goals_screen.dart';
import 'package:finance_planner/features/settings/presentation/about_screen.dart';
import 'package:finance_planner/features/settings/presentation/appearance_screen.dart';
import 'package:finance_planner/features/settings/presentation/default_currency_screen.dart';
import 'package:finance_planner/features/settings/presentation/settings_screen.dart';
import 'package:finance_planner/features/simulator/presentation/simulator_screen.dart';
import 'package:finance_planner/features/transactions/presentation/transaction_form_screen.dart';
import 'package:finance_planner/features/transactions/presentation/transactions_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>(
  debugLabel: 'root',
);

/// Route paths, kept in one place so screens never build strings by hand.
abstract final class AppRoutes {
  static const dashboard = '/dashboard';
  static const transactions = '/transactions';
  static const documents = '/documents';
  static const commitments = '/commitments';
  static const more = '/more';
  static const planner = '/more/planner';
  static const budgets = '/more/budgets';
  static const calendar = '/more/calendar';
  static const calculators = '/more/calculators';
  static const savings = '/more/savings';
  static const simulator = '/more/simulator';
  static const savingsNew = '/more/savings/new';
  static String savingsGoal(String id) => '/more/savings/$id';
  static String savingsEdit(String id) => '/more/savings/$id/edit';
  static const calcInterest = '/more/calculators/interest';
  static const calcRates = '/more/calculators/rates';
  static const calcLoan = '/more/calculators/loan';
  static const calcMortgage = '/more/calculators/mortgage';
  static const calcCar = '/more/calculators/car';
  static const calcEpf = '/more/calculators/epf';
  static const calcSavings = '/more/calculators/savings';
  static const calcAffordability = '/more/calculators/affordability';
  static const calcInflation = '/more/calculators/inflation';
  static const calcPropertyCosts = '/more/calculators/property-costs';
  static const incomes = '/more/income';
  static const reports = '/more/reports';
  static const categories = '/more/categories';
  static const accounts = '/more/accounts';
  static const settings = '/more/settings';
  static const appearance = '/more/settings/appearance';
  static const defaultCurrency = '/more/settings/currency';
  static const reminders = '/more/settings/reminders';
  static const backup = '/more/settings/backup';
  static const driveSync = '/more/drive-sync';
  static const account = '/more/account';
  static const missingFiles = '/more/settings/missing-files';
  static const about = '/more/settings/about';
  static const addTransaction = '/add-transaction';
  static const editTransactionPattern = '/transaction/:id';

  static String editTransaction(String id) => '/transaction/$id';
  static const documentPattern = '/document/:id';

  static String document(String id) => '/document/$id';
  static const scanReceipt = '/scan-receipt';
  static const reviewReceipt = '/scan-receipt/review';
  static const addCommitment = '/add-commitment';
  static const commitmentPattern = '/commitment/:id';
  static const editCommitmentPattern = '/commitment/:id/edit';

  static String commitment(String id) => '/commitment/$id';
  static String editCommitment(String id) => '/commitment/$id/edit';
  static const addIncome = '/add-income';
  static const incomePattern = '/income/:id';
  static const editIncomePattern = '/income/:id/edit';

  static String income(String id) => '/income/$id';
  static String editIncome(String id) => '/income/$id/edit';
}

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: AppRoutes.dashboard,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboard,
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.transactions,
                builder: (context, state) => const TransactionsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.documents,
                builder: (context, state) => const DocumentsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.commitments,
                builder: (context, state) => const CommitmentsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.more,
                builder: (context, state) => const MoreScreen(),
                routes: [
                  GoRoute(
                    path: 'planner',
                    builder: (context, state) => const PlannerScreen(),
                  ),
                  GoRoute(
                    path: 'income',
                    builder: (context, state) => const IncomeScreen(),
                  ),
                  GoRoute(
                    path: 'calendar',
                    builder: (context, state) => const CalendarScreen(),
                  ),
                  GoRoute(
                    path: 'simulator',
                    builder: (context, state) => const SimulatorScreen(),
                  ),
                  GoRoute(
                    path: 'savings',
                    builder: (context, state) => const SavingsGoalsScreen(),
                    routes: [
                      GoRoute(
                        path: 'new',
                        builder: (context, state) => GoalEditorScreen(
                          prefill: state.extra as GoalInput?,
                        ),
                      ),
                      GoRoute(
                        path: ':id',
                        builder: (context, state) => GoalDetailScreen(
                          goalId: state.pathParameters['id']!,
                        ),
                        routes: [
                          GoRoute(
                            path: 'edit',
                            builder: (context, state) => GoalEditorScreen(
                              goalId: state.pathParameters['id'],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'calculators',
                    builder: (context, state) => const CalculatorsScreen(),
                    routes: [
                      GoRoute(
                        path: 'interest',
                        builder: (context, state) =>
                            const InterestCalculatorScreen(),
                      ),
                      GoRoute(
                        path: 'rates',
                        builder: (context, state) =>
                            const RateConverterScreen(),
                      ),
                      GoRoute(
                        path: 'loan',
                        builder: (context, state) =>
                            const LoanCalculatorScreen(kind: LoanKind.personal),
                      ),
                      GoRoute(
                        path: 'mortgage',
                        builder: (context, state) =>
                            const LoanCalculatorScreen(kind: LoanKind.mortgage),
                      ),
                      GoRoute(
                        path: 'car',
                        builder: (context, state) =>
                            const LoanCalculatorScreen(kind: LoanKind.car),
                      ),
                      GoRoute(
                        path: 'epf',
                        builder: (context, state) =>
                            const EpfCalculatorScreen(),
                      ),
                      GoRoute(
                        path: 'savings',
                        builder: (context, state) => const SavingsGoalScreen(),
                      ),
                      GoRoute(
                        path: 'affordability',
                        builder: (context, state) =>
                            const AffordabilityScreen(),
                      ),
                      GoRoute(
                        path: 'inflation',
                        builder: (context, state) => const InflationScreen(),
                      ),
                      GoRoute(
                        path: 'property-costs',
                        builder: (context, state) =>
                            const PropertyCostsScreen(),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'budgets',
                    builder: (context, state) => const BudgetsScreen(),
                  ),
                  GoRoute(
                    path: 'reports',
                    builder: (context, state) => const ReportsScreen(),
                  ),
                  GoRoute(
                    path: 'categories',
                    builder: (context, state) => const CategoriesScreen(),
                  ),
                  GoRoute(
                    path: 'accounts',
                    builder: (context, state) => const AccountsScreen(),
                  ),
                  GoRoute(
                    path: 'drive-sync',
                    builder: (context, state) => const DriveSyncScreen(),
                  ),
                  GoRoute(
                    path: 'account',
                    builder: (context, state) => const AccountDetailsScreen(),
                  ),
                  GoRoute(
                    path: 'settings',
                    builder: (context, state) => const SettingsScreen(),
                    routes: [
                      GoRoute(
                        path: 'appearance',
                        builder: (context, state) => const AppearanceScreen(),
                      ),
                      GoRoute(
                        path: 'currency',
                        builder: (context, state) =>
                            const DefaultCurrencyScreen(),
                      ),
                      GoRoute(
                        path: 'reminders',
                        builder: (context, state) =>
                            const ReminderSettingsScreen(),
                      ),
                      GoRoute(
                        path: 'backup',
                        builder: (context, state) => const BackupScreen(),
                      ),
                      GoRoute(
                        path: 'about',
                        builder: (context, state) => const AboutScreen(),
                      ),
                      GoRoute(
                        path: 'missing-files',
                        builder: (context, state) => const MissingFilesScreen(),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.addTransaction,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const TransactionFormScreen(),
      ),
      GoRoute(
        path: AppRoutes.editTransactionPattern,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            TransactionFormScreen(transactionId: state.pathParameters['id']),
      ),
      GoRoute(
        path: AppRoutes.documentPattern,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            DocumentDetailScreen(documentId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.scanReceipt,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const ScanReceiptScreen(),
      ),
      GoRoute(
        path: AppRoutes.reviewReceipt,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const ReceiptReviewScreen(),
      ),
      GoRoute(
        path: AppRoutes.addCommitment,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const CommitmentFormScreen(),
      ),
      GoRoute(
        path: AppRoutes.commitmentPattern,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            CommitmentDetailScreen(commitmentId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.addIncome,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) => const IncomeFormScreen(),
      ),
      GoRoute(
        path: AppRoutes.incomePattern,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            IncomeDetailScreen(incomeId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: AppRoutes.editIncomePattern,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            IncomeFormScreen(incomeId: state.pathParameters['id']),
      ),
      GoRoute(
        path: AppRoutes.editCommitmentPattern,
        parentNavigatorKey: rootNavigatorKey,
        builder: (context, state) =>
            CommitmentFormScreen(commitmentId: state.pathParameters['id']),
      ),
    ],
  );
});
