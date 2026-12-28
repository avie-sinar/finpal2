import 'package:finance_planner/app/router/app_router.dart';
import 'package:finance_planner/core/widgets/menu_group.dart';
import 'package:material_ui/material_ui.dart';

/// The list of calculators.
class CalculatorsScreen extends StatelessWidget {
  const CalculatorsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Calculators')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: const [
          MenuGroup(
            children: [
              MenuTile(
                icon: Icons.percent,
                color: Color(0xFF3B82F6),
                title: 'Interest calculator',
                subtitle: 'Simple and compound interest',
                route: AppRoutes.calcInterest,
              ),
              MenuTile(
                icon: Icons.swap_horiz,
                color: Color(0xFF6366F1),
                title: 'Rate converter',
                subtitle: 'Flat to effective rate, nominal to annual',
                route: AppRoutes.calcRates,
              ),
              MenuTile(
                icon: Icons.request_quote_outlined,
                color: Color(0xFFF59E0B),
                title: 'Loan calculator',
                subtitle: 'Monthly payment and total interest',
                route: AppRoutes.calcLoan,
              ),
            ],
          ),
          SizedBox(height: 12),
          MenuGroup(
            children: [
              MenuTile(
                icon: Icons.home_work_outlined,
                color: Color(0xFF10B981),
                title: 'Mortgage calculator',
                subtitle: 'With down payment and extra payments',
                route: AppRoutes.calcMortgage,
              ),
              MenuTile(
                icon: Icons.directions_car_outlined,
                color: Color(0xFFEF4444),
                title: 'Car loan calculator',
                subtitle: 'Flat or reducing rate, with effective rate',
                route: AppRoutes.calcCar,
              ),
              MenuTile(
                icon: Icons.account_balance_outlined,
                color: Color(0xFF14B8A6),
                title: 'EPF calculator',
                subtitle: 'Monthly contribution and savings at retirement',
                route: AppRoutes.calcEpf,
              ),
              MenuTile(
                icon: Icons.receipt_long_outlined,
                color: Color(0xFF0EA5E9),
                title: 'Home buying costs',
                subtitle: 'Stamp duty and legal fees',
                route: AppRoutes.calcPropertyCosts,
              ),
              MenuTile(
                icon: Icons.speed_outlined,
                color: Color(0xFFF97316),
                title: 'Loan affordability (DSR)',
                subtitle: 'How much you can borrow',
                route: AppRoutes.calcAffordability,
              ),
              MenuTile(
                icon: Icons.flag_outlined,
                color: Color(0xFFA855F7),
                title: 'Savings goal',
                subtitle: 'How much a month, or how long',
                route: AppRoutes.calcSavings,
              ),
              MenuTile(
                icon: Icons.trending_up,
                color: Color(0xFFEC4899),
                title: 'Inflation calculator',
                subtitle: 'Future prices and buying power',
                route: AppRoutes.calcInflation,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
