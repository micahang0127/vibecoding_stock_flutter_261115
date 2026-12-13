import '../data/models/stock.dart';

/// 시뮬레이션 계산 입력.
///
/// 기호는 MVP 전략 문서 '계산 로직 정의'를 따른다.
/// - [amount] 매수금액 A
/// - [buyPrice] 매수일 수정 종가 P0 (종목 통화)
/// - [resultPrice] 결과일 수정 종가 P1 (종목 통화)
/// - [buyFx] 매수일 원/달러 매매기준율 E0
/// - [resultFx] 결과일 원/달러 매매기준율 E1
class CalcInput {
  const CalcInput({
    required this.market,
    required this.amount,
    required this.inputCurrency,
    required this.buyPrice,
    required this.resultPrice,
    required this.buyFx,
    required this.resultFx,
  }) : assert(amount > 0),
       assert(buyPrice > 0),
       assert(resultPrice > 0),
       assert(buyFx > 0),
       assert(resultFx > 0);

  final Market market;
  final double amount;
  final InputCurrency inputCurrency;
  final double buyPrice;
  final double resultPrice;
  final double buyFx;
  final double resultFx;
}

/// 원화·달러 각각의 매수원금/평가금 (환율 적용·미적용).
class CalcResult {
  const CalcResult({
    required this.quantity,
    required this.costKrw,
    required this.valueKrwFx,
    required this.valueKrwNoFx,
    required this.costUsd,
    required this.valueUsdFx,
    required this.valueUsdNoFx,
  });

  /// 보유 주식 수 (소수점 매수 가정). 표시할 때 소수점 4자리로 반올림.
  /// 계산에는 반올림하지 않은 값을 쓴다 (문서 검산 예시와 일치).
  final double quantity;

  final double costKrw;

  /// 환율 적용 원화 평가금 (결과일 환율 E1).
  final double valueKrwFx;

  /// 환율 미적용 원화 평가금 (매수일 환율 E0 고정 → 순수 주가 효과).
  final double valueKrwNoFx;

  final double costUsd;
  final double valueUsdFx;
  final double valueUsdNoFx;

  double profitKrw({required bool applyFx}) =>
      (applyFx ? valueKrwFx : valueKrwNoFx) - costKrw;
  double profitUsd({required bool applyFx}) =>
      (applyFx ? valueUsdFx : valueUsdNoFx) - costUsd;

  double returnKrw({required bool applyFx}) =>
      profitKrw(applyFx: applyFx) / costKrw;
  double returnUsd({required bool applyFx}) =>
      profitUsd(applyFx: applyFx) / costUsd;

  /// 원화 기준 환차손익 = 적용 수익 − 미적용 수익. (국내 종목은 0)
  double get fxGainKrw => valueKrwFx - valueKrwNoFx;

  /// 달러 기준 환차손익. (미국 종목은 0)
  double get fxGainUsd => valueUsdFx - valueUsdNoFx;
}

/// 수수료·세금·환전 스프레드는 반영하지 않는다 (MVP).
CalcResult calculate(CalcInput i) {
  switch (i.market) {
    case Market.us:
      // 미국 종목: 가격이 달러.
      final buyUsd = i.inputCurrency == InputCurrency.krw
          ? i.amount / i.buyFx
          : i.amount;
      final costKrw = i.inputCurrency == InputCurrency.krw
          ? i.amount
          : i.amount * i.buyFx;
      final q = buyUsd / i.buyPrice;
      final valueUsd = q * i.resultPrice;
      return CalcResult(
        quantity: q,
        costKrw: costKrw,
        valueKrwFx: valueUsd * i.resultFx,
        valueKrwNoFx: valueUsd * i.buyFx,
        costUsd: buyUsd,
        valueUsdFx: valueUsd,
        valueUsdNoFx: valueUsd,
      );
    case Market.kr:
      // 국내 종목: 가격이 원화. 달러 입력은 매수일 환율로 원화 환전 후 매수.
      final costKrw = i.inputCurrency == InputCurrency.krw
          ? i.amount
          : i.amount * i.buyFx;
      final q = costKrw / i.buyPrice;
      final valueKrw = q * i.resultPrice;
      return CalcResult(
        quantity: q,
        costKrw: costKrw,
        valueKrwFx: valueKrw,
        valueKrwNoFx: valueKrw,
        costUsd: costKrw / i.buyFx,
        valueUsdFx: valueKrw / i.resultFx,
        valueUsdNoFx: valueKrw / i.buyFx,
      );
  }
}

/// 날짜별 평가 금액 1건 (종목 통화).
class ValuePoint {
  const ValuePoint(this.date, this.value);
  final DateTime date;
  final double value;
}

/// 보유 주식 수 [quantity] × 날짜별 종가 → 평가 금액 흐름.
List<ValuePoint> valueSeries(
  double quantity,
  Iterable<({DateTime date, double close})> closes,
) => [for (final c in closes) ValuePoint(c.date, quantity * c.close)];

/// 기간 중 가장 높았을 때 / 가장 낮았을 때. 비어 있으면 null.
({ValuePoint high, ValuePoint low})? valueRange(List<ValuePoint> series) {
  if (series.isEmpty) return null;
  var high = series.first, low = series.first;
  for (final p in series) {
    if (p.value > high.value) high = p;
    if (p.value < low.value) low = p;
  }
  return (high: high, low: low);
}
