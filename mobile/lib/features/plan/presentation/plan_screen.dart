import 'decision_buttons.dart';
import 'package:solarbalance/core/i18n/language.dart';
import '../../../core/widgets/line_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/ru_text.dart';
import '../../../core/models/run_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_card.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../run/run_controller.dart';
import '../domain/plan_models.dart';

class PlanScreen extends ConsumerWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Localizations.localeOf(context);
    final state = ref.watch(runControllerProvider);
    final run = state.run;
    final mode = ref.watch(planModeProvider);

    if (run == null) {
      return ScreenScaffold(
        title: tr('План на 24 часа', "24-hour plan"),
        children: [
          EmptyCard(
            text: tr(
              'Плана пока нет. Рассчитайте день на вкладке «Данные», и 24 часовых шага появятся здесь.',
              "Calculate a plan in Data to see all 24 hours.",
            ),
          ),
        ],
      );
    }

    final arm = run.arm(mode);
    final c = context.colors;

    return ScreenScaffold(
      title: tr('План на 24 часа', "24-hour plan"),
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<PlanMode>(
            direction:
                MediaQuery.textScalerOf(context).scale(310) >
                    MediaQuery.sizeOf(context).width
                ? Axis.vertical
                : Axis.horizontal,
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: PlanMode.main,
                label: Text(tr('Основной расчёт', "Main calculation")),
              ),
              ButtonSegment(
                value: PlanMode.simpleRule,
                label: Text(tr('Простое правило', "Simple rule")),
              ),
            ],
            selected: {mode},
            onSelectionChanged: (s) =>
                ref.read(planModeProvider.notifier).state = s.first,
          ),
        ),
        if (arm.warning != null)
          WarningCard(
            text: warningText(arm.warning!),
            color: c.alert,
            background: c.alertSoft,
          ),
        if (!arm.indicators.limitsOk && arm.indicators.failingHours.isNotEmpty)
          WarningCard(
            text: tr(
              'Предел батареи нарушен в часы: ${arm.indicators.failingHours.map(hourLabel).join(', ')}.',
              "Battery limits exceeded at: ${arm.indicators.failingHours.map(hourLabel).join(', ')}.",
            ),
            color: c.alert,
            background: c.alertSoft,
          ),
        if (state.demo)
          Text(
            tr(
              'Пример без сервера • только просмотр',
              "Offline example • read only",
            ),
          )
        else
          _DecisionCard(run: run, busy: state.busy, error: state.decisionError),
        _Timeline(hours: arm.hours),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < arm.hours.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.line),
                _HourRow(hour: arm.hours[i]),
              ],
            ],
          ),
        ),
        Text(
          tr(
            'Заряд в процентах указан на конец часа.',
            "Charge percentages refer to the end of each hour.",
          ),
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: c.faint),
        ),
        ChartCard(
          title: tr('Мощность по часам, кВт', "Hourly power, kW"),
          series: [
            LineSeries(
              name: tr('Солнце', "Solar"),
              color: c.solar,
              values: [for (final h in arm.hours) h.solarKw],
            ),
            LineSeries(
              name: tr('Нагрузка', "Load"),
              color: c.load,
              values: [for (final h in arm.hours) h.loadKw],
            ),
            LineSeries(
              name: tr('Из сети', "From grid"),
              color: c.battery,
              values: [for (final h in arm.hours) h.gridKw],
            ),
          ],
        ),
        ChartCard(
          title: tr('Заряд в конце часа, %', "End-of-hour charge, %"),
          percent: true,
          series: [
            LineSeries(
              name: tr('Заряд батареи', "Battery charge"),
              color: c.load,
              values: [for (final h in arm.hours) h.socEndPct],
            ),
          ],
        ),
      ],
    );
  }
}

class _DecisionCard extends ConsumerWidget {
  const _DecisionCard({required this.run, required this.busy, this.error});

  final Run run;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final notifier = ref.read(runControllerProvider.notifier);

    final status = switch (run.decision) {
      'accept' => tr(
        'План принят, решение сохранено.',
        "Plan accepted and saved.",
      ),
      'reject' => tr(
        'План отклонён, решение сохранено.',
        "Plan rejected and saved.",
      ),
      _ => tr('Решение по плану ещё не принято.', "No decision yet."),
    };

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Решение', "Decision"),
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          DecisionButtons(onDecision: busy ? null : notifier.decide),
          const SizedBox(height: 10),
          Text(
            error ??
                tr(
                  '$status Команды на оборудование не отправляются.',
                  "$status No commands are sent to equipment.",
                ),
            style: text.bodySmall?.copyWith(
              color: error != null ? c.alert : c.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.hours});

  final List<PlanHour> hours;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final c = context.colors;
    final small = Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: c.muted, fontSize: 14);

    Widget legend(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 16, height: 3, color: color),
        const SizedBox(width: 6),
        Text(label, style: small),
      ],
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              legend(c.battery, tr('Заряд', "Charge")),
              legend(c.load, tr('Разряд', "Discharge")),
              legend(c.line, tr('Без работы', "Idle")),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final h in hours)
                Expanded(
                  child: Container(
                    height: 18,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                      color: h.isCharging
                          ? c.battery
                          : h.isDischarging
                          ? c.load
                          : c.soft,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (final t in ['00', '06', '12', '18', '24'])
                Text(t, style: small?.copyWith(color: c.faint)),
            ],
          ),
        ],
      ),
    );
  }
}

class _HourRow extends StatelessWidget {
  const _HourRow({required this.hour});

  final PlanHour hour;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    final Color batteryColor = hour.isCharging
        ? c.battery
        : hour.isDischarging
        ? c.load
        : c.faint;
    final String batteryValue = hour.isCharging
        ? '+${fmt1(hour.batteryKw)}'
        : hour.isDischarging
        ? fmt1(hour.batteryKw)
        : '—';

    final meta = <String>[
      tr('Заряд ${fmt0(hour.socEndPct)}%', "Charge ${fmt0(hour.socEndPct)}%"),
      tr('Сеть ${fmt1(hour.gridKw)} кВт', "Grid ${fmt1(hour.gridKw)} kW"),
      if (hour.unusedSurplusKw > 0.05)
        tr(
          'Излишек ${fmt1(hour.unusedSurplusKw)} кВт',
          "Surplus ${fmt1(hour.unusedSurplusKw)} kW",
        ),
    ];

    final action = hour.isCharging
        ? tr('Заряд', 'Charge')
        : hour.isDischarging
        ? tr('Разряд', 'Discharge')
        : tr('Без работы', 'Idle');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(hourLabel(hour.hour), style: text.titleSmall),
                  Text(
                    ' – ${hourLabel(hour.hour + 1)}',
                    style: text.bodySmall?.copyWith(color: c.muted),
                  ),
                ],
              ),
              Text(
                batteryValue == '—'
                    ? action
                    : '$action $batteryValue ${tr("кВт", "kW")}',
                style: text.titleSmall?.copyWith(color: batteryColor),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(reasonText(hour.reason), style: text.bodyMedium),
          const SizedBox(height: 5),
          Text(
            tr(
              'Солнце ${fmt1(hour.solarKw)} кВт · Нагрузка ${fmt1(hour.loadKw)} кВт',
              'Solar ${fmt1(hour.solarKw)} kW · Load ${fmt1(hour.loadKw)} kW',
            ),
            style: text.bodySmall?.copyWith(color: c.muted),
          ),
          Text(
            meta.join(' · '),
            style: text.bodySmall?.copyWith(color: c.muted),
          ),
        ],
      ),
    );
  }
}
