import '../../plan/presentation/decision_buttons.dart';
import 'package:solarbalance/core/i18n/language.dart';
import 'dart:math' as math;
import '../../../core/widgets/line_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/ru_text.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_card.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../plan/domain/plan_models.dart';
import '../../run/run_controller.dart';

class BalanceScreen extends ConsumerWidget {
  const BalanceScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Localizations.localeOf(context);
    final run = ref.watch(runControllerProvider).run;
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    if (run == null) {
      return ScreenScaffold(
        title: tr('Баланс за день', "Daily balance"),
        children: [
          EmptyCard(
            text: tr(
              'Баланс пуст, пока нет расчёта. Загрузите сценарий или файл на вкладке «Данные».',
              "Choose a scenario or file in Data and calculate a plan to see the daily balance.",
            ),
          ),
        ],
      );
    }

    final state = ref.watch(runControllerProvider);
    final notifier = ref.read(runControllerProvider.notifier);
    final main = run.main.indicators;
    final hours = run.main.hours;
    final direct = hours.fold<double>(
      0,
      (sum, h) => sum + math.min(h.solarKw, h.loadKw),
    );
    final parts = [
      (direct, c.solar, tr('Сразу на предприятие', "Direct use")),
      (
        hours.fold<double>(0, (sum, h) => sum + h.chargeKw),
        c.battery,
        tr('В батарею', "To battery"),
      ),
      (main.unusedSurplusKwh, c.line, tr('Излишек', "Surplus")),
    ];
    final rule = run.simpleRule.indicators;
    final limit = run.limits.dailyCycleLimit;
    final peak = [
      main.solarUsedKwh,
      rule.solarUsedKwh,
      main.gridKwh,
      rule.gridKwh,
      main.unusedSurplusKwh,
      rule.unusedSurplusKwh,
      1.0,
    ].reduce((a, b) => a > b ? a : b);

    return ScreenScaffold(
      title: tr('Баланс за день', "Daily balance"),
      subtitle: '${titleText(run.facilityName)} · ${labelText(run.labelled)}',
      footer: state.demo
          ? Text(
              tr(
                'Пример без сервера • только просмотр',
                "Offline example • read only",
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.decisionError != null)
                  Text(state.decisionError!, style: TextStyle(color: c.alert)),
                if (run.decision != null)
                  Text(
                    run.decision == 'accept'
                        ? tr('План принят', "Plan accepted")
                        : tr('План отклонён', "Plan rejected"),
                  ),
                DecisionButtons(
                  onDecision: state.busy ? null : notifier.decide,
                ),
              ],
            ),
      children: [
        if (run.simpleRule.warning != null)
          WarningCard(
            text: tr(
              '${warningText(run.simpleRule.warning!)} Цикл: ${fmt2(rule.equivalentCycles)} при лимите ${fmt2(limit)}. Основной расчёт: ${fmt2(main.equivalentCycles)}.',
              "${warningText(run.simpleRule.warning!)} Cycles: ${fmt2(rule.equivalentCycles)} of ${fmt2(limit)}. Main calculation: ${fmt2(main.equivalentCycles)}.",
            ),
            color: c.alert,
            background: c.alertSoft,
          ),
        if (!main.limitsOk)
          WarningCard(
            text: tr(
              'Основной расчёт нарушает предел батареи.',
              "The main calculation exceeds a battery limit.",
            ),
            color: c.alert,
            background: c.alertSoft,
          ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Солнечной энергии используется', "Solar energy used"),
                style: text.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(
                pct(main.solarUtilization).replaceFirst(RegExp(r'[,.]0%'), '%'),
                style: text.displaySmall?.copyWith(
                  color: c.solar,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                main.solarKwh > 0
                    ? tr(
                        'Без батареи было бы ${fmt0(100 * direct / main.solarKwh)}%',
                        "Without the battery: ${fmt0(100 * direct / main.solarKwh)}%",
                      )
                    : tr('Нет выработки', "No generation"),
                style: text.bodySmall?.copyWith(color: c.muted),
              ),
              if (main.solarUtilization == null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    tr(
                      'Солнечной выработки в этот день нет, доля не определена.',
                      "No solar generation today. The share is undefined.",
                    ),
                    style: text.bodySmall?.copyWith(color: c.muted),
                  ),
                ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Row(
                  children: [
                    for (final part in parts)
                      if (part.$1 > 0)
                        Expanded(
                          flex: math.max(1, (part.$1 * 100).round()),
                          child: Container(height: 21, color: part.$2),
                        ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              for (final part in parts)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 10,
                      runSpacing: 3,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _Dot(color: part.$2),
                            const SizedBox(width: 7),
                            Flexible(
                              child: Text(
                                part.$3,
                                style: text.bodySmall?.copyWith(color: c.muted),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${fmt1(part.$1)} ${tr("кВт·ч", "kWh")}',
                          style: text.titleSmall,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Сутки по часам', "Day by hour"),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              HourlyLineChart(
                height: 210,
                series: [
                  LineSeries(
                    name: tr('Солнце, кВт', "Solar, kW"),
                    values: [for (final h in hours) h.solarKw],
                    color: c.solar,
                    fill: true,
                  ),
                  LineSeries(
                    name: tr('Нагрузка, кВт', "Load, kW"),
                    values: [for (final h in hours) h.loadKw],
                    color: c.load,
                  ),
                ],
              ),
            ],
          ),
        ),
        ChartCard(
          title: tr('Работа батареи, кВт', "Battery power, kW"),
          series: [
            LineSeries(
              name: tr('Заряд', "Charge"),
              bars: true,
              color: c.battery,
              values: [for (final h in hours) h.chargeKw],
            ),
            LineSeries(
              name: tr('Разряд', "Discharge"),
              bars: true,
              color: c.load,
              values: [for (final h in hours) -h.dischargeKw],
            ),
          ],
        ),
        ChartCard(
          title: tr('Заряд в конце часа, %', "End-of-hour charge, %"),
          percent: true,
          series: [
            LineSeries(
              name: tr('Простое правило', "Simple rule"),
              color: c.faint,
              values: [for (final h in run.simpleRule.hours) h.socEndPct],
            ),
            LineSeries(
              name: tr('Основной расчёт', "Main calculation"),
              color: c.load,
              values: [for (final h in hours) h.socEndPct],
            ),
            LineSeries(
              name: tr('Мин. заряд', "Min. charge"),
              dashed: true,
              color: c.battery,
              values: List.filled(hours.length, run.limits.socMin * 100),
            ),
            LineSeries(
              name: tr('Макс. заряд', "Max. charge"),
              dashed: true,
              color: c.solar,
              values: List.filled(hours.length, run.limits.socMax * 100),
            ),
          ],
        ),
        if (run.comparison.note.isNotEmpty)
          Text(comparisonNote(run.comparison.note), style: text.bodySmall),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Энергия за сутки, кВт·ч', "Daily energy, kWh"),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              _BarPair(
                label: tr('Солнце использовано', "Solar used"),
                main: main.solarUsedKwh,
                rule: rule.solarUsedKwh,
                peak: peak,
              ),
              _BarPair(
                label: tr('Из сети', "From grid"),
                main: main.gridKwh,
                rule: rule.gridKwh,
                peak: peak,
              ),
              _BarPair(
                label: tr('Излишек без использования', "Unused surplus"),
                main: main.unusedSurplusKwh,
                rule: rule.unusedSurplusKwh,
                peak: peak,
              ),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  for (final item in [
                    (c.solar, tr('Основной расчёт', 'Main calculation')),
                    (c.load, tr('Простое правило', 'Simple rule')),
                  ])
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _Dot(color: item.$1),
                        const SizedBox(width: 6),
                        Flexible(child: Text(item.$2, style: text.bodySmall)),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Циклы батареи', "Battery cycles"),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              _BarPair(
                label: tr(
                  'Лимит циклов: ${fmt2(limit)}',
                  "Cycle limit: ${fmt2(limit)}",
                ),
                main: main.equivalentCycles,
                rule: rule.equivalentCycles,
                peak: math.max(
                  .01,
                  math.max(
                    limit,
                    math.max(main.equivalentCycles, rule.equivalentCycles),
                  ),
                ),
                cycles: true,
              ),
              Wrap(
                spacing: 14,
                children: [
                  Text(
                    tr('Основной расчёт', "Main calculation"),
                    style: text.bodySmall?.copyWith(color: c.solar),
                  ),
                  Text(
                    tr('Простое правило', "Simple rule"),
                    style: text.bodySmall?.copyWith(color: c.load),
                  ),
                ],
              ),
            ],
          ),
        ),
        _IndicatorsCard(
          title: tr('Основной расчёт', "Main calculation"),
          arm: run.main,
          limit: limit,
        ),
        _IndicatorsCard(
          title: tr('Простое правило', "Simple rule"),
          arm: run.simpleRule,
          limit: limit,
        ),
        Text(
          tr(
            'Заряд в конце суток показан у обоих расчётов: так видно, что энергия из сети не потеряна, а осталась в батарее.',
            "Both calculations show the final charge so you can see how much energy remains in the battery.",
          ),
          style: text.bodySmall?.copyWith(color: c.faint),
        ),
      ],
    );
  }
}

class _IndicatorsCard extends StatelessWidget {
  const _IndicatorsCard({
    required this.title,
    required this.arm,
    required this.limit,
  });

  final String title;
  final Arm arm;
  final double limit;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final i = arm.indicators;

    Widget row(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        runSpacing: 2,
        children: [
          Text(label, style: text.bodySmall?.copyWith(color: c.muted)),
          Text(
            value,
            style: text.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          row(
            tr('Солнце использовано', "Solar used"),
            tr(
              '${fmt1(i.solarUsedKwh)} из ${fmt1(i.solarKwh)} кВт·ч',
              "${fmt1(i.solarUsedKwh)} of ${fmt1(i.solarKwh)} kWh",
            ),
          ),
          row(tr('Доля солнца', "Solar share"), pct(i.solarUtilization)),
          row(
            tr('Из сети', "From grid"),
            tr('${fmt1(i.gridKwh)} кВт·ч', "${fmt1(i.gridKwh)} kWh"),
          ),
          row(
            tr('Пик из сети', "Peak grid power"),
            tr('${fmt1(i.gridPeakKw)} кВт', "${fmt1(i.gridPeakKw)} kW"),
          ),
          row(
            tr('Излишек без использования', "Unused surplus"),
            tr(
              '${fmt1(i.unusedSurplusKwh)} кВт·ч',
              "${fmt1(i.unusedSurplusKwh)} kWh",
            ),
          ),
          row(
            tr('Эквивалентные циклы', "Equivalent cycles"),
            tr(
              '${fmt2(i.equivalentCycles)} из ${fmt2(limit)}',
              "${fmt2(i.equivalentCycles)} of ${fmt2(limit)}",
            ),
            color: i.cycleLimitHeld ? c.solar : c.alert,
          ),
          row(
            tr('Лимит циклов', "Cycle limit"),
            i.cycleLimitHeld
                ? tr('соблюдён', "within limit")
                : tr('превышен', "exceeded"),
            color: i.cycleLimitHeld ? c.solar : c.alert,
          ),
          row(
            tr('Заряд в конце суток', "End-of-day charge"),
            '${fmt0(arm.finalSoc * 100)}%',
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 10,
    height: 10,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _BarPair extends StatelessWidget {
  const _BarPair({
    required this.label,
    required this.main,
    required this.rule,
    required this.peak,
    this.cycles = false,
  });

  final String label;
  final double main;
  final double rule;
  final double peak;
  final bool cycles;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    Widget bar(double v, Color color) => Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: (v / peak).clamp(0.0, 1.0),
              minHeight: 8,
              color: color,
              backgroundColor: c.soft,
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: MediaQuery.textScalerOf(context).scale(60),
          child: Text(
            cycles ? fmt2(v) : fmt1(v),
            textAlign: TextAlign.right,
            style: text.bodySmall?.copyWith(color: c.muted),
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySmall),
          const SizedBox(height: 4),
          bar(main, c.solar),
          const SizedBox(height: 3),
          bar(rule, c.load),
        ],
      ),
    );
  }
}
