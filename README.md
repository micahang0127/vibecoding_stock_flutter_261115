# 그때 샀더라면?

환율까지 반영한 '그때 샀다면' 계산기. 실제 과거 주가(수정 종가)로 국내·미국 종목의 가상 매수 결과를 원화/달러, 환율 적용/미적용으로 나눠 보여줍니다.

- 기획: `docs/그때 샀더라면 — MVP 전략 문서.pdf`
- 디자인: `docs/그때 샀더라면 — 앱 화면 디자인 초안.pdf`

## 개발 환경

| 항목 | 버전 |
| --- | --- |
| Flutter | 3.50.0 (stable) |
| 패키지명 | `then_bought` / `com.thenbought.then_bought` |
| 플랫폼 | iOS, Android |

```bash
flutter pub get
flutter test        # 계산 로직·날짜 규칙·홈 위젯 테스트
flutter run --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
```

미국 종목은 기본으로 숨겨져 있다. 상업용 미국 시세 공급자를 붙인 뒤 `--dart-define=US_MARKET_ENABLED=true`로 켠다.

광고는 기본으로 꺼져 있다. 국내 시세 라이선스를 해결한 뒤에만 `--dart-define=ADS_ENABLED=true`로 켠다 (`lib/core/config/feature_flags.dart`).

시세 백엔드(Supabase) 설정과 실데이터로 실행하는 방법은 [`supabase/README.md`](supabase/README.md)를 본다.

### Android 에뮬레이터 (Intel Mac)

AVD `Pixel7_API35` (Android 15, x86_64). Intel Mac에서는 Impeller(OpenGL ES)가 에뮬레이터 GPU 변환 계층에서
`glInvalidateFramebuffer` SIGILL로 에뮬레이터를 크래시시킨다. 개발 중에는 다음처럼 실행한다.

```bash
~/Library/Android/sdk/emulator/emulator -avd Pixel7_API35 -gpu swiftshader_indirect &
flutter run -d emulator-5554 --no-enable-impeller
```

- `--no-enable-impeller`는 실행 플래그일 뿐, 실제 기기 빌드는 Impeller 그대로 사용한다 (Manifest에 넣지 말 것).
- Flutter가 이 opt-out을 곧 제거할 예정이라고 경고한다. 제거되면 실기기 사용 필요.

## 구조

```
lib/
  main.dart                      # 초기화 (intl ko_KR, Hive, AdMob) + ProviderScope
  app/
    router.dart                  # go_router. 하단 탭(홈·기록·설정) + 시뮬레이션/결과
    theme.dart                   # 디자인 초안 색상 (틸 primary, 상승 빨강/하락 파랑)
  core/
    analytics/analytics.dart     # 추적 이벤트 정의 (app_open ~ share_tapped)
    constants/app_strings.dart   # 고지 문구 등
    utils/formatters.dart        # 원화·달러·퍼센트·날짜 포맷
  data/
    models/stock.dart            # Market, InputCurrency, Stock
    repositories/
      stock_repository.dart      # 국내 30 + 미국 30 내장 종목
      market_data_repository.dart    # 시세·환율 인터페이스 + 빌드별 구현 선택
      cached_series_repository.dart  # 전체 기간 받기·메모리/파일 캐시 공통 부분
      supabase_market_data_repository.dart # 자체 백엔드 (개발·출시 공통)
  domain/
    calculator.dart              # 수익·환차손익 계산 (문서 '계산 로직 정의')
    trading_calendar.dart        # 휴장일 보정, 결과일 프리셋
  features/
    home/ simulation/ result/ history/ settings/ shell/
```

## 주요 패키지

| 용도 | 패키지 |
| --- | --- |
| 상태관리 | flutter_riverpod |
| 라우팅 | go_router |
| 차트 | fl_chart |
| 기기 저장 | hive_ce / hive_ce_flutter (원조 hive는 유지보수 중단) |
| 숫자·날짜 포맷 | intl |
| 광고 | google_mobile_ads |
| 공유 | share_plus + screenshot (위젯 캡처) |

## 출시 전 체크

- [ ] AdMob App ID를 테스트 ID에서 실제 ID로 교체 (`AndroidManifest.xml`, `ios/Runner/Info.plist`)
- [ ] 번들 ID(`com.thenbought.then_bought`) 확정
- [ ] 시세 백엔드 + `MarketDataRepository` 구현
- [ ] 분석 SDK 결정 후 `DebugAnalytics` 교체
- [ ] 한글 폰트(Pretendard 등) 적용 여부 결정
