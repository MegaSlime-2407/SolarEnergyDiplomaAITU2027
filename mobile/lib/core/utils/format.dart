import '../i18n/language.dart';

String fmt1(double v) => v
    .toStringAsFixed(1)
    .replaceAll('.', english ? '.' : ',')
    .replaceAll('-', '−');

String fmt2(double v) => v
    .toStringAsFixed(2)
    .replaceAll('.', english ? '.' : ',')
    .replaceAll('-', '−');

String fmt0(double v) => v.round().toString().replaceAll('-', '−');

String hourLabel(int h) => '${(h % 24).toString().padLeft(2, '0')}:00';

String pct(double? share) => share == null ? '—' : '${fmt1(share * 100)}%';

String dateTimeLabel(DateTime? t) {
  if (t == null) return '';
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.day)}.${two(l.month)}.${l.year} ${two(l.hour)}:${two(l.minute)}';
}

String trimNum(double v) =>
    v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
