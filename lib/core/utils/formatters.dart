import 'package:intl/intl.dart';

final _krw = NumberFormat('#,##0', 'ko_KR');
final _usd = NumberFormat('#,##0.00', 'en_US');
final _pct = NumberFormat('#,##0.00', 'en_US');
final _qty = NumberFormat('#,##0.####', 'en_US');
final _int = NumberFormat('#,##0', 'en_US');

String _sign(num v, bool signed) =>
    signed ? (v > 0 ? '+' : (v < 0 ? '-' : '')) : (v < 0 ? '-' : '');

/// 35407048 → "₩35,407,048", signed: "+₩25,407,048"
String formatKrw(double v, {bool signed = false}) =>
    '${_sign(v.round(), signed)}₩${_krw.format(v.abs().round())}';

/// 26703.96 → "$26,703.96", signed: "+$384.62"
String formatUsd(double v, {bool signed = false}) =>
    '${_sign(v, signed)}\$${_usd.format(v.abs())}';

/// 시장 통화로 표시. 국내 종목 가격은 원화, 미국 종목 가격은 달러.
String formatMoney(double v, {required bool usd, bool signed = false}) =>
    usd ? formatUsd(v, signed: signed) : formatKrw(v, signed: signed);

/// 2.5407 → "+254.07%"
String formatPercent(double ratio) {
  final r = (ratio * 10000).round() / 100;
  return '${r > 0 ? '+' : (r < 0 ? '-' : '')}${_pct.format(r.abs())}%';
}

/// 41.68781 → "41.6878주"
String formatQuantity(double q) => '${_qty.format(q)}주';

/// 1154.3 → "1,154원"
String formatFx(double v) => '${_int.format(v.round())}원';

/// 숫자 입력용 천 단위 콤마. 10000000 → "10,000,000"
String formatAmountInput(double v, {required bool usd}) =>
    usd ? NumberFormat('#,##0.##', 'en_US').format(v) : _int.format(v.round());

/// 2020-01-02 → "2020-01-02"
String formatDateIso(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

/// 2020-01-02 → "2020. 1. 2. (목)"
String formatDateField(DateTime d) =>
    DateFormat('yyyy. M. d. (E)', 'ko_KR').format(d);

/// 2020-01-02 → "2020년 1월 2일"
String formatDateKo(DateTime d) => DateFormat('yyyy년 M월 d일', 'ko_KR').format(d);

/// 2026-12-12 → "2026년 12월 12일 토요일"
String formatDateWithWeekday(DateTime d) =>
    DateFormat('yyyy년 M월 d일 EEEE', 'ko_KR').format(d);

/// 1999-03-10 → "1999. 3. 10."
String formatDateShort(DateTime d) => DateFormat('yyyy. M. d.').format(d);
