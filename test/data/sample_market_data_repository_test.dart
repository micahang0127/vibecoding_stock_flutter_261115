import 'package:flutter_test/flutter_test.dart';
import 'package:then_bought/data/models/stock.dart';
import 'package:then_bought/data/repositories/sample_market_data_repository.dart';
import 'package:then_bought/data/repositories/stock_repository.dart';

void main() {
  const stocks = BundledStockRepository();
  final qqq = stocks.defaultStock;
  final today = DateTime(2026, 12, 12); // 토요일

  test('최근 거래일 = 오늘 이전 마지막 평일', () async {
    final repo = SampleMarketDataRepository(today: today);
    expect(repo.latestDay, DateTime(2026, 12, 11));
    final days = await repo.tradingDays(Market.us);
    expect(days.last, DateTime(2026, 12, 11));
    expect(days.every((d) => d.weekday <= DateTime.friday), isTrue);
  });

  test('같은 종목은 항상 같은 시세 (시드 고정)', () async {
    final a = await SampleMarketDataRepository(today: today)
        .dailyCloses(qqq, DateTime(2020), DateTime(2021));
    final b = await SampleMarketDataRepository(today: today)
        .dailyCloses(qqq, DateTime(2020), DateTime(2021));
    expect(a.map((p) => p.close), b.map((p) => p.close));
    expect(a, isNotEmpty);
  });

  test('시세는 상장일 이후부터, 가격은 양수', () async {
    final repo = SampleMarketDataRepository(today: today);
    final jepi = stocks.search('JEPI').single;
    final closes = await repo.dailyCloses(jepi, DateTime(1990), DateTime(2100));
    expect(closes.first.date.isBefore(jepi.listedOn), isFalse);
    expect(closes.every((p) => p.close > 0), isTrue);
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
