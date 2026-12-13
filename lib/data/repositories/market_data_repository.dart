import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../models/stock.dart';
import 'supabase_market_data_repository.dart';

/// 날짜 하나에 값 하나 (종가·환율 등).
class PricePoint {
  const PricePoint(this.date, this.close);
  final DateTime date;

  /// 종목 통화 기준 값.
  final double close;
}

/// 산 날 대비 가치 배율 한 점. 산 날은 1.
class GrowthPoint {
  const GrowthPoint(this.date, this.growth);
  final DateTime date;
  final double growth;
}

/// 산 날~확인할 날 계산에 필요한 값. 서버가 계산해서 준다.
///
/// 원본 시세 전체를 받지 않고, 화면에 그릴 만큼만 받는다.
class PriceWindow {
  const PriceWindow({
    required this.buyDate,
    required this.resultDate,
    required this.buyPrice,
    required this.resultPrice,
    required this.points,
    required this.high,
    required this.low,
  });

  /// 실제 계산에 쓴 거래일 (쉬는 날 보정 후).
  final DateTime buyDate;
  final DateTime resultDate;

  /// 권리 변동(분할 등)을 보정한 종가 (종목 통화, 최근 주식 수 기준).
  final double buyPrice;
  final double resultPrice;

  /// 차트용 배율 흐름. 점 수가 많으면 서버가 줄여서 보낸다 (처음·끝 포함).
  final List<GrowthPoint> points;

  /// 기간 중 가장 높았을 때 / 가장 낮았을 때 (줄이기 전 전체 기간 기준).
  final GrowthPoint high;
  final GrowthPoint low;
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
/// 구현: [SupabaseMarketDataRepository] (자체 백엔드, 하루 한 번 배치 수집).
/// 개발·출시 빌드 모두 같은 데이터를 쓴다.
///
/// 국내 시세(금융위원회, 공공누리 제4유형)는 제3자 재배포가 금지되어 있어서
/// 앱은 원본 시세를 받지 않는다. 거래일 목록과 계산 결과([PriceWindow])만 받는다.
abstract interface class MarketDataRepository {
  /// 종목의 거래일 목록 (오름차순). 날짜 고르기와 쉬는 날 보정에 쓴다.
  Future<List<DateTime>> tradingDays(Stock stock);

  /// [buy](거래일)~[result](거래일) 구간의 계산 결과.
  Future<PriceWindow> priceWindow(Stock stock, DateTime buy, DateTime result);

  /// 원/달러 환율. 해당일 값이 없으면 직전 고시일 값.
  /// 데이터가 시작되기 전 날짜면 [MarketDataException] (retryable: false).
  Future<double> usdKrw(DateTime date);

  /// 환율 데이터를 미리 받아 둔다. 실패해도 무시한다 (실제 조회 때 다시 시도).
  void prefetchFx();
}

/// 앱 전체에서 쓰는 시세 저장소. 테스트에서는 SampleMarketDataRepository로 바꿔 끼운다.
///
/// Supabase 접속 정보는 빌드할 때 넣는다 (개발·출시 동일):
/// `--dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...`
final marketDataRepositoryProvider = Provider<MarketDataRepository>(
  (ref) => SupabaseMarketDataRepository(
    config: SupabaseConfig.fromEnvironment(),
    cacheDir: () async =>
        Directory('${(await getApplicationSupportDirectory()).path}/prices'),
  ),
);
