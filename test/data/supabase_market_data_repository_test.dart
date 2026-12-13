import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:then_bought/data/repositories/market_data_repository.dart';
import 'package:then_bought/data/repositories/stock_repository.dart';
import 'package:then_bought/data/repositories/supabase_market_data_repository.dart';

const _config = SupabaseConfig(
  url: 'https://example.supabase.co',
  anonKey: 'sb_publishable_test',
);

/// 서버 investment_window 응답 예시: 카카오 2021-04-12 → 04-16 (04-15에 5:1 분할, 서버가 보정함)
final _kakaoWindow = jsonEncode({
  'bd': 20210412,
  'rd': 20210416,
  'bp': 112000,
  'rp': 119000,
  'd': [20210412, 20210413, 20210414, 20210415, 20210416],
  'g': [1, 1, 1, 1.075893, 1.0625],
  'hd': 20210415,
  'hg': 1.075893,
  'ld': 20210412,
  'lg': 1,
});

Matcher _marketError({required bool retryable}) => throwsA(
  isA<MarketDataException>().having((e) => e.retryable, 'retryable', retryable),
);

void main() {
  final stocks = const BundledStockRepository();
  final samsung = stocks.search('005930').single;
  final qqq = stocks.search('QQQ').firstWhere((s) => s.ticker == 'QQQ');

  group('응답 해석', () {
    test('계산 결과', () {
      final w = SupabaseMarketDataRepository.parseWindow(_kakaoWindow);
      expect(w.buyDate, DateTime(2021, 4, 12));
      expect(w.resultDate, DateTime(2021, 4, 16));
      expect(w.buyPrice, 112000);
      expect(w.resultPrice, 119000);
      expect(w.points.map((p) => p.growth), [1, 1, 1, 1.075893, 1.0625]);
      expect(w.high.date, DateTime(2021, 4, 15));
      expect(w.low.growth, 1);
    });

    test('서버가 null을 주면 다시 시도할 필요 없는 오류', () {
      expect(
        () => SupabaseMarketDataRepository.parseWindow('null'),
        _marketError(retryable: false),
      );
    });

    test('형식이 깨진 응답', () {
      expect(
        () => SupabaseMarketDataRepository.parseWindow('{"d":[1],"g":[]}'),
        throwsA(isA<MarketDataException>()),
      );
    });

    test('거래일은 날짜만', () {
      expect(
        SupabaseMarketDataRepository.parseDays('{"d":[20240102,20240103]}'),
        [DateTime(2024, 1, 2), DateTime(2024, 1, 3)],
      );
    });
  });

  group('저장소', () {
    test('원본 시세 대신 거래일·계산 결과 함수만 부른다', () async {
      final calls = <Uri>[];
      late Map<String, String> sent;
      final repo = SupabaseMarketDataRepository(
        config: _config,
        httpGet: (uri, headers) async {
          calls.add(uri);
          sent = headers;
          return switch (uri.path) {
            '/rest/v1/rpc/trading_days' => (
              status: 200,
              body: '{"d":[20240102,20240103]}',
            ),
            '/rest/v1/rpc/investment_window' => (
              status: 200,
              body: _kakaoWindow,
            ),
            _ => (status: 404, body: ''),
          };
        },
      );

      final days = await repo.tradingDays(samsung);
      expect(days, [DateTime(2024, 1, 2), DateTime(2024, 1, 3)]);
      expect(calls.single.queryParameters['p_symbol'], 'KR:005930');
      expect(sent['apikey'], 'sb_publishable_test');
      // 새 방식 키는 Authorization 헤더에 넣지 않는다.
      expect(sent.containsKey('Authorization'), isFalse);

      final w = await repo.priceWindow(
        samsung,
        DateTime(2021, 4, 12),
        DateTime(2021, 4, 16),
      );
      expect(calls.last.queryParameters, {
        'p_symbol': 'KR:005930',
        'p_buy': '2021-04-12',
        'p_result': '2021-04-16',
      });
      expect(w.resultPrice, 119000);
      expect(
        calls.map((u) => u.path),
        isNot(contains(contains('price_series'))),
      );
    });

    test('같은 조건의 계산 결과는 다시 받지 않는다', () async {
      var calls = 0;
      final repo = SupabaseMarketDataRepository(
        config: _config,
        httpGet: (uri, headers) async {
          calls++;
          return (status: 200, body: _kakaoWindow);
        },
      );
      final a = DateTime(2021, 4, 12), b = DateTime(2021, 4, 16);
      await repo.priceWindow(samsung, a, b);
      await repo.priceWindow(samsung, a, b);
      expect(calls, 1);
    });

    test('실패한 계산 요청은 남기지 않아 다시 시도하면 새로 받는다', () async {
      var calls = 0;
      final repo = SupabaseMarketDataRepository(
        config: _config,
        httpGet: (uri, headers) async {
          calls++;
          return calls == 1
              ? (status: 503, body: '')
              : (status: 200, body: _kakaoWindow);
        },
      );
      final a = DateTime(2021, 4, 12), b = DateTime(2021, 4, 16);
      await expectLater(
        repo.priceWindow(samsung, a, b),
        _marketError(retryable: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect((await repo.priceWindow(samsung, a, b)).buyPrice, 112000);
      expect(calls, 2);
    });

    test('환율은 fx_series, 쉬는 날은 직전 고시일 값', () async {
      late Uri called;
      final repo = SupabaseMarketDataRepository(
        config: _config,
        httpGet: (uri, headers) async {
          called = uri;
          return (
            status: 200,
            body: '{"d":[20240102,20240105],"c":[1300,1310]}',
          );
        },
      );
      expect(await repo.usdKrw(DateTime(2024, 1, 4)), 1300);
      expect(called.path, '/rest/v1/rpc/fx_series');
      await expectLater(
        repo.usdKrw(DateTime(2023, 12, 1)),
        _marketError(retryable: false),
      );
    });

    test('예전 방식 anon 키(JWT)는 Authorization에도 넣는다', () async {
      late Map<String, String> sent;
      final repo = SupabaseMarketDataRepository(
        config: const SupabaseConfig(
          url: 'https://example.supabase.co',
          anonKey: 'eyJhbGciOi.test',
        ),
        httpGet: (uri, headers) async {
          sent = headers;
          return (status: 200, body: '{"d":[20240102],"c":[1300]}');
        },
      );
      await repo.usdKrw(DateTime(2024, 1, 2));
      expect(sent['Authorization'], 'Bearer eyJhbGciOi.test');
    });

    test('거래일이 없으면 다시 시도할 필요 없는 오류', () async {
      final repo = SupabaseMarketDataRepository(
        config: _config,
        httpGet: (uri, headers) async => (status: 200, body: '{"d":[]}'),
      );
      expect(repo.tradingDays(qqq), _marketError(retryable: false));
    });

    test('서버 오류는 다시 시도할 수 있는 오류', () async {
      final repo = SupabaseMarketDataRepository(
        config: _config,
        httpGet: (uri, headers) async => (status: 503, body: ''),
      );
      expect(repo.usdKrw(DateTime(2024)), _marketError(retryable: true));
    });

    test('설정이 없으면 요청하지 않고 오류', () async {
      var calls = 0;
      final repo = SupabaseMarketDataRepository(
        config: const SupabaseConfig(url: '', anonKey: ''),
        httpGet: (uri, headers) async {
          calls++;
          return (status: 200, body: '{}');
        },
      );
      await expectLater(
        repo.usdKrw(DateTime(2024)),
        _marketError(retryable: false),
      );
      expect(calls, 0);
    });
  });
}
