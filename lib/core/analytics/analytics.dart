import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 추적 이벤트 (MVP 전략 문서 7단계). North Star = 주간 결과 확인 사용자 수(WRV).
enum AnalyticsEvent {
  appOpen('app_open'),
  stockSelected('stock_selected'),
  buyDateSet('buy_date_set'),
  amountSet('amount_set'), // params: currency
  resultDateSet('result_date_set'), // params: type = preset | custom
  resultViewed('result_viewed'),
  fxToggle('fx_toggle'),
  shareTapped('share_tapped');

  const AnalyticsEvent(this.name);
  final String name;
}

abstract interface class Analytics {
  void log(AnalyticsEvent event, [Map<String, Object> params = const {}]);
}

/// 분석 SDK(Firebase Analytics 등) 결정 전까지 콘솔에만 남긴다.
class DebugAnalytics implements Analytics {
  @override
  void log(AnalyticsEvent event, [Map<String, Object> params = const {}]) {
    debugPrint('[analytics] ${event.name} $params');
  }
}

final analyticsProvider = Provider<Analytics>((ref) => DebugAnalytics());
