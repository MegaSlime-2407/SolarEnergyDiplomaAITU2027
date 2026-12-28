import 'package:solarbalance/core/i18n/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/i18n/ru_text.dart';
import '../../../core/models/run_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/app_card.dart';
import '../../run/run_controller.dart';

class SavedRunsScreen extends ConsumerStatefulWidget {
  const SavedRunsScreen({super.key});

  @override
  ConsumerState<SavedRunsScreen> createState() => _SavedRunsScreenState();
}

class _SavedRunsScreenState extends ConsumerState<SavedRunsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(runControllerProvider.notifier).loadRuns();
    });
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final state = ref.watch(runControllerProvider);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Сохранённые расчёты', "Saved runs")),
        actions: [
          IconButton(
            tooltip: tr('Обновить', "Refresh"),
            onPressed: state.busy
                ? null
                : ref.read(runControllerProvider.notifier).loadRuns,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (state.busy) const LinearProgressIndicator(),
          if (state.message != null && state.isError)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                state.message!,
                style: text.bodyMedium?.copyWith(color: c.alert),
              ),
            ),
          if (!state.busy && state.savedRuns.isEmpty && state.message == null)
            Text(
              tr('Сохранённых расчётов пока нет.', "No saved runs yet."),
              style: text.bodyMedium,
            ),
          for (final run in state.savedRuns) ...[
            _RunTile(
              run: run,
              onOpen: () async {
                await ref.read(runControllerProvider.notifier).openRun(run.id);
                if (!context.mounted) return;
                if (!ref.read(runControllerProvider).isError) {
                  context.go('/balance');
                }
              },
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _RunTile extends StatelessWidget {
  const _RunTile({required this.run, required this.onOpen});

  final RunSummary run;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final cmp = run.comparison;

    final decision = switch (run.decision) {
      'accept' => tr('принят', "accepted"),
      'reject' => tr('отклонён', "rejected"),
      _ => tr('без решения', "pending"),
    };
    final decisionColor = switch (run.decision) {
      'accept' => c.solar,
      'reject' => c.alert,
      _ => c.faint,
    };

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onOpen,
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  titleText(run.facilityName),
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  decision,
                  style: text.bodySmall?.copyWith(
                    color: decisionColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              dateTimeLabel(run.createdAt),
              style: text.bodySmall?.copyWith(color: c.faint),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Солнце: ${pct(cmp.solarUtilizationMain)} основной, ${pct(cmp.solarUtilizationSimpleRule)} простое правило',
                "Solar: ${pct(cmp.solarUtilizationMain)} main, ${pct(cmp.solarUtilizationSimpleRule)} simple rule",
              ),
              style: text.bodyMedium,
            ),
            if (!cmp.simpleRuleMeetsLimits)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tr(
                    'Простое правило нарушило предел батареи.',
                    "The simple rule exceeded a battery limit.",
                  ),
                  style: text.bodySmall?.copyWith(color: c.alert),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
