import 'package:solarbalance/core/i18n/language.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/i18n/ru_text.dart';
import '../../../core/models/run_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_card.dart';
import '../../../core/widgets/line_chart.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../run/run_controller.dart';

enum ForecastQuantity { solar, load }

final forecastQuantityProvider = StateProvider<ForecastQuantity>(
  (ref) => ForecastQuantity.solar,
);

class ForecastErrorScreen extends ConsumerWidget {
  const ForecastErrorScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Localizations.localeOf(context);
    final run = ref.watch(runControllerProvider).run;
    final quantity = ref.watch(forecastQuantityProvider);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    if (run == null) {
      return ScreenScaffold(
        title: tr('Ошибка прогноза', "Forecast error"),
        children: [
          EmptyCard(
            text: tr(
              'Прогноза пока нет. Он появится после расчёта на вкладке «Данные».',
              "Calculate a plan in Data to see the forecast.",
            ),
          ),
        ],
      );
    }

    final f = run.forecast;
    final solar = quantity == ForecastQuantity.solar;
    final maeMain = solar ? f.maeMainSolar : f.maeMainLoad;
    final maeYesterday = solar ? f.maePersistenceSolar : f.maePersistenceLoad;

    double? mainAt(ForecastHour h) => solar ? h.solarKw : h.loadKw;
    double? yesterdayAt(ForecastHour h) =>
        solar ? h.persistenceSolarKw : h.persistenceLoadKw;
    double? meterAt(ForecastHour h) => solar ? h.meterSolarKw : h.meterLoadKw;

    final readings = f.hours.map(meterAt).whereType<double>().toList();
    final measured = readings.fold<double>(0, (sum, v) => sum + v);
    final predicted = f.hours.fold<double>(
      0,
      (sum, h) => sum + (mainAt(h) ?? 0),
    );
    Widget metric((String, String) value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value.$1,
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        Text(value.$2, style: text.bodySmall?.copyWith(color: c.muted)),
      ],
    );
    final hasYesterday = f.hours.any((h) => yesterdayAt(h) != null);

    return ScreenScaffold(
      title: tr('Ошибка прогноза', "Forecast error"),

      children: [
        if (ref.watch(runControllerProvider).demo)
          Text(
            tr(
              'Пример без сервера • только просмотр',
              'Offline example • read only',
            ),
          ),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<ForecastQuantity>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: ForecastQuantity.solar,
                label: Text(tr('Солнце', "Solar")),
              ),
              ButtonSegment(
                value: ForecastQuantity.load,
                label: Text(tr('Нагрузка', "Load")),
              ),
            ],
            selected: {quantity},
            onSelectionChanged: (s) =>
                ref.read(forecastQuantityProvider.notifier).state = s.first,
          ),
        ),
        if (f.hasMeters)
          AppCard(
            child: Column(
              children: [
                for (final pair in [
                  [
                    (
                      maeMain == null
                          ? '—'
                          : tr('${fmt1(maeMain)} кВт', "${fmt1(maeMain)} kW"),
                      tr('Средняя ошибка', "Mean absolute error"),
                    ),
                    (
                      maeMain == null || measured <= 0
                          ? '—'
                          : '${fmt0(maeMain * readings.length * 100 / measured)}%',
                      tr('От среднего значения', "Of the mean"),
                    ),
                  ],
                  [
                    (
                      tr('${fmt0(predicted)} кВт·ч', "${fmt0(predicted)} kWh"),
                      tr('Прогноз за сутки', "Daily forecast"),
                    ),
                    (
                      readings.length == 24
                          ? tr(
                              '${fmt0(measured)} кВт·ч',
                              "${fmt0(measured)} kWh",
                            )
                          : '—',
                      tr('Счётчик за сутки', "Daily meter total"),
                    ),
                  ],
                ])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: AdaptivePair(
                      first: metric(pair.first),
                      second: metric(pair.last),
                    ),
                  ),
                if (hasYesterday)
                  _Mae(
                    title: tr('Как вчера', "Same as yesterday"),
                    value: maeYesterday,
                    color: c.load,
                  ),
              ],
            ),
          )
        else
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Показаний счётчика нет', "No meter readings"),
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr(
                    'Ошибка прогноза не считается. Отсутствие счётчика не означает нулевую ошибку.',
                    "Forecast error is unavailable. Missing readings do not mean zero error.",
                  ),
                  style: text.bodyMedium,
                ),
              ],
            ),
          ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  "${solar ? 'Солнце' : 'Нагрузка'}: ${f.hasMeters ? 'прогноз и счётчик' : 'прогноз'}",
                  "${solar ? 'Solar' : 'Load'}: ${f.hasMeters ? 'forecast and meter' : 'forecast'}",
                ),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              HourlyLineChart(
                height: 210,
                series: [
                  LineSeries(
                    name: tr('Прогноз', "Forecast"),
                    values: [for (final h in f.hours) mainAt(h)],
                    color: c.solar,
                  ),
                  if (hasYesterday)
                    LineSeries(
                      name: tr('Как вчера', "Same as yesterday"),
                      values: [for (final h in f.hours) yesterdayAt(h)],
                      color: c.load,
                      dashed: true,
                    ),
                  if (f.hasMeters)
                    LineSeries(
                      name: tr('Счётчик', "Meter"),
                      values: [for (final h in f.hours) meterAt(h)],
                      color: Theme.of(context).colorScheme.onSurface,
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
                tr('Как построен прогноз', "Forecast method"),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                tr(
                  'Основной: ${methodText(f.mainMethod)}',
                  "Main: ${methodText(f.mainMethod)}",
                ),
                style: text.bodyMedium,
              ),
              Text(
                tr(
                  'Для сравнения: ${methodText(f.persistenceMethod)}',
                  "Baseline: ${methodText(f.persistenceMethod)}",
                ),
                style: text.bodyMedium,
              ),
              if (f.note.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  forecastNote(f.note),
                  style: text.bodySmall?.copyWith(color: c.muted),
                ),
              ],
            ],
          ),
        ),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              if (MediaQuery.sizeOf(context).width >=
                  MediaQuery.textScalerOf(context).scale(355))
                _HeaderRow(showMeter: f.hasMeters, showYesterday: hasYesterday),
              for (final h in f.hours) ...[
                Divider(height: 1, color: c.line),
                _ForecastRow(
                  hour: h.hour,
                  main: mainAt(h),
                  yesterday: hasYesterday ? yesterdayAt(h) : null,
                  meter: f.hasMeters ? meterAt(h) : null,
                  showMeter: f.hasMeters,
                  showYesterday: hasYesterday,
                ),
              ],
            ],
          ),
        ),
        Text(
          tr('Мощность в кВт.', "Power in kW."),
          style: text.bodySmall?.copyWith(color: c.faint),
        ),
      ],
    );
  }
}

class _Mae extends StatelessWidget {
  const _Mae({required this.title, required this.value, required this.color});

  final String title;
  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.bodySmall),
        const SizedBox(height: 2),
        Text(
          value == null
              ? tr('не оценена', "unavailable")
              : tr('${fmt1(value!)} кВт', "${fmt1(value!)} kW"),
          style: text.titleLarge?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          tr('средняя ошибка', "mean absolute error"),
          style: text.bodySmall,
        ),
      ],
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.showMeter, required this.showYesterday});

  final bool showMeter;
  final bool showYesterday;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.colors.faint,
      fontWeight: FontWeight.w600,
    );
    Widget cell(String t) => Expanded(
      child: Text(t, textAlign: TextAlign.right, style: style),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 54, child: Text(tr('Час', "Hour"), style: style)),
          cell(tr('Прогноз', "Forecast")),
          if (showYesterday) cell(tr('Как вчера', "Same as yesterday")),
          if (showMeter) cell(tr('Счётчик', "Meter")),
        ],
      ),
    );
  }
}

class _ForecastRow extends StatelessWidget {
  const _ForecastRow({
    required this.hour,
    required this.main,
    required this.yesterday,
    required this.meter,
    required this.showMeter,
    required this.showYesterday,
  });

  final int hour;
  final double? main;
  final double? yesterday;
  final double? meter;
  final bool showMeter;
  final bool showYesterday;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final text = Theme.of(context).textTheme;
    if (MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(355)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(hourLabel(hour), style: text.titleSmall),
            for (final reading in [
              (tr('Прогноз', 'Forecast'), main),
              if (showYesterday)
                (tr('Как вчера', 'Same as yesterday'), yesterday),
              if (showMeter) (tr('Счётчик', 'Meter'), meter),
            ])
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(reading.$1, style: text.bodySmall),
                  Text(
                    reading.$2 == null
                        ? '—'
                        : '${fmt1(reading.$2!)} ${tr("кВт", "kW")}',
                    style: text.bodyMedium,
                  ),
                ],
              ),
          ],
        ),
      );
    }
    Widget cell(double? v) => Expanded(
      child: Text(
        v == null ? '—' : fmt1(v),
        textAlign: TextAlign.right,
        style: text.bodyMedium,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            child: Text(
              hourLabel(hour),
              style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          cell(main),
          if (showYesterday) cell(yesterday),
          if (showMeter) cell(meter),
        ],
      ),
    );
  }
}
