import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../data/models/stock.dart';
import '../../data/repositories/market_data_repository.dart';
import '../../data/repositories/stock_repository.dart';
import '../../domain/calculator.dart';
import '../../domain/trading_calendar.dart';

/// 계산에 쓰이는 입력 상태.
///
/// 종목 목록 탭·검색어 같은 화면 전용 상태는 [StockBrowserState]로 분리해,
/// 검색어를 입력해도 계산이 다시 돌지 않게 한다.
class CalculatorState {
  const CalculatorState({
    required this.stock,
    required this.amount,
    required this.currency,
    required this.buyDate,
    required this.resultDate,
  });

  /// 선택한 종목.
  final Stock stock;

  /// 매수 금액. 0이면 미입력.
  final double amount;
  final InputCurrency currency;

  /// 사용자가 고른 산 날 (휴장일 보정 전).
  final DateTime buyDate;

  /// 사용자가 고른 확인할 날. null이면 최근 거래일.
  final DateTime? resultDate;

  CalculatorState copyWith({
    Stock? stock,
    double? amount,
    InputCurrency? currency,
    DateTime? buyDate,
    DateTime? Function()? resultDate,
  }) => CalculatorState(
    stock: stock ?? this.stock,
    amount: amount ?? this.amount,
    currency: currency ?? this.currency,
    buyDate: buyDate ?? this.buyDate,
    resultDate: resultDate != null ? resultDate() : this.resultDate,
  );

  @override
  bool operator ==(Object other) =>
      other is CalculatorState &&
      other.stock == stock &&
      other.amount == amount &&
      other.currency == currency &&
      other.buyDate == buyDate &&
      other.resultDate == resultDate;

  @override
  int get hashCode => Object.hash(stock, amount, currency, buyDate, resultDate);
}

class CalculatorController extends Notifier<CalculatorState> {
  @override
  CalculatorState build() {
    final stock = ref.read(stockRepositoryProvider).defaultStock;
    return CalculatorState(
      stock: stock,
      amount: 10000000,
      currency: InputCurrency.krw,
      buyDate: DateTime(2020, 1, 2),
      resultDate: null,
    );
  }

  Analytics get _analytics => ref.read(analyticsProvider);

  void selectStock(Stock s) {
    _analytics.log(AnalyticsEvent.stockSelected, {'ticker': s.ticker});
    final listed = dateOnly(s.listedOn);
    state = state.copyWith(
      stock: s,
      // 상장 전 날짜는 고를 수 없다 → 상장일로 당긴다.
      buyDate: state.buyDate.isBefore(listed) ? listed : null,
    );
  }

  void setAmount(double v) => state = state.copyWith(amount: v);

  void logAmount() => _analytics.log(AnalyticsEvent.amountSet, {
    'currency': state.currency.name,
  });

  /// 통화를 바꾸면 같은 금액이 되도록 산 날 환율 [fx]로 환산한다.
  void setCurrency(InputCurrency c, {double? fx}) {
    if (c == state.currency) return;
    var amount = state.amount;
    if (fx != null && fx > 0) {
      amount = c == InputCurrency.usd
          ? (amount / fx * 100).round() / 100
          : (amount * fx).roundToDouble();
    }
    state = state.copyWith(currency: c, amount: amount);
    logAmount();
  }

  void setBuyDate(DateTime d) {
    _analytics.log(AnalyticsEvent.buyDateSet);
    state = state.copyWith(buyDate: dateOnly(d));
  }

  void setResultDate(DateTime d, {bool preset = false}) {
    _analytics.log(AnalyticsEvent.resultDateSet, {
      'type': preset ? 'preset' : 'custom',
    });
    state = state.copyWith(resultDate: () => dateOnly(d));
  }
}

final calculatorProvider =
    NotifierProvider<CalculatorController, CalculatorState>(
      CalculatorController.new,
    );

/// 종목 목록 화면 상태: 국내/미국 · 인기 ETF/개별주 탭 · 검색어.
/// 계산과 무관하므로 [calculatorProvider]와 분리한다.
class StockBrowserState {
  const StockBrowserState({
    required this.market,
    required this.kind,
    this.query = '',
  });

  final Market market;
  final StockKind kind;
  final String query;

  bool get searching => query.trim().isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is StockBrowserState &&
      other.market == market &&
      other.kind == kind &&
      other.query == query;

  @override
  int get hashCode => Object.hash(market, kind, query);
}

class StockBrowserController extends Notifier<StockBrowserState> {
  @override
  StockBrowserState build() {
    final stock = ref.read(calculatorProvider).stock;
    return StockBrowserState(market: stock.market, kind: stock.kind);
  }

  void selectMarket(Market m) => state = StockBrowserState(
    market: m,
    kind: state.kind,
    query: state.query,
  );

  void selectKind(StockKind k) => state = StockBrowserState(
    market: state.market,
    kind: k,
    query: state.query,
  );

  void setQuery(String q) => state = StockBrowserState(
    market: state.market,
    kind: state.kind,
    query: q,
  );

  /// 종목을 고르면 계산 입력을 바꾸고, 목록은 그 종목의 탭으로 맞추고 검색을 닫는다.
  void pick(Stock s) {
    ref.read(calculatorProvider.notifier).selectStock(s);
    state = StockBrowserState(market: s.market, kind: s.kind);
  }
}

final stockBrowserProvider =
    NotifierProvider<StockBrowserController, StockBrowserState>(
      StockBrowserController.new,
    );

/// 종목별 시세가 있는 기간과 거래일 달력. (가격은 들어 있지 않다)
class StockWindow {
  const StockWindow(this.calendar);
  final TradingCalendar calendar;

  DateTime get firstDay => calendar.firstDay;
  DateTime get latestDay => calendar.latestDay;
}

/// 네트워크 같은 일시적 오류만 자동으로 다시 시도한다 (최대 3번, 1·2·4초 뒤).
/// 입력 오류나 데이터가 없는 경우는 다시 해도 같으므로 바로 보여 준다.
Duration? _retryPolicy(int retryCount, Object error) {
  if (error is CalculationError) return null;
  if (error is MarketDataException && !error.retryable) return null;
  if (retryCount >= 3) return null;
  return Duration(seconds: 1 << retryCount);
}

/// 화면에 보여 줄 오류 문구.
String errorMessage(Object e) => switch (e) {
  CalculationError(:final message) => message,
  MarketDataException(:final message) => message,
  _ => '계산하지 못했어요. 잠시 후 다시 시도해 주세요.',
};

/// 다시 시도 버튼을 보여 줄 오류인지.
bool isRetryable(Object e) =>
    !(e is CalculationError || (e is MarketDataException && !e.retryable));

/// 선택한 종목만. 금액·날짜가 바뀌어도 이 값을 보는 쪽은 다시 그려지지 않는다.
final selectedStockProvider = Provider<Stock>(
  (ref) => ref.watch(calculatorProvider.select((s) => s.stock)),
);

final stockWindowProvider = FutureProvider.family<StockWindow, Stock>(
  retry: _retryPolicy,
  (ref, stock) async {
    final repo = ref.watch(marketDataRepositoryProvider);
    // 종목 시세를 받는 동안 환율도 같이 받아 둔다.
    repo.prefetchFx();
    final days = await repo.tradingDays(stock);
    if (days.isEmpty) {
      throw const CalculationError('이 종목은 시세 데이터가 없어요.');
    }
    return StockWindow(TradingCalendar(days));
  },
);

/// 서버 계산 결과를 받을 조건. 금액·통화는 들어 있지 않아서,
/// 금액을 바꿔도 서버를 다시 부르지 않는다.
typedef PriceWindowKey = ({Stock stock, DateTime buy, DateTime result});

/// 산 날~확인할 날 계산 결과 (서버).
final priceWindowProvider = FutureProvider.family<PriceWindow, PriceWindowKey>(
  retry: _retryPolicy,
  (ref, k) => ref
      .watch(marketDataRepositoryProvider)
      .priceWindow(k.stock, k.buy, k.result),
);

/// 선택한 종목의 시세 기간. 받는 중이면 null.
/// 다시 받는 동안에도 이전 값을 유지해 화면이 깜빡이지 않는다.
final currentStockWindowProvider = Provider<StockWindow?>((ref) {
  final stock = ref.watch(selectedStockProvider);
  return ref.watch(stockWindowProvider(stock).select((a) => a.value));
});

/// 날짜 범위 안으로 [d]를 맞춘다.
DateTime clampDate(DateTime d, DateTime min, DateTime max) =>
    d.isBefore(min) ? min : (d.isAfter(max) ? max : d);

/// 날짜 칸 하나에 그릴 값: 고른 날과 휴장일 보정 후 실제 거래일.
typedef DateSelection = ({DateTime selected, DateTime? actual});

/// 산 날 칸. 시세 기간 밖이면 안으로 당긴다. 시세를 받기 전이면 null.
final buyDateSelectionProvider = Provider<DateSelection?>((ref) {
  final window = ref.watch(currentStockWindowProvider);
  if (window == null) return null;
  final buyDate = ref.watch(calculatorProvider.select((s) => s.buyDate));
  final selected = clampDate(
    buyDate,
    window.firstDay,
    window.latestDay.subtract(const Duration(days: 1)),
  );
  return (selected: selected, actual: window.calendar.resolveBuyDate(selected));
});

/// 확인할 날 칸. 고르지 않았으면 최근 거래일. 시세를 받기 전이면 null.
final resultDateSelectionProvider = Provider<DateSelection?>((ref) {
  final window = ref.watch(currentStockWindowProvider);
  if (window == null) return null;
  final resultDate = ref.watch(calculatorProvider.select((s) => s.resultDate));
  final selected = resultDate ?? window.latestDay;
  return (
    selected: selected,
    actual: window.calendar.resolveResultDate(selected),
  );
});

/// 계산할 수 없는 입력일 때 화면에 보여 줄 문구.
class CalculationError implements Exception {
  const CalculationError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 화면에 그릴 계산 결과 묶음.
class CalculationView {
  const CalculationView({
    required this.stock,
    required this.amount,
    required this.currency,
    required this.buyDate,
    required this.resultDate,
    required this.buyPrice,
    required this.resultPrice,
    required this.buyFx,
    required this.resultFx,
    required this.result,
    required this.series,
    required this.high,
    required this.low,
  });

  final Stock stock;
  final double amount;
  final InputCurrency currency;

  /// 실제 계산에 쓴 거래일 (휴장일 보정 후).
  final DateTime buyDate;
  final DateTime resultDate;

  /// 종목 통화 기준 종가.
  final double buyPrice;
  final double resultPrice;

  /// 원/달러.
  final double buyFx;
  final double resultFx;

  final CalcResult result;

  /// 평가 금액 흐름 (종목 통화). 점이 많으면 서버가 줄여서 준다.
  final List<ValuePoint> series;
  final ValuePoint high;
  final ValuePoint low;

  bool get isUs => stock.market == Market.us;

  /// 원금 (종목 통화). 차트 점선.
  double get costInStockCurrency => isUs ? result.costUsd : result.costKrw;
}

final calculationProvider = FutureProvider<CalculationView>(
  retry: _retryPolicy,
  (ref) async {
    final s = ref.watch(calculatorProvider);
    final window = await ref.watch(stockWindowProvider(s.stock).future);
    final repo = ref.watch(marketDataRepositoryProvider);
    final cal = window.calendar;

    if (s.amount <= 0) {
      throw const CalculationError('매수 금액을 입력해 주세요.');
    }
    final buy = cal.resolveBuyDate(s.buyDate);
    final result = cal.resolveResultDate(s.resultDate ?? cal.latestDay);
    if (buy == null || buy == cal.latestDay) {
      throw const CalculationError('산 날은 최근 거래일보다 앞이어야 해요.');
    }
    if (result == null || !result.isAfter(buy)) {
      throw const CalculationError('확인할 날은 산 날보다 뒤여야 해요.');
    }

    final w = await ref.watch(
      priceWindowProvider((stock: s.stock, buy: buy, result: result)).future,
    );
    final buyPrice = w.buyPrice;
    final resultPrice = w.resultPrice;
    // 국내 종목을 원화로 사면 환율이 결과에 쓰이지 않는다.
    // 환율 데이터가 없는 옛날 날짜도 계산할 수 있게 그때는 없어도 넘어간다.
    final needsFx =
        s.stock.market == Market.us || s.currency == InputCurrency.usd;
    Future<double> fxOn(DateTime d) async {
      try {
        return await repo.usdKrw(d);
      } on MarketDataException catch (e) {
        if (needsFx || e.retryable) rethrow;
        return 1; // 화면에 표시되지 않는 자리채움 값
      }
    }

    final buyFx = await fxOn(buy);
    final resultFx = await fxOn(result);

    final r = calculate(
      CalcInput(
        market: s.stock.market,
        amount: s.amount,
        inputCurrency: s.currency,
        buyPrice: buyPrice,
        resultPrice: resultPrice,
        buyFx: buyFx,
        resultFx: resultFx,
      ),
    );
    // 서버는 산 날 대비 배율만 준다 → 보유 주식 수 × 산 날 가격 × 배율 = 그날 평가 금액.
    final costInStock = r.quantity * buyPrice;
    ValuePoint toValue(GrowthPoint p) =>
        ValuePoint(p.date, costInStock * p.growth);
    final series = [for (final p in w.points) toValue(p)];

    ref.read(analyticsProvider).log(AnalyticsEvent.resultViewed, {
      'ticker': s.stock.ticker,
    });

    return CalculationView(
      stock: s.stock,
      amount: s.amount,
      currency: s.currency,
      buyDate: w.buyDate,
      resultDate: w.resultDate,
      buyPrice: buyPrice,
      resultPrice: resultPrice,
      buyFx: buyFx,
      resultFx: resultFx,
      result: r,
      series: series,
      high: toValue(w.high),
      low: toValue(w.low),
    );
  },
);

/// 매수 금액 아래 환산 안내용: 산 날(보정 후)의 환율.
final buyFxProvider = FutureProvider<({DateTime date, double fx})?>(
  retry: _retryPolicy,
  (ref) async {
    // 금액·통화·확인할 날이 바뀌어도 환율을 다시 조회하지 않도록 필요한 값만 본다.
    final stock = ref.watch(selectedStockProvider);
    final buyDate = ref.watch(calculatorProvider.select((s) => s.buyDate));
    final window = await ref.watch(stockWindowProvider(stock).future);
    final buy = window.calendar.resolveBuyDate(buyDate);
    if (buy == null) return null;
    try {
      final fx = await ref.watch(marketDataRepositoryProvider).usdKrw(buy);
      return (date: buy, fx: fx);
    } on MarketDataException {
      return null; // 환산 안내만 숨긴다.
    }
  },
);

/// 화면이 그릴 계산 상태. view와 error가 모두 null이면 처음 계산 중이다.
typedef CalculationSnapshot = ({CalculationView? view, Object? error});

CalculationSnapshot _snapshot(AsyncValue<CalculationView> a) => a.when(
  // 입력이 바뀌어 다시 계산하는 동안에는 이전 결과를 그대로 둔다.
  skipLoadingOnReload: true,
  data: (v) => (view: v, error: null),
  loading: () => (view: null, error: null),
  error: (e, _) => (view: null, error: e),
);

/// [calculationProvider]를 화면용으로 줄인 값.
///
/// 로딩 ↔ 완료 전환만 있고 결과가 같으면 알리지 않으므로,
/// 다시 계산할 때 결과 위젯이 두 번(로딩·완료) 다시 그려지지 않는다.
final calculationSnapshotProvider = calculationProvider.select(_snapshot);

/// 매수 금액 아래 환산 안내에 쓰는 환율 값만. 다시 조회하는 동안에는 이전 값을 유지한다.
final buyFxValueProvider = buyFxProvider.select((a) => a.value);
