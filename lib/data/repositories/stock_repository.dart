import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/feature_flags.dart';
import '../models/stock.dart';

/// 종목 마스터 저장소.
///
/// MVP는 국내·미국 인기 ETF / 인기 개별주를 앱에 내장한다. (출시 직전 재선정)
/// 전 종목으로 확장할 때 백엔드 조회로 교체한다.
abstract interface class StockRepository {
  /// 앱에서 고를 수 있는 시장 (화면 순서).
  List<Market> get markets;

  List<Stock> popular(Market market, StockKind kind);
  List<Stock> search(String query);
  Stock get defaultStock;
}

class BundledStockRepository implements StockRepository {
  /// [markets]에 없는 시장의 종목은 목록·검색에 나오지 않는다.
  const BundledStockRepository({this.markets = Market.values});

  @override
  final List<Market> markets;

  Iterable<Stock> get _enabled => _all.where((s) => markets.contains(s.market));

  @override
  List<Stock> popular(Market market, StockKind kind) =>
      _enabled.where((s) => s.market == market && s.kind == kind).toList();

  @override
  List<Stock> search(String query) => query.trim().isEmpty
      ? const []
      : _enabled.where((s) => s.matches(query)).toList();

  @override
  /// KODEX 200. 미국 시세 공급자를 정하기 전이라 국내 종목으로 시작한다.
  Stock get defaultStock => _all.firstWhere((s) => s.ticker == '069500');
}

final stockRepositoryProvider = Provider<StockRepository>(
  (ref) => const BundledStockRepository(
    markets: FeatureFlags.usMarketEnabled ? Market.values : [Market.kr],
  ),
);

Stock _krEtf(String code, String name, String desc, DateTime listed) => Stock(
  ticker: code,
  name: name,
  market: Market.kr,
  exchange: '코스피',
  kind: StockKind.etf,
  description: desc,
  listedOn: listed,
);

Stock _kr(
  String code,
  String name,
  String desc,
  DateTime listed, [
  String exchange = '코스피',
]) => Stock(
  ticker: code,
  name: name,
  market: Market.kr,
  exchange: exchange,
  kind: StockKind.individual,
  description: desc,
  listedOn: listed,
);

Stock _usEtf(
  String ticker,
  String name,
  String desc,
  DateTime listed, [
  String exchange = 'NYSE Arca',
]) => Stock(
  ticker: ticker,
  name: name,
  market: Market.us,
  exchange: exchange,
  kind: StockKind.etf,
  description: desc,
  listedOn: listed,
);

Stock _us(
  String ticker,
  String name,
  String desc,
  DateTime listed, [
  String exchange = 'NYSE',
]) => Stock(
  ticker: ticker,
  name: name,
  market: Market.us,
  exchange: exchange,
  kind: StockKind.individual,
  description: desc,
  listedOn: listed,
);

DateTime _d(int y, int m, int d) => DateTime(y, m, d);

final List<Stock> _all = [
  // ── 미국 인기 ETF (디자인 순서)
  _usEtf('QQQ', '인베스코 QQQ', '나스닥100 · 나스닥 100 지수 추종', _d(1999, 3, 10), '나스닥'),
  _usEtf('QLD', '프로셰어즈 울트라 QQQ', '나스닥100 2배 · 나스닥 100 일간 2배', _d(2006, 6, 21)),
  _usEtf(
    'TQQQ',
    '프로셰어즈 울트라프로 QQQ',
    '나스닥100 3배 · 나스닥 100 일간 3배',
    _d(2010, 2, 11),
    '나스닥',
  ),
  _usEtf('SOXL', '디렉시온 반도체 3배', '반도체 3배 · 필라델피아 반도체 일간 3배', _d(2010, 3, 11)),
  _usEtf('SPY', 'SPDR S&P 500', 'S&P 500 · 미국 대형주 500 지수 추종', _d(1993, 1, 29)),
  _usEtf('VOO', '뱅가드 S&P 500', 'S&P 500 · 미국 대형주 500 지수 추종', _d(2010, 9, 9)),
  _usEtf('VTI', '뱅가드 토탈 스톡마켓', '미국 전체 · 미국 주식시장 전체 추종', _d(2001, 5, 31)),
  _usEtf('DIA', 'SPDR 다우존스', '다우30 · 다우존스 산업평균 추종', _d(1998, 1, 20)),
  _usEtf('IWM', '아이셰어즈 러셀 2000', '러셀2000 · 미국 소형주 2000 추종', _d(2000, 5, 26)),
  _usEtf('SCHD', '슈왑 미국 배당', '배당 · 다우존스 미국 배당 100 추종', _d(2011, 10, 20)),
  _usEtf('JEPI', 'JP모건 프리미엄 인컴', '커버드콜 · S&P 500 기반 월배당', _d(2020, 5, 21)),
  _usEtf('SOXX', '아이셰어즈 반도체', '반도체 · ICE 반도체 지수 추종', _d(2001, 7, 13), '나스닥'),
  _usEtf('SMH', '반에크 반도체', '반도체 · MVIS 미국 상장 반도체 25 추종', _d(2000, 5, 5), '나스닥'),
  _usEtf(
    'TLT',
    '아이셰어즈 미국채 20년+',
    '미국 장기채 · 만기 20년 이상 국채',
    _d(2002, 7, 30),
    '나스닥',
  ),
  _usEtf('ARKK', 'ARK 이노베이션', '혁신 기술 · 액티브 운용', _d(2014, 10, 31)),

  // ── 미국 인기 개별주
  _us('AAPL', '애플', '애플 · 아이폰·맥 제조', _d(1980, 12, 12), '나스닥'),
  _us('MSFT', '마이크로소프트', '마이크로소프트 · 윈도우·클라우드', _d(1986, 3, 13), '나스닥'),
  _us('NVDA', '엔비디아', '엔비디아 · GPU·AI 반도체', _d(1999, 1, 22), '나스닥'),
  _us('AMZN', '아마존', '아마존 · 전자상거래·AWS', _d(1997, 5, 15), '나스닥'),
  _us('GOOGL', '알파벳 A', '알파벳 · 구글 모회사', _d(2004, 8, 19), '나스닥'),
  _us('META', '메타', '메타 · 페이스북·인스타그램', _d(2012, 5, 18), '나스닥'),
  _us('TSLA', '테슬라', '테슬라 · 전기차', _d(2010, 6, 29), '나스닥'),
  _us('AVGO', '브로드컴', '브로드컴 · 통신·AI 반도체', _d(2009, 8, 6), '나스닥'),
  _us('BRK.B', '버크셔 해서웨이 B', '버크셔 해서웨이 · 워런 버핏 지주사', _d(1996, 5, 9)),
  _us('JPM', 'JP모건', 'JP모건 체이스 · 미국 최대 은행', _d(1980, 3, 17)),
  _us('LLY', '일라이 릴리', '일라이 릴리 · 제약', _d(1970, 7, 9)),
  _us('V', '비자', '비자 · 결제 네트워크', _d(2008, 3, 19)),
  _us('MA', '마스터카드', '마스터카드 · 결제 네트워크', _d(2006, 5, 25)),
  _us('NFLX', '넷플릭스', '넷플릭스 · 동영상 스트리밍', _d(2002, 5, 23), '나스닥'),
  _us('COST', '코스트코', '코스트코 · 회원제 창고형 할인점', _d(1985, 12, 5), '나스닥'),
  _us('WMT', '월마트', '월마트 · 대형 할인점', _d(1972, 8, 25), '나스닥'),
  _us('AMD', 'AMD', 'AMD · CPU·GPU 반도체', _d(1972, 9, 27), '나스닥'),
  _us('PLTR', '팔란티어', '팔란티어 · 데이터 분석 소프트웨어', _d(2020, 9, 30), '나스닥'),
  _us('ORCL', '오라클', '오라클 · 데이터베이스·클라우드', _d(1986, 3, 12)),
  _us('UNH', '유나이티드헬스', '유나이티드헬스 · 건강보험', _d(1984, 10, 17)),
  _us('KO', '코카콜라', '코카콜라 · 음료', _d(1919, 9, 5)),
  _us('DIS', '디즈니', '디즈니 · 미디어·테마파크', _d(1957, 11, 12)),
  _us('INTC', '인텔', '인텔 · CPU 반도체', _d(1971, 10, 13), '나스닥'),
  _us('MSTR', '스트래티지', '스트래티지 · 비트코인 보유 기업', _d(1998, 6, 11), '나스닥'),
  _us('IONQ', '아이온큐', '아이온큐 · 양자컴퓨터', _d(2021, 10, 1)),

  // ── 국내 인기 ETF
  _krEtf('069500', 'KODEX 200', '코스피200 · 국내 대형주 200 추종', _d(2002, 10, 14)),
  _krEtf('102110', 'TIGER 200', '코스피200 · 국내 대형주 200 추종', _d(2008, 4, 3)),
  _krEtf('122630', 'KODEX 레버리지', '코스피200 2배 · 일간 2배', _d(2010, 2, 22)),
  _krEtf(
    '252670',
    'KODEX 200선물인버스2X',
    '코스피200 인버스 2배 · 일간 -2배',
    _d(2016, 9, 22),
  ),
  _krEtf('229200', 'KODEX 코스닥150', '코스닥150 · 코스닥 대표 150 추종', _d(2015, 10, 1)),
  _krEtf('233740', 'KODEX 코스닥150레버리지', '코스닥150 2배 · 일간 2배', _d(2015, 12, 17)),
  _krEtf('360750', 'TIGER 미국S&P500', 'S&P 500 · 원화로 사는 미국 대형주', _d(2020, 8, 7)),
  _krEtf('379800', 'KODEX 미국S&P500', 'S&P 500 · 원화로 사는 미국 대형주', _d(2021, 4, 9)),
  _krEtf(
    '133690',
    'TIGER 미국나스닥100',
    '나스닥100 · 원화로 사는 나스닥 100',
    _d(2010, 10, 18),
  ),
  _krEtf('458730', 'TIGER 미국배당다우존스', '미국 배당 · 다우존스 미국 배당 100', _d(2023, 6, 20)),
  // 국내 상장 미국 ETF (미국 종목을 켜기 전, 원화로 미국 시장에 투자하는 대안)
  _krEtf('379810', 'KODEX 미국나스닥100', '나스닥100 · 원화로 사는 나스닥 100', _d(2021, 4, 9)),
  _krEtf('360200', 'ACE 미국S&P500', 'S&P 500 · 원화로 사는 미국 대형주', _d(2020, 8, 7)),
  _krEtf(
    '381180',
    'TIGER 미국필라델피아반도체나스닥',
    '미국 반도체 · 필라델피아 반도체 지수 추종',
    _d(2021, 4, 9),
  ),
  _krEtf('446720', 'SOL 미국배당다우존스', '미국 배당 · 다우존스 미국 배당 100', _d(2022, 11, 15)),
  _krEtf('091230', 'TIGER 반도체', '반도체 · 국내 반도체 업종', _d(2006, 6, 27)),
  _krEtf('305720', 'KODEX 2차전지산업', '2차전지 · 국내 2차전지 업종', _d(2018, 9, 12)),

  // ── 국내 인기 개별주
  _kr('005930', '삼성전자', '삼성전자 · 메모리 반도체·스마트폰', _d(1975, 6, 11)),
  _kr('000660', 'SK하이닉스', 'SK하이닉스 · 메모리 반도체', _d(1996, 12, 26)),
  _kr('373220', 'LG에너지솔루션', 'LG에너지솔루션 · 2차전지', _d(2022, 1, 27)),
  _kr('207940', '삼성바이오로직스', '삼성바이오로직스 · 바이오 의약품 위탁생산', _d(2016, 11, 10)),
  _kr('005380', '현대차', '현대자동차 · 완성차', _d(1974, 6, 28)),
  _kr('000270', '기아', '기아 · 완성차', _d(1973, 7, 21)),
  _kr('068270', '셀트리온', '셀트리온 · 바이오시밀러', _d(2005, 7, 19)),
  _kr('105560', 'KB금융', 'KB금융지주 · 은행·금융', _d(2008, 10, 10)),
  _kr('055550', '신한지주', '신한금융지주 · 은행·금융', _d(2001, 9, 10)),
  _kr('086790', '하나금융지주', '하나금융지주 · 은행·금융', _d(2005, 12, 12)),
  _kr('035420', 'NAVER', '네이버 · 검색·플랫폼', _d(2002, 10, 29)),
  _kr('035720', '카카오', '카카오 · 메신저·플랫폼', _d(1999, 11, 11)),
  _kr('012450', '한화에어로스페이스', '한화에어로스페이스 · 방산·항공 엔진', _d(1988, 8, 1)),
  _kr('329180', 'HD현대중공업', 'HD현대중공업 · 조선', _d(2021, 9, 17)),
  _kr('034020', '두산에너빌리티', '두산에너빌리티 · 원전·발전 설비', _d(2000, 10, 25)),
  _kr('028260', '삼성물산', '삼성물산 · 건설·상사·지주', _d(2014, 12, 18)),
  _kr('012330', '현대모비스', '현대모비스 · 자동차 부품', _d(1989, 9, 5)),
  _kr('005490', 'POSCO홀딩스', 'POSCO홀딩스 · 철강·소재', _d(1988, 6, 10)),
  _kr('051910', 'LG화학', 'LG화학 · 석유화학·배터리 소재', _d(2001, 4, 25)),
  _kr('006400', '삼성SDI', '삼성SDI · 2차전지', _d(1979, 2, 27)),
  _kr('032830', '삼성생명', '삼성생명 · 생명보험', _d(2010, 5, 12)),
  _kr('138040', '메리츠금융지주', '메리츠금융지주 · 보험·증권', _d(2011, 5, 31)),
  _kr('015760', '한국전력', '한국전력 · 전력', _d(1989, 8, 10)),
  _kr('010130', '고려아연', '고려아연 · 비철금속 제련', _d(1990, 7, 30)),
  _kr('011200', 'HMM', 'HMM · 해운', _d(1995, 9, 26)),
  _kr('096770', 'SK이노베이션', 'SK이노베이션 · 정유·배터리', _d(2007, 7, 25)),
  _kr('259960', '크래프톤', '크래프톤 · 게임', _d(2021, 8, 10)),
  _kr('247540', '에코프로비엠', '에코프로비엠 · 양극재', _d(2019, 3, 5), '코스닥'),
  _kr('196170', '알테오젠', '알테오젠 · 바이오 플랫폼', _d(2014, 12, 12), '코스닥'),
  _kr('005935', '삼성전자우', '삼성전자 우선주', _d(1989, 9, 25)),
];
