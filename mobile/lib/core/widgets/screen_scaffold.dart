import '../i18n/language.dart';
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

String get dayLabel => formatDay(DateTime.now(), compact: false);

String formatDay(DateTime now, {bool compact = true}) {
  if (english) {
    return '${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][now.month - 1]} ${now.day}';
  }
  const shortMonths = [
    'янв.',
    'февр.',
    'мар.',
    'апр.',
    'мая',
    'июня',
    'июля',
    'авг.',
    'сент.',
    'окт.',
    'нояб.',
    'дек.',
  ];
  const months = [
    'января',
    'февраля',
    'марта',
    'апреля',
    'мая',
    'июня',
    'июля',
    'августа',
    'сентября',
    'октября',
    'ноября',
    'декабря',
  ];
  return '${now.day} ${(compact ? shortMonths : months)[now.month - 1]}';
}

class ScreenScaffold extends StatelessWidget {
  const ScreenScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.footer,
    required this.children,
  });

  final Widget? footer;
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = context.colors;
    final pinFooter =
        MediaQuery.sizeOf(context).height > 460 &&
        MediaQuery.textScalerOf(context).scale(16) < 26;
    return Column(
      children: [
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
            children: [
              OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: c.solar,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Icon(
                          Icons.wb_sunny_outlined,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          'SolarBalance',
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const LanguageSwitch(),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: MediaQuery.textScalerOf(context).scale(60),
                        child: Text(
                          formatDay(DateTime.now()),
                          semanticsLabel: dayLabel,
                          textAlign: TextAlign.end,
                          style: text.bodySmall?.copyWith(color: c.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: text.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: text.bodyMedium?.copyWith(color: c.muted),
                ),
              ],
              const SizedBox(height: 14),

              for (final child in children) ...[
                child,
                const SizedBox(height: 12),
              ],
              if (footer != null && !pinFooter) footer!,
            ],
          ),
        ),
        if (footer != null &&
            pinFooter &&
            MediaQuery.viewInsetsOf(context).bottom == 0)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: Theme.of(context).scaffoldBackgroundColor,
              border: Border.symmetric(horizontal: BorderSide(color: c.line)),
            ),
            child: footer,
          ),
      ],
    );
  }
}
