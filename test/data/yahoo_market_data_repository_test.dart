import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:then_bought/data/models/stock.dart';
import 'package:then_bought/data/repositories/market_data_repository.dart';
import 'package:then_bought/data/repositories/stock_repository.dart';
import 'package:then_bought/data/repositories/yahoo_market_data_repository.dart';

int _epoch(DateTime utc) => utc.millisecondsSinceEpoch ~/ 1000;

/// Yahoo 차트 응답 모양의 가짜 JSON.
String _chart({
  required String type,
  required int gmtoffset,
  required List<DateTime> utcTimes,
  required List<double?> adj,
  List<double?>? close,
  (DateTime, DateTime)? regular,
}) => jsonEncode({
  'chart': {
    'result': [
      {
        'meta': {
          'instrumentType': type,
          'gmtoffset': gmtoffset,
          if (regular != null)
            'currentTradingPeriod': {
              'regular': {
                'start': _epoch(regular.$1),
                'end': _epoch(regular.$2),
              },
            },
        },
        'timestamp': [for (final t in utcTimes) _epoch(t)],
        'indicators': {
          'quote': [
            {'close': close ?? adj},
          ],
          'adjclose': [
            {'adjclose': adj},
          ],
        },
      },
    ],
    'error': null,
  },
});

void main() {
  group('parseChart', () {
    test('미국: 수정 종가(adjclose)를 쓰고 빈 값은 건너뛴다', () {
      final body = _chart(
        type: 'ETF',
        gmtoffset: -18000,
        utcTimes: [
          DateTime.utc(2020, 1, 2, 14, 30),
          DateTime.utc(2020, 1, 3, 14, 30),
          DateTime.utc(2020, 1, 6, 14, 30),
        ],
        adj: [207.87, null, 210.0],
        close: [216.16, 214.0, 218.0],
      );
      final p = YahooMarketDataRepository.parseChart(
        body,
        nowEpochSeconds: _epoch(DateTime.utc(2026, 12, 12)),
      );
      expect(p.map((e) => e.date), [
        DateTime(2020, 1, 2),
        DateTime(2020, 1, 6),
      ]);
      expect(p.first.close, 207.87);
    });

    test('장중이면 마지막(당일) 봉은 종가가 아니라서 버린다', () {
      final open = DateTime.utc(2026, 12, 11, 14, 30);
      final close = DateTime.utc(2026, 12, 11, 21);
      final body = _chart(
        type: 'EQUITY',
        gmtoffset: -18000,
        utcTimes: [DateTime.utc(2026, 12, 10, 14, 30), open],
        adj: [100, 101],
        regular: (open, close),
      );
      final during = YahooMarketDataRepository.parseChart(
        body,
        nowEpochSeconds: _epoch(DateTime.utc(2026, 12, 11, 18)),
      );
      expect(during.last.date, DateTime(2026, 12, 10));

      final after = YahooMarketDataRepository.parseChart(
        body,
        nowEpochSeconds: _epoch(DateTime.utc(2026, 12, 11, 22)),
      );
      expect(after.last.date, DateTime(2026, 12, 11));
    });

    test('국내: 한국 시간 기준 날짜', () {
      final body = _chart(
        type: 'EQUITY',
        gmtoffset: 32400,
        utcTimes: [DateTime.utc(2024, 7, 1)], // 09:00 KST
        adj: [81800],
      );
      final p = YahooMarketDataRepository.parseChart(
        body,
        nowEpochSeconds: _epoch(DateTime.utc(2026, 12, 12)),
      );
      expect(p.single.date, DateTime(2024, 7, 1));
    });

    test('환율: 여름철 UTC 23시 봉도 런던 날짜로, 오늘 봉은 버린다', () {
      final body = _chart(
        type: 'CURRENCY',
        gmtoffset: 0,
        utcTimes: [
          DateTime.utc(2024, 7, 1, 23), // 런던 7/2 00:00 (서머타임)
          DateTime.utc(2026, 12, 11),
          DateTime.utc(2026, 12, 12, 3, 30), // 오늘 진행 중
        ],
        adj: [1383.42, 1325.91, 1323.7],
      );
      final p = YahooMarketDataRepository.parseChart(
        body,
        nowEpochSeconds: _epoch(DateTime.utc(2026, 12, 12, 10)),
      );
      expect(p.map((e) => e.date), [
        DateTime(2024, 7, 2),
        DateTime(2026, 12, 11),
      ]);
    });

    test('결과가 없으면 다시 시도할 필요 없는 오류', () {
      expect(
        () => YahooMarketDataRepository.parseChart(
          '{"chart":{"result":null,"error":{"code":"Not Found"}}}',
          nowEpochSeconds: 0,
        ),
        throwsA(
          isA<MarketDataException>().having(
            (e) => e.retryable,
            'retryable',
            false,
          ),
        ),
      );
    });
  });

  test('심볼 변환: 코스피 .KS · 코스닥 .KQ · BRK.B → BRK-B', () {
    const repo = BundledStockRepository();
    String sym(String q) =>
        YahooMarketDataRepository.symbolFor(repo.search(q).first);
    expect(sym('005930'), '005930.KS');
    expect(sym('247540'), '247540.KQ');
    expect(sym('BRK.B'), 'BRK-B');
    expect(sym('QQQ'), 'QQQ');
  });

  group('저장소', () {
    final now = DateTime.utc(2026, 12, 12, 10);
    final fxBody = _chart(
      type: 'CURRENCY',
      gmtoffset: 0,
      utcTimes: [DateTime.utc(2003, 12, 1), DateTime.utc(2024, 3, 1)],
      adj: [1198.4, 1330.0],
    );

    test('환율: 주말은 직전 값, 데이터 시작 전이면 다시 시도 불필요 오류', () async {
      final urls = <String>[];
      final repo = YahooMarketDataRepository(
        httpGet: (uri) async {
          urls.add(uri.toString());
          return fxBody;
        },
        now: () => now,
      );
      expect(await repo.usdKrw(DateTime(2024, 3, 2)), 1330.0);
      // 심볼 'KRW=X'가 이중 인코딩(%253D)되지 않아야 한다.
      expect(urls.single, contains('/v8/finance/chart/KRW=X?'));
      expect(
        () => repo.usdKrw(DateTime(2003, 11, 28)),
        throwsA(
          isA<MarketDataException>().having(
            (e) => e.retryable,
            'retryable',
            false,
          ),
        ),
      );
    });

    test('네트워크 실패는 캐시하지 않아 다시 시도하면 새로 받는다', () async {
      var calls = 0;
      final repo = YahooMarketDataRepository(
        httpGet: (uri) async {
          calls++;
          if (calls == 1) throw Exception('offline');
          return fxBody;
        },
        now: () => now,
      );
      await expectLater(
        repo.usdKrw(DateTime(2024, 3, 1)),
        throwsA(
          isA<MarketDataException>().having(
            (e) => e.retryable,
            'retryable',
            true,
          ),
        ),
      );
      expect(await repo.usdKrw(DateTime(2024, 3, 1)), 1330.0);
      expect(calls, 2);
    });

    test('같은 종목은 한 번만 받는다', () async {
      var calls = 0;
      final repo = YahooMarketDataRepository(
        httpGet: (uri) async {
          calls++;
          expect(uri.path, endsWith('/QQQ'));
          expect(uri.queryParameters['includeAdjustedClose'], 'true');
          return _chart(
            type: 'ETF',
            gmtoffset: -18000,
            utcTimes: [DateTime.utc(2020, 1, 2, 14, 30)],
            adj: [207.87],
          );
        },
        now: () => now,
      );
      final qqq = const BundledStockRepository().defaultStock;
      await Future.wait([
        repo.dailyCloses(qqq, DateTime(2000), DateTime(2030)),
        repo.dailyCloses(qqq, DateTime(2000), DateTime(2030)),
      ]);
      expect(calls, 1);
      expect(qqq.market, Market.us);
    });
  });
}
