import 'package:flutter/material.dart';

import '../../../core/i18n/language.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_card.dart';

class DecisionButtons extends StatelessWidget {
  const DecisionButtons({super.key, required this.onDecision});
  final ValueChanged<String>? onDecision;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return AdaptivePair(
      first: OutlinedButton(
        onPressed: onDecision == null ? null : () => onDecision!('reject'),
        child: Text(tr('Отклонить', 'Reject'), textAlign: TextAlign.center),
      ),
      second: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: context.colors.solar),
        onPressed: onDecision == null ? null : () => onDecision!('accept'),
        child: Text(
          tr('Принять план', 'Accept plan'),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
