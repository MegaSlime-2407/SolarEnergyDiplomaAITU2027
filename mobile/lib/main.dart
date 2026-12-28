import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'core/i18n/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'IBM Plex Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  await restoreLanguage();
  runApp(const ProviderScope(child: SolarBalanceApp()));
}
