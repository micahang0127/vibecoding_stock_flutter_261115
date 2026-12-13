import 'dart:convert';
import 'dart:io';

import '../models/stock.dart';
import 'market_data_repository.dart';
import 'series_cache.dart';

/// Supabase 접속 정보. 빌드할 때 `--dart-define`으로 넣는다.
class SupabaseConfig {
  const SupabaseConfig({required this.url, required this.anonKey});

  factory SupabaseConfig.fromEnvironment() => const SupabaseConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    anonKey: String.fromEnvironment('SUPABASE_ANON_KEY'),
  );

  /// 예: https://abcd.supabase.co
  final String url;

  /// 공개 키 (anon 키 또는 sb_publishable_ 키). 아래 함수 호출 권한만 있다.
  final String anonKey;

  bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;
}

/// 헤더를 붙여 GET 요청하고 (상태 코드, 본문)을 돌려주는 함수. 테스트에서 바꿔 끼운다.
typedef SupabaseGet = Future<({int status, String body})> Function(
  Uri uri,
  Map<String, String> headers,
);

/// 자체 백엔드(Supabase)에서 거래일·계산 결과·환율을 가져온다.
///
/// 수집은 `supabase/functions/collect-daily`가 맡는다. 앱은 공개 키로 다음 함수만 부른다.
/// (원본 시세 테이블은 앱이 읽을 수 없다)
/// - `trading_days(p_symbol)`: 거래일 목록 (가격 없음)
/// - `investment_window(p_symbol, p_buy, p_result)`: 산 날~확인할 날 계산 결과.
///   권리 변동(분할 등) 보정도 서버가 한다.
/// - `fx_series()`: 원/달러 환율
///
/// 시세 키: 국내 `KR:005930`, 미국 `US:BRK.B`.
class SupabaseMarketDataRepository implements MarketDataRepository {
  SupabaseMarketDataRepository({
    required this.config,
    SupabaseGet? httpGet,
    DateTime Function()? now,
    Future<Directory?> Function()? cacheDir,
  }) : _get = httpGet ?? _defaultGet,
       _cache = SeriesCache(now: now, cacheDir: cacheDir);

  final SupabaseConfig config;
  final SupabaseGet _get;
  final SeriesCache _cache;

  /// 계산 결과는 같은 조건이면 같으므로 잠시 메모리에 둔다 (기기 파일에는 저장하지 않는다).
  final _windows = <String, Future<PriceWindow>>{};
  static const _maxWindows = 64;

  static String symbolFor(Stock s) => switch (s.market) {
    Market.kr => 'KR:${s.ticker}',
    Market.us => 'US:${s.ticker}',
  };

  @override
  Future<List<DateTime>> tradingDays(Stock stock) async {
    final key = symbolFor(stock);
    final s = await _cache.get('days:$key', () async {
      final days = parseDays(await _rpc('trading_days', {'p_symbol': key}));
      if (days.isEmpty) {
        throw const MarketDataException('이 종목의 시세를 찾지 못했어요.', retryable: false);
      }
      return DatedSeries(days);
    });
    return s.dates;
  }

  @override
  Future<PriceWindow> priceWindow(Stock stock, DateTime buy, DateTime result) {
    final symbol = symbolFor(stock);
    final key = '$symbol|${toYmd(buy)}|${toYmd(result)}';
    final existing = _windows[key];
    if (existing != null) return existing;
    if (_windows.length >= _maxWindows) _windows.clear();
    final f = _rpc('investment_window', {
      'p_symbol': symbol,
      'p_buy': _isoDate(buy),
      'p_result': _isoDate(result),
    }).then(parseWindow);
    _windows[key] = f;
    // 실패한 요청은 남기지 않는다 → 다시 시도하면 새로 받는다.
    f.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_windows[key], f)) _windows.remove(key);
      },
    );
    return f;
  }

  @override
  void prefetchFx() => _fx().ignore();

  @override
  Future<double> usdKrw(DateTime date) async {
    final fx = await _fx();
    final d = DateTime(date.year, date.month, date.day);
    final days = fx.dates, values = fx.values!;
    if (days.isEmpty || d.isBefore(days.first)) {
      throw MarketDataException(
        days.isEmpty
            ? '환율 데이터를 불러오지 못했어요.'
            : '${days.first.year}년 ${days.first.month}월 이전은 환율 데이터가 없어요.',
        retryable: false,
      );
    }
    // 해당일 또는 직전 고시일.
    var lo = 0, hi = days.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (days[mid].isAfter(d)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return values[lo - 1];
  }

  Future<DatedSeries> _fx() => _cache.get(
    'FX:USDKRW',
    () async => parseFx(await _rpc('fx_series', const {})),
  );

  Future<String> _rpc(String fn, Map<String, String> params) async {
    if (!config.isConfigured) {
      throw const MarketDataException(
        '시세 서버 설정이 없어요. (SUPABASE_URL / SUPABASE_ANON_KEY)',
        retryable: false,
      );
    }
    final uri = Uri.parse(config.url).replace(
      path: '/rest/v1/rpc/$fn',
      queryParameters: params.isEmpty ? null : params,
    );
    final headers = {
      'apikey': config.anonKey,
      // 예전 방식 anon 키(JWT)는 Authorization에도 넣어야 한다.
      // 새 방식 sb_publishable_ 키는 apikey 헤더만 쓴다.
      if (!config.anonKey.startsWith('sb_'))
        'Authorization': 'Bearer ${config.anonKey}',
      'Accept': 'application/json',
    };

    final ({int status, String body}) res;
    try {
      res = await _get(uri, headers);
    } catch (_) {
      throw const MarketDataException('시세를 불러오지 못했어요. 인터넷 연결을 확인해 주세요.');
    }
    if (res.status == 401 || res.status == 403 || res.status == 404) {
      throw MarketDataException(
        '시세 서버 설정 오류예요. (${res.status})',
        retryable: false,
      );
    }
    if (res.status != 200) {
      throw MarketDataException(
        '시세 서버 응답 오류 (${res.status}). 잠시 후 다시 시도해 주세요.',
      );
    }
    return res.body;
  }

  static Map<String, dynamic>? _object(String body) {
    try {
      final j = jsonDecode(body);
      if (j == null) return null;
      return j as Map<String, dynamic>;
    } on Object {
      throw const MarketDataException('시세 응답을 읽지 못했어요.');
    }
  }

  /// `trading_days` 응답 `{"d":[yyyymmdd…]}` → 날짜 목록. (테스트용으로 공개)
  static List<DateTime> parseDays(String body) {
    final j = _object(body);
    final d = (j?['d'] as List? ?? const []).cast<int>();
    return [for (final v in d) fromYmd(v)];
  }

  /// `fx_series` 응답 `{"d":[yyyymmdd…],"c":[환율…]}` → 시리즈. (테스트용으로 공개)
  static DatedSeries parseFx(String body) {
    final j = _object(body);
    final d = (j?['d'] as List? ?? const []).cast<int>();
    final c = (j?['c'] as List? ?? const []).cast<num>();
    if (d.length != c.length) {
      throw const MarketDataException('환율 응답을 읽지 못했어요.');
    }
    return DatedSeries(
      [for (final v in d) fromYmd(v)],
      [for (final v in c) v.toDouble()],
    );
  }

  /// `investment_window` 응답 → 계산 결과. 서버가 null을 주면 계산할 수 없는 조건. (테스트용으로 공개)
  static PriceWindow parseWindow(String body) {
    final j = _object(body);
    if (j == null) {
      throw const MarketDataException('이 기간은 계산할 수 없어요.', retryable: false);
    }
    try {
      final d = (j['d'] as List).cast<int>();
      final g = (j['g'] as List).cast<num>();
      if (d.isEmpty || d.length != g.length) throw const FormatException();
      return PriceWindow(
        buyDate: fromYmd(j['bd'] as int),
        resultDate: fromYmd(j['rd'] as int),
        buyPrice: (j['bp'] as num).toDouble(),
        resultPrice: (j['rp'] as num).toDouble(),
        points: [
          for (var i = 0; i < d.length; i++)
            GrowthPoint(fromYmd(d[i]), g[i].toDouble()),
        ],
        high: GrowthPoint(fromYmd(j['hd'] as int), (j['hg'] as num).toDouble()),
        low: GrowthPoint(fromYmd(j['ld'] as int), (j['lg'] as num).toDouble()),
      );
    } on Object {
      throw const MarketDataException('시세 응답을 읽지 못했어요.');
    }
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Future<({int status, String body})> _defaultGet(
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri);
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 20));
      final body = await res.transform(utf8.decoder).join();
      return (status: res.statusCode, body: body);
    } finally {
      client.close();
    }
  }
}
