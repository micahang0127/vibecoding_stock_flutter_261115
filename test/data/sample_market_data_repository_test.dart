import 'package:flutter_test/flutter_test.dart';
import 'package:then_bought/data/models/stock.dart';
import 'package:then_bought/data/repositories/market_data_repository.dart';
import 'package:then_bought/data/repositories/sample_market_data_repository.dart';
import 'package:then_bought/data/repositories/stock_repository.dart';

void main() {
  const stocks = BundledStockRepository();
  final qqq = stocks.search('QQQ').firstWhere((s) => s.ticker == 'QQQ');
  final today = DateTime(2026, 12, 12); // 토요일

  test('최근 거래일 = 오늘 이전 마지막 평일', () async {
    final repo = SampleMarketDataRepository(today: today);
    expect(repo.latestDay, DateTime(2026, 12, 11));
    final days = await repo.tradingDays(qqq);
    expect(days.last, DateTime(2026, 12, 11));
    expect(days.every((d) => d.weekday <= DateTime.friday), isTrue);
  });

  test('같은 종목은 항상 같은 시세 (시드 고정)', () {
    final a = SampleMarketDataRepository(today: today).closesFor(qqq);
    final b = SampleMarketDataRepository(today: today).closesFor(qqq);
    expect(a.map((p) => p.close), b.map((p) => p.close));
    expect(a, isNotEmpty);
  });

  test('시세는 상장일 이후부터, 가격은 양수', () async {
    final repo = SampleMarketDataRepository(today: today);
    final jepi = stocks.search('JEPI').single;
    final days = await repo.tradingDays(jepi);
    expect(days.first.isBefore(jepi.listedOn), isFalse);
    expect(repo.closesFor(jepi).every((p) => p.close > 0), isTrue);
  });

  group('계산 결과 (서버 investment_window와 같은 규칙)', () {
    final closes = [
      for (var i = 0; i < 1000; i++)
        PricePoint(DateTime(2020, 1, 1 + i), 100.0 + i),
    ];

    test('배율은 산 날 대비, 최고·최저 날짜', () {
      final w = buildPriceWindow(
        closes,
        DateTime(2020, 1, 2),
        DateTime(2020, 1, 4),
      )!;
      expect(w.buyPrice, 101);
      expect(w.resultPrice, 103);
      expect(w.points.map((p) => p.growth), [1, 102 / 101, 103 / 101]);
      expect(w.high.date, DateTime(2020, 1, 4));
      expect(w.low.date, DateTime(2020, 1, 2));
    });

    test('점이 많으면 300개 안팎으로 줄이되 처음·끝·최고·최저는 정확히', () {
      final w = buildPriceWindow(closes, DateTime(2020), DateTime(2030))!;
      expect(w.points.length, inInclusiveRange(299, 301));
      expect(w.points.first.date, closes.first.date);
      expect(w.points.last.date, closes.last.date);
      expect(w.high.growth, closes.last.close / closes.first.close);
    });

    test('하루뿐이면 계산할 수 없다', () {
      expect(
        buildPriceWindow(closes, DateTime(2020, 1, 1), DateTime(2020, 1, 1)),
        isNull,
      );
    });
  });

  test('환율은 1,050~1,450원, 주말은 직전 고시일 값', () async {
    final repo = SampleMarketDataRepository(today: today);
    final fri = await repo.usdKrw(DateTime(2024, 3, 1));
    final sat = await repo.usdKrw(DateTime(2024, 3, 2));
    expect(sat, fri);
    expect(fri, inInclusiveRange(1050, 1450));
  });

  test('인기 종목: 미국 ETF는 디자인 순서', () {
    expect(
      stocks.popular(Market.us, StockKind.etf).map((s) => s.ticker).take(6),
      ['QQQ', 'QLD', 'TQQQ', 'SOXL', 'SPY', 'VOO'],
    );
    expect(stocks.popular(Market.kr, StockKind.individual).first.name, '삼성전자');
    expect(stocks.search(''), isEmpty);
    expect(stocks.search('005930').single.name, '삼성전자');
  });
}
