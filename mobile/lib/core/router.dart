import 'package:go_router/go_router.dart';

import '../features/balance/presentation/balance_screen.dart';
import '../features/data_limits/presentation/data_limits_screen.dart';
import '../features/forecast_error/presentation/forecast_error_screen.dart';
import '../features/plan/presentation/plan_screen.dart';
import '../features/saved_runs/presentation/saved_runs_screen.dart';
import 'widgets/app_shell.dart';

final appRouter = GoRouter(
  initialLocation: '/data',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, shell) => AppShell(shell: shell),
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/data',
              builder: (context, state) => const DataLimitsScreen(),
              routes: [
                GoRoute(
                  path: 'runs',
                  builder: (context, state) => const SavedRunsScreen(),
                ),
              ],
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/balance',
              builder: (context, state) => const BalanceScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/plan',
              builder: (context, state) => const PlanScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/forecast',
              builder: (context, state) => const ForecastErrorScreen(),
            ),
          ],
        ),
      ],
    ),
  ],
);
