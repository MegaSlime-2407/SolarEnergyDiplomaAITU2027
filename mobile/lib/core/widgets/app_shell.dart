import 'package:solarbalance/core/i18n/language.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      body: SafeArea(bottom: false, child: shell),
      bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : Stack(
              children: [
                NavigationBar(
                  selectedIndex: shell.currentIndex,
                  onDestinationSelected: (index) => shell.goBranch(
                    index,
                    initialLocation: index == shell.currentIndex,
                  ),
                  destinations: [
                    NavigationDestination(
                      icon: Icon(Icons.description_outlined),
                      selectedIcon: Icon(Icons.description_outlined),
                      label: tr('Данные', "Data"),
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.bar_chart),
                      selectedIcon: Icon(Icons.bar_chart),
                      label: tr('Баланс', "Balance"),
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.schedule_outlined),
                      selectedIcon: Icon(Icons.schedule),
                      label: tr('План', "Plan"),
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.show_chart),
                      selectedIcon: Icon(Icons.show_chart),
                      label: tr('Прогноз', "Forecast"),
                    ),
                  ],
                ),
                AnimatedAlign(
                  heightFactor: 1,
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment((shell.currentIndex - 1.5) / 1.5, -1),
                  child: FractionallySizedBox(
                    widthFactor: .25,
                    child: Center(
                      heightFactor: 1,
                      child: Container(
                        width: 44,
                        height: 3,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
