import 'package:flutter_test/flutter_test.dart';
import 'package:then_bought/core/utils/formatters.dart';
import 'package:then_bought/data/models/stock.dart';
import 'package:then_bought/domain/calculator.dart';

void main() {
  group('미국 종목 — 문서 검산 예시 (100만 원, P0=\$100, P1=\$150, E0=1300, E1=1400)', () {
    final r = calculate(
      const CalcInput(
        market: Market.us,
        amount: 1000000,
        inputCurrency: InputCurrency.krw,
        buyPrice: 100,
        resultPrice: 150,
        buyFx: 1300,
        resultFx: 1400,
      ),
    );

    test('매수 달러 / 주식 수', () {
      expect(formatUsd(r.costUsd), r'$769.23');
      expect(formatQuantity(r.quantity), '7.6923주');
    });

    test('달러 평가금 / 달러 수익', () {
      expect(formatUsd(r.valueUsdFx), r'$1,153.85');
      expect(formatUsd(r.profitUsd(applyFx: true), signed: true), r'+$384.62');
      expect(formatPercent(r.returnUsd(applyFx: true)), '+50.00%');
    });

    test('환율 적용 원화 수익', () {
      expect(formatKrw(r.valueKrwFx), '₩1,615,385');
      expect(formatKrw(r.profitKrw(applyFx: true), signed: true), '+₩615,385');
      expect(formatPercent(r.returnKrw(applyFx: true)), '+61.54%');
    });

    test('환율 미적용 원화 수익', () {
      expect(formatKrw(r.valueKrwNoFx), '₩1,500,000');
      expect(formatKrw(r.profitKrw(applyFx: false), signed: true), '+₩500,000');
      expect(formatPercent(r.returnKrw(applyFx: false)), '+50.00%');
    });

    test('환차손익 = 적용 수익 − 미적용 수익', () {
      expect(formatKrw(r.fxGainKrw, signed: true), '+₩115,385');
      expect(
        r.profitKrw(applyFx: true),
        closeTo(r.profitKrw(applyFx: false) + r.fxGainKrw, 1e-6),
      );
    });
  });

  test('미국 종목 달러 입력: 원화 원금은 매수일 환율로 환산', () {
    final r = calculate(
      const CalcInput(
        market: Market.us,
        amount: 1000,
        inputCurrency: InputCurrency.usd,
        buyPrice: 100,
        resultPrice: 90,
        buyFx: 1300,
        resultFx: 1200,
      ),
    );
    expect(r.quantity, closeTo(10, 1e-9));
    expect(r.costKrw, 1300000);
    expect(r.profitUsd(applyFx: true), closeTo(-100, 1e-9));
    expect(r.valueKrwFx, closeTo(1080000, 1e-6));
    expect(r.fxGainKrw, closeTo(-90000, 1e-6));
  });

  test('국내 종목: 원화 결과는 환율 무관, 달러 표시만 토글 영향', () {
    final r = calculate(
      const CalcInput(
        market: Market.kr,
        amount: 1000000,
        inputCurrency: InputCurrency.krw,
        buyPrice: 50000,
        resultPrice: 60000,
        buyFx: 1300,
        resultFx: 1400,
      ),
    );
    expect(r.quantity, closeTo(20, 1e-9));
    expect(r.profitKrw(applyFx: true), closeTo(200000, 1e-6));
    expect(r.fxGainKrw, 0);
    expect(r.valueUsdNoFx, closeTo(1200000 / 1300, 1e-9));
    expect(r.valueUsdFx, closeTo(1200000 / 1400, 1e-9));
  });

  test('손실 결과 포맷', () {
    expect(formatKrw(-123456.4, signed: true), '-₩123,456');
    expect(formatPercent(-0.1234), '-12.34%');
  });

  group('평가 금액 흐름', () {
    final series = valueSeries(2, [
      (date: DateTime(2024, 1, 2), close: 100),
      (date: DateTime(2024, 1, 3), close: 80),
      (date: DateTime(2024, 1, 4), close: 130),
      (date: DateTime(2024, 1, 5), close: 120),
    ]);

    test('주식 수 × 종가', () {
      expect(series.map((p) => p.value), [200, 160, 260, 240]);
    });

    test('기간 중 최고·최저와 그 날짜', () {
      final r = valueRange(series)!;
      expect(r.high.value, 260);
      expect(r.high.date, DateTime(2024, 1, 4));
      expect(r.low.value, 160);
      expect(r.low.date, DateTime(2024, 1, 3));
    });

    test('빈 목록이면 null', () {
      expect(valueRange(const []), isNull);
    });
  });
}
