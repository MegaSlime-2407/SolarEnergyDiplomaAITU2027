import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/i18n/language.dart';
import 'package:flutter/material.dart';

import 'core/router.dart';
import 'core/theme/app_theme.dart';

class SolarBalanceApp extends StatelessWidget {
  const SolarBalanceApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: language,
      builder: (context, locale, _) => MaterialApp.router(
        locale: locale,
        supportedLocales: const [Locale('ru'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        title: 'SolarBalance',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.light,
        routerConfig: appRouter,
      ),
    );
  }
}
