import 'dart:math' as math;

import '../../domain/trading_calendar.dart';
import '../models/stock.dart';
import 'market_data_repository.dart';

/// ⚠️ 샘플 데이터. 실제 시세가 아니다.
///
/// 네트워크 없이 테스트·오프라인 개발할 때 쓰는 가짜 저장소.
/// 종목별로 시드를 고정한 랜덤워크라 같은 종목·같은 날짜는 항상 같은 값이 나온다.
class SampleMarketDataRepository implements MarketDataRepository {
  SampleMarketDataRepository({DateTime? today})
    : _latest = _latestWeekdayBefore(dateOnly(today ?? DateTime.now()));

  /// 데이터 시작일. 이보다 먼저 상장한 종목도 이 날부터 시세가 있다.
  static final dataStart = DateTime(2000, 1, 3);

  final DateTime _latest;
  List<DateTime>? _days;
  List<double>? _fx;
  final _closes = <Stock, List<PricePoint>>{};

  /// 테스트용: 종목의 샘플 종가 전체.
  List<PricePoint> closesFor(Stock stock) => _closesOf(stock);

  DateTime get latestDay => _latest;

  List<DateTime> get _allDays => _days ??= [
    for (
      var d = dataStart;
      !d.isAfter(_latest);
      d = DateTime(d.year, d.month, d.day + 1)
    )
      if (d.weekday <= DateTime.friday) d,
  ];

  @override
  Future<List<DateTime>> tradingDays(Stock stock) async => [
    for (final p in _closesOf(stock)) p.date,
  ];

  @override
  void prefetchFx() {}

  @override
  Future<PriceWindow> priceWindow(
    Stock stock,
    DateTime buy,
    DateTime result,
  ) async {
    final w = buildPriceWindow(_closesOf(stock), buy, result);
    if (w == null) {
      throw const MarketDataException('이 기간은 계산할 수 없어요.', retryable: false);
    }
    return w;
  }

  List<PricePoint> _closesOf(Stock stock) =>
      _closes[stock] ??= _generateCloses(stock);

  @override
  Future<double> usdKrw(DateTime date) async {
    final days = _allDays;
    final fx = _fx ??= _generateFx(days.length);
    // 해당일 또는 직전 고시일 값.
    final d = dateOnly(date);
    var lo = 0, hi = days.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (days[mid].isAfter(d)) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return fx[lo == 0 ? 0 : lo - 1];
  }

  List<PricePoint> _generateCloses(Stock stock) {
    final start = stock.listedOn.isAfter(dataStart)
        ? stock.listedOn
        : dataStart;
    final days = _allDays.where((d) => !d.isBefore(start)).toList();
    if (days.isEmpty) return const [];

    final p = _paramsFor(stock);
    final rnd = math.Random(
      _stableHash('${stock.market.name}:${stock.ticker}'),
    );
    const dt = 1 / 252;
    final drift = (p.mu - p.sigma * p.sigma / 2) * dt;
    final vol = p.sigma * math.sqrt(dt);

    final raw = List<double>.filled(days.length, 1);
    for (var i = 1; i < days.length; i++) {
      raw[i] = raw[i - 1] * math.exp(drift + vol * _gaussian(rnd));
    }
    // 마지막 종가가 대략 현재가가 되도록 맞춘다.
    final scale = p.lastPrice / raw.last;
    final krw = stock.market == Market.kr;
    return [
      for (var i = 0; i < days.length; i++)
        PricePoint(
          days[i],
          krw
              ? (raw[i] * scale).roundToDouble().clamp(1, double.infinity)
              : double.parse((raw[i] * scale).toStringAsFixed(2))
                    .clamp(0.01, double.infinity),
        ),
    ];
  }

  /// 원/달러: 1,200원 근처로 돌아오려는 성질이 있는 랜덤워크.
  List<double> _generateFx(int n) {
    final rnd = math.Random(_stableHash('USDKRW'));
    final out = List<double>.filled(n, 0);
    var x = math.log(1130.0);
    final mean = math.log(1200.0);
    for (var i = 0; i < n; i++) {
      x += 0.004 * (mean - x) + 0.0045 * _gaussian(rnd);
      final v = math.exp(x).clamp(1050.0, 1450.0);
      x = math.log(v);
      out[i] = double.parse(v.toStringAsFixed(2));
    }
    return out;
  }
}

class _Params {
  const _Params(this.lastPrice, this.mu, this.sigma);
  final double lastPrice;
  final double mu;
  final double sigma;
}

/// 종목별 대략적인 최근가·연 기대수익·연 변동성 (샘플용 근사치).
const _known = <String, _Params>{
  'QQQ': _Params(640, 0.10, 0.24),
  'QLD': _Params(140, 0.18, 0.45),
  'TQQQ': _Params(110, 0.25, 0.65),
  'SOXL': _Params(45, 0.20, 0.85),
  'SPY': _Params(690, 0.08, 0.18),
  'VOO': _Params(630, 0.11, 0.17),
  'VTI': _Params(340, 0.08, 0.18),
  'DIA': _Params(480, 0.07, 0.17),
  'IWM': _Params(250, 0.06, 0.24),
  'SCHD': _Params(28, 0.09, 0.15),
  'JEPI': _Params(57, 0.05, 0.12),
  'SOXX': _Params(300, 0.13, 0.32),
  'SMH': _Params(350, 0.13, 0.32),
  'TLT': _Params(88, 0.01, 0.15),
  'ARKK': _Params(75, 0.05, 0.45),
  'AAPL': _Params(280, 0.22, 0.32),
  'MSFT': _Params(480, 0.12, 0.27),
  'NVDA': _Params(180, 0.30, 0.50),
  'AMZN': _Params(230, 0.18, 0.40),
  'GOOGL': _Params(310, 0.18, 0.30),
  'META': _Params(650, 0.20, 0.40),
  'TSLA': _Params(430, 0.35, 0.60),
  'AVGO': _Params(380, 0.28, 0.35),
  'PLTR': _Params(180, 0.50, 0.65),
  'NFLX': _Params(95, 0.25, 0.45),
  'COST': _Params(900, 0.14, 0.22),
  '069500': _Params(55000, 0.06, 0.20),
  '102110': _Params(55000, 0.06, 0.20),
  '122630': _Params(35000, 0.08, 0.40),
  '252670': _Params(800, -0.20, 0.40),
  '229200': _Params(14000, 0.02, 0.28),
  '233740': _Params(9000, 0.00, 0.55),
  '360750': _Params(24000, 0.14, 0.18),
  '379800': _Params(21000, 0.14, 0.18),
  '133690': _Params(150000, 0.16, 0.24),
  '005930': _Params(100000, 0.12, 0.30),
  '000660': _Params(550000, 0.18, 0.40),
  '005380': _Params(280000, 0.08, 0.32),
};

_Params _paramsFor(Stock s) {
  final known = _known[s.ticker];
  if (known != null) return known;
  // 나머지는 티커로 정해지는 값 (항상 같음).
  final h = _stableHash(s.ticker);
  final mu = 0.03 + (h % 1000) / 1000 * 0.15; // 3% ~ 18%
  final sigma = 0.22 + (h ~/ 1000 % 1000) / 1000 * 0.2; // 22% ~ 42%
  final last = s.market == Market.kr
      ? 20000.0 + (h % 200) * 1000
      : 50.0 + (h % 400);
  return _Params(last, mu, sigma);
}

/// FNV-1a 32bit. String.hashCode는 실행마다 같다는 보장이 없어서 직접 계산한다.
int _stableHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// Box-Muller 표준정규분포.
double _gaussian(math.Random r) {
  final u1 = 1 - r.nextDouble();
  final u2 = r.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

/// 종가 목록으로 서버 `investment_window`와 같은 규칙의 결과를 만든다.
///
/// 산 날은 그날 또는 다음 거래일, 확인할 날은 그날 또는 직전 거래일.
/// 점이 [maxPoints]개보다 많으면 구간마다 첫 점과 마지막 점만 남긴다.
/// 최고·최저는 줄이기 전 전체 기준 (같으면 이른 날). 계산할 수 없으면 null.
PriceWindow? buildPriceWindow(
  List<PricePoint> closes,
  DateTime buy,
  DateTime result, {
  int maxPoints = 300,
}) {
  final b = dateOnly(buy), r = dateOnly(result);
  final win = [
    for (final p in closes)
      if (!p.date.isBefore(b) && !p.date.isAfter(r)) p,
  ];
  if (win.length < 2) return null;
  final base = win.first.close;
  final all = [for (final p in win) GrowthPoint(p.date, p.close / base)];
  final n = all.length;
  final pts = [
    for (var i = 0; i < n; i++)
      if (n <= maxPoints ||
          i == 0 ||
          i == n - 1 ||
          (i * maxPoints / n).floor() != ((i - 1) * maxPoints / n).floor())
        all[i],
  ];
  var high = all.first, low = all.first;
  for (final p in all) {
    if (p.growth > high.growth) high = p;
    if (p.growth < low.growth) low = p;
  }
  return PriceWindow(
    buyDate: win.first.date,
    resultDate: win.last.date,
    buyPrice: base,
    resultPrice: win.last.close,
    points: pts,
    high: high,
    low: low,
  );
}

/// 오늘보다 이전의 가장 최근 평일 (종가는 하루 한 번 배치로 들어온다고 가정).
DateTime _latestWeekdayBefore(DateTime today) {
  var d = DateTime(today.year, today.month, today.day - 1);
  while (d.weekday > DateTime.friday) {
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return d;
}
