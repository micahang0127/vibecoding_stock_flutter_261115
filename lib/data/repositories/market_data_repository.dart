import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/stock.dart';
import 'yahoo_market_data_repository.dart';

/// 일별 수정 종가 1건.
class PricePoint {
  const PricePoint(this.date, this.close);
  final DateTime date;

  /// 배당·액면분할을 반영한 수정 종가 (종목 통화).
  final double close;
}

/// 시세·환율을 가져오지 못했을 때.
///
/// [retryable]이 true면 네트워크 등 일시적인 문제라 다시 시도해 볼 만하다.
/// false면 데이터 자체가 없는 경우(예: 환율 데이터 시작 전 날짜)다.
class MarketDataException implements Exception {
  const MarketDataException(this.message, {this.retryable = true});
  final String message;
  final bool retryable;

  @override
  String toString() => message;
}

/// 시세·환율 저장소.
///
/// 현재 구현: [YahooMarketDataRepository] (앱에서 Yahoo Finance 직접 호출).
/// 비공식 API라 출시 전에는 자체 백엔드(하루 한 번 배치 수집) 구현체로 교체한다.
abstract interface class MarketDataRepository {
  /// [from]~[to] 구간의 일별 수정 종가 (거래일만, 오름차순).
  Future<List<PricePoint>> dailyCloses(Stock stock, DateTime from, DateTime to);

  /// 시장별 거래일 목록 (오름차순).
  Future<List<DateTime>> tradingDays(Market market);

  /// 원/달러 환율. 해당일 값이 없으면 직전 고시일 값.
  /// 데이터가 시작되기 전 날짜면 [MarketDataException] (retryable: false).
  Future<double> usdKrw(DateTime date);
}

/// 앱 전체에서 쓰는 시세 저장소. 테스트에서는 SampleMarketDataRepository로 바꿔 끼운다.
final marketDataRepositoryProvider = Provider<MarketDataRepository>(
  (ref) => YahooMarketDataRepository(),
);
