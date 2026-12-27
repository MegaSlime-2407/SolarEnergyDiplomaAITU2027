import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

final language = ValueNotifier(const Locale('ru'));
bool get english => language.value.languageCode == 'en';
String tr(String ru, String en) => english ? en : ru;

Future<void> restoreLanguage() async {
  final saved = (await SharedPreferences.getInstance()).getString('language');
  if (saved == 'en') language.value = const Locale('en');
}

class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final code = Localizations.localeOf(context).languageCode;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final lang in ['ru', 'en'])
          Semantics(
            selected: code == lang,
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 44),
                padding: EdgeInsets.zero,
                backgroundColor: code == lang
                    ? theme.colorScheme.primary
                    : null,
                foregroundColor: code == lang
                    ? Colors.white
                    : theme.colorScheme.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () async {
                language.value = Locale(lang);
                await (await SharedPreferences.getInstance()).setString(
                  'language',
                  lang,
                );
              },
              child: Text(
                lang.toUpperCase(),
                semanticsLabel: lang == "ru" ? "Русский" : "English",
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
