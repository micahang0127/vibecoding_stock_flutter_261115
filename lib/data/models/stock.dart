/// 시장 구분. 국내(원화 가격) / 미국(달러 가격).
enum Market {
  kr('국내', '₩'),
  us('미국', r'$');

  const Market(this.label, this.currencySymbol);
  final String label;
  final String currencySymbol;
}

/// 인기 종목 하위 탭 구분.
enum StockKind {
  etf('인기 ETF'),
  individual('인기 개별주');

  const StockKind(this.label);
  final String label;
}

/// 매수금액 입력 통화 (종목 통화와 무관하게 선택 가능).
enum InputCurrency { krw, usd }

/// 종목 마스터.
class Stock {
  const Stock({
    required this.ticker,
    required this.name,
    required this.market,
    required this.exchange,
    required this.kind,
    required this.description,
    required this.listedOn,
  });

  /// 국내는 6자리 종목코드, 미국은 티커.
  final String ticker;
  final String name;
  final Market market;

  /// 코스피 / 코스닥 / 나스닥 / NYSE 등.
  final String exchange;
  final StockKind kind;

  /// 한 줄 설명 (예: 나스닥100 · 나스닥 100 지수 추종).
  final String description;

  /// 상장일. 이 날 이전은 산 날로 고를 수 없다.
  final DateTime listedOn;

  /// 화면 제목·칩에 쓰는 이름. 미국은 티커, 국내는 종목명.
  String get displayName => market == Market.us ? ticker : name;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return name.toLowerCase().contains(q) || ticker.toLowerCase().contains(q);
  }

  @override
  bool operator ==(Object other) =>
      other is Stock && other.ticker == ticker && other.market == market;

  @override
  int get hashCode => Object.hash(ticker, market);
}
