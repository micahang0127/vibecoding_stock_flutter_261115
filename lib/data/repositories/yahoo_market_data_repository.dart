import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../../domain/trading_calendar.dart';
import '../models/stock.dart';
import 'market_data_repository.dart';

/// URL을 받아 응답 본문(JSON 문자열)을 돌려주는 함수. 테스트에서 바꿔 끼운다.
typedef HttpGet = Future<String> Function(Uri uri);

/// Yahoo Finance 차트 API에서 일별 수정 종가와 원/달러 환율을 가져온다.
///
/// ⚠️ 키 없이 쓰는 비공식 API다. 개발·검증용으로 쓰고, 출시 전에는
/// 자체 백엔드 구현체로 바꾼다. (약관상 상업적 이용 불가, 예고 없이 막힐 수 있음)
///
/// - 종가는 `adjclose`(배당·분할 반영)를 쓴다.
/// - 종목별 전체 기간을 한 번 받아 메모리에 캐시한다.
/// - 아직 끝나지 않은 당일 봉은 종가가 아니므로 버린다.
class YahooMarketDataRepository implements MarketDataRepository {
  YahooMarketDataRepository({HttpGet? httpGet, DateTime Function()? now})
    : _get = httpGet ?? _defaultGet,
      _now = now ?? DateTime.now;

  final HttpGet _get;
  final DateTime Function() _now;

  /// 진행 중인 요청도 캐시해 같은 종목을 동시에 두 번 받지 않는다.
  final _cache = <String, Future<List<PricePoint>>>{};

  static const _fxSymbol = 'KRW=X';

  /// 시장별 거래일을 대표하는 종목 (거래일 목록용).
  static const _calendarProxy = {Market.us: 'SPY', Market.kr: '069500.KS'};

  /// 우리 종목 코드 → Yahoo 심볼.
  static String symbolFor(Stock s) => switch (s.market) {
    Market.kr => '${s.ticker}.${s.exchange == '코스닥' ? 'KQ' : 'KS'}',
    Market.us => s.ticker.replaceAll('.', '-'), // BRK.B → BRK-B
  };

  @override
  Future<List<PricePoint>> dailyCloses(
    Stock stock,
    DateTime from,
    DateTime to,
  ) async {
    final all = await _series(symbolFor(stock));
    return [
      for (final p in all)
        if (!p.date.isBefore(from) && !p.date.isAfter(to)) p,
    ];
  }

  @override
  Future<List<DateTime>> tradingDays(Market market) async => [
    for (final p in await _series(_calendarProxy[market]!)) p.date,
  ];

  /// 환율 데이터를 미리 받아 둔다. 실패해도 무시한다 (실제 조회 때 다시 시도).
  void prefetchFx() => _series(_fxSymbol).ignore();

  @override
  Future<double> usdKrw(DateTime date) async {
    final fx = await _series(_fxSymbol);
    final d = dateOnly(date);
    if (fx.isEmpty || d.isBefore(fx.first.date)) {
      throw MarketDataException(
        fx.isEmpty
            ? '환율 데이터를 불러오지 못했어요.'
            : '${fx.first.date.year}년 ${fx.first.date.month}월 이전은 환율 데이터가 없어요.',
        retryable: false,
      );
    }
    // 해당일 또는 직전 고시일.
    var lo = 0, hi = fx.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (fx[mid].date.isAfter(d)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return fx[lo - 1].close;
  }

  Future<List<PricePoint>> _series(String symbol) {
    final f = _cache[symbol] ??= _fetch(symbol);
    // 실패한 요청은 캐시하지 않는다 → 다시 시도하면 새로 받는다.
    f.catchError((_) {
      if (identical(_cache[symbol], f)) _cache.remove(symbol);
      return const <PricePoint>[];
    });
    return f;
  }

  Future<List<PricePoint>> _fetch(String symbol) async {
    final end = _now().millisecondsSinceEpoch ~/ 1000;
    final uri = Uri.https(
      'query1.finance.yahoo.com',
      // Uri.https가 경로를 인코딩하므로 직접 인코딩하지 않는다 (KRW=X 이중 인코딩 방지).
      '/v8/finance/chart/$symbol',
      {
        'period1': '0',
        'period2': '$end',
        'interval': '1d',
        'includeAdjustedClose': 'true',
      },
    );
    final String body;
    final sw = Stopwatch()..start();
    // ignore: avoid_print
    print('[timing] $symbol fetch start ${DateTime.now()}');
    try {
      body = await _get(uri);
      // ignore: avoid_print
      print('[timing] $symbol fetched ${body.length}B in ${sw.elapsedMilliseconds}ms');
    } on MarketDataException {
      rethrow;
    } catch (_) {
      throw const MarketDataException('시세를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.');
    }
    // 전체 기간 JSON은 수백 KB라 화면이 멈추지 않게 별도 isolate에서 해석한다.
    sw.reset();
    final r = await Isolate.run(() => parseChart(body, nowEpochSeconds: end));
    // ignore: avoid_print
    print('[timing] $symbol parsed in ${sw.elapsedMilliseconds}ms');
    return r;
  }

  /// 차트 응답 JSON → 일별 수정 종가 목록. (테스트용으로 공개)
  static List<PricePoint> parseChart(
    String body, {
    required int nowEpochSeconds,
  }) {
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(body) as Map<String, dynamic>;
    } on FormatException {
      throw const MarketDataException('시세 응답을 읽지 못했어요.');
    }
    final chart = json['chart'] as Map<String, dynamic>?;
    final results = chart?['result'] as List?;
    if (results == null || results.isEmpty) {
      throw const MarketDataException('이 종목의 시세를 찾지 못했어요.', retryable: false);
    }
    final r = results.first as Map<String, dynamic>;
    final meta = r['meta'] as Map<String, dynamic>;
    final ts = (r['timestamp'] as List?)?.cast<num>() ?? const [];
    final ind = r['indicators'] as Map<String, dynamic>;
    final adj =
        ((ind['adjclose'] as List?)?.firstOrNull as Map?)?['adjclose'] as List?;
    final close = ((ind['quote'] as List).first as Map)['close'] as List;
    final values = adj ?? close;

    final gmtoffset = (meta['gmtoffset'] as num?)?.toInt() ?? 0;
    final isCurrency = meta['instrumentType'] == 'CURRENCY';
    final regular = (meta['currentTradingPeriod'] as Map?)?['regular'] as Map?;
    final regularStart = (regular?['start'] as num?)?.toInt();
    final regularEnd = (regular?['end'] as num?)?.toInt();
    final today = _localDate(nowEpochSeconds, gmtoffset);

    final out = <PricePoint>[];
    for (var i = 0; i < ts.length && i < values.length; i++) {
      final v = values[i] as num?;
      if (v == null || v <= 0) continue;
      final t = ts[i].toInt();
      final date = _localDate(t, gmtoffset);

      // 아직 끝나지 않은 봉은 종가가 아니다.
      if (isCurrency) {
        if (!date.isBefore(today)) continue; // 환율은 하루가 끝나야 확정
      } else if (i == ts.length - 1 &&
          regularStart != null &&
          regularEnd != null &&
          t >= regularStart &&
          nowEpochSeconds < regularEnd) {
        continue; // 장중
      }
      // 같은 날짜가 두 번 오면 나중 값.
      if (out.isNotEmpty && out.last.date == date) out.removeLast();
      out.add(PricePoint(date, v.toDouble()));
    }
    return out;
  }

  /// 봉 시각 → 거래소 현지 날짜.
  ///
  /// [gmtoffset]은 '지금' 기준이라 서머타임 기간의 봉은 1시간 어긋난다.
  /// (예: 원/달러 봉은 런던 자정 = 여름엔 UTC 23시) 3시간을 더해 날짜가
  /// 전날로 밀리지 않게 한다. 봉은 현지 0~10시 사이에 찍혀서 다음 날로
  /// 넘어가지도 않는다.
  static DateTime _localDate(int epochSeconds, int gmtoffset) {
    final d = DateTime.fromMillisecondsSinceEpoch(
      (epochSeconds + gmtoffset + 3 * 3600) * 1000,
      isUtc: true,
    );
    return DateTime(d.year, d.month, d.day);
  }

  static Future<String> _defaultGet(Uri uri) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri);
      // 기본 Dart User-Agent는 거절되는 경우가 있어 일반 브라우저 값을 쓴다.
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0');
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404) {
        throw const MarketDataException('이 종목의 시세를 찾지 못했어요.', retryable: false);
      }
      if (res.statusCode != 200) {
        throw MarketDataException(
          '시세 서버 응답 오류 (${res.statusCode}). 잠시 후 다시 시도해 주세요.',
        );
      }
      return body;
    } finally {
      client.close();
    }
  }
}
