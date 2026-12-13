import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics.dart';
import '../../data/models/stock.dart';
import '../../data/repositories/market_data_repository.dart';
import '../../data/repositories/stock_repository.dart';
import '../../data/repositories/yahoo_market_data_repository.dart';
import '../../domain/calculator.dart';
import '../../domain/trading_calendar.dart';

/// 화면 입력 상태.
class CalculatorState {
  const CalculatorState({
    required this.stock,
    required this.market,
    required this.kind,
    required this.query,
    required this.amount,
    required this.currency,
    required this.buyDate,
    required this.resultDate,
  });

  /// 선택한 종목.
  final Stock stock;

  /// 종목 목록 탭 (국내/미국 · 인기 ETF/인기 개별주).
  final Market market;
  final StockKind kind;
  final String query;

  /// 매수 금액. 0이면 미입력.
  final double amount;
  final InputCurrency currency;

  /// 사용자가 고른 산 날 (휴장일 보정 전).
  final DateTime buyDate;

  /// 사용자가 고른 확인할 날. null이면 최근 거래일.
  final DateTime? resultDate;

  CalculatorState copyWith({
    Stock? stock,
    Market? market,
    StockKind? kind,
    String? query,
    double? amount,
    InputCurrency? currency,
    DateTime? buyDate,
    DateTime? Function()? resultDate,
  }) => CalculatorState(
    stock: stock ?? this.stock,
    market: market ?? this.market,
    kind: kind ?? this.kind,
    query: query ?? this.query,
    amount: amount ?? this.amount,
    currency: currency ?? this.currency,
    buyDate: buyDate ?? this.buyDate,
    resultDate: resultDate != null ? resultDate() : this.resultDate,
  );
}

class CalculatorController extends Notifier<CalculatorState> {
  @override
  CalculatorState build() {
    final stock = ref.read(stockRepositoryProvider).defaultStock;
    return CalculatorState(
      stock: stock,
      market: stock.market,
      kind: stock.kind,
      query: '',
      amount: 10000000,
      currency: InputCurrency.krw,
      buyDate: DateTime(2020, 1, 2),
      resultDate: null,
    );
  }

  Analytics get _analytics => ref.read(analyticsProvider);

  void selectMarket(Market m) => state = state.copyWith(market: m);
  void selectKind(StockKind k) => state = state.copyWith(kind: k);
  void setQuery(String q) => state = state.copyWith(query: q);

  void selectStock(Stock s) {
    _analytics.log(AnalyticsEvent.stockSelected, {'ticker': s.ticker});
    final listed = dateOnly(s.listedOn);
    state = state.copyWith(
      stock: s,
      market: s.market,
      kind: s.kind,
      query: '',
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

/// 종목별 시세가 있는 기간과 거래일 달력.
class StockWindow {
  const StockWindow(this.calendar, this.closes);
  final TradingCalendar calendar;
  final List<PricePoint> closes;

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

final stockWindowProvider = FutureProvider.family<StockWindow, Stock>(
  retry: _retryPolicy,
  (ref, stock) async {
    final repo = ref.watch(marketDataRepositoryProvider);
    // 종목 시세를 받는 동안 환율도 같이 받아 둔다.
    if (repo is YahooMarketDataRepository) repo.prefetchFx();
    final closes = await repo.dailyCloses(
      stock,
      DateTime(1900),
      DateTime(2100),
    );
    if (closes.isEmpty) {
      throw const CalculationError('이 종목은 시세 데이터가 없어요.');
    }
    return StockWindow(TradingCalendar(closes.map((p) => p.date)), closes);
  },
);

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

  /// 평가 금액 흐름 (종목 통화).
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

    final closes = window.closes
        .where((p) => !p.date.isBefore(buy) && !p.date.isAfter(result))
        .toList();
    final buyPrice = closes.first.close;
    final resultPrice = closes.last.close;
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
    final series = valueSeries(r.quantity, [
      for (final p in closes) (date: p.date, close: p.close),
    ]);
    final range = valueRange(series)!;

    ref.read(analyticsProvider).log(AnalyticsEvent.resultViewed, {
      'ticker': s.stock.ticker,
    });

    return CalculationView(
      stock: s.stock,
      amount: s.amount,
      currency: s.currency,
      buyDate: buy,
      resultDate: result,
      buyPrice: buyPrice,
      resultPrice: resultPrice,
      buyFx: buyFx,
      resultFx: resultFx,
      result: r,
      series: series,
      high: range.high,
      low: range.low,
    );
  },
);

/// 매수 금액 아래 환산 안내용: 산 날(보정 후)의 환율.
final buyFxProvider = FutureProvider<({DateTime date, double fx})?>(
  retry: _retryPolicy,
  (ref) async {
    final s = ref.watch(calculatorProvider);
    final window = await ref.watch(stockWindowProvider(s.stock).future);
    final buy = window.calendar.resolveBuyDate(s.buyDate);
    if (buy == null) return null;
    try {
      final fx = await ref.watch(marketDataRepositoryProvider).usdKrw(buy);
      return (date: buy, fx: fx);
    } on MarketDataException {
      return null; // 환산 안내만 숨긴다.
    }
  },
);
