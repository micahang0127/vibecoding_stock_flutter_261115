/// 빌드할 때 `--dart-define`으로 켜고 끄는 기능 스위치.
abstract final class FeatureFlags {
  /// 광고. 기본은 꺼짐.
  ///
  /// 국내 시세(금융위원회, 공공누리 제4유형)는 광고 같은 간접 수익이 있으면
  /// 상업적 이용이 되어 무료로 쓸 수 없다. 한국거래소(KRX Data Marketplace)에서
  /// 데이터를 구매하는 등 라이선스를 해결한 뒤에만 켠다:
  /// `--dart-define=ADS_ENABLED=true`
  static const adsEnabled = bool.fromEnvironment('ADS_ENABLED');

  /// 미국 종목. 기본은 꺼짐 (목록·검색·국내/미국 전환에서 숨긴다).
  ///
  /// 앱 사용자에게 보여줄 수 있는 무료 미국 시세가 없어, 상업용 라이선스가 있는
  /// 공급자를 붙이기 전까지 숨긴다. 공급자를 붙인 뒤 켠다:
  /// `--dart-define=US_MARKET_ENABLED=true`
  static const usMarketEnabled = bool.fromEnvironment('US_MARKET_ENABLED');
}
