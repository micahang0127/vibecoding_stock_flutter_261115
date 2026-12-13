import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:then_bought/app/theme.dart';
import 'package:then_bought/core/analytics/analytics.dart';
import 'package:then_bought/data/repositories/market_data_repository.dart';
import 'package:then_bought/data/repositories/sample_market_data_repository.dart';
import 'package:then_bought/data/repositories/stock_repository.dart';
import 'package:then_bought/features/calculator/calculator_screen.dart';

class _RecordingAnalytics implements Analytics {
  final events = <AnalyticsEvent>[];

  @override
  void log(AnalyticsEvent event, [Map<String, Object> params = const {}]) =>
      events.add(event);
}

Future<void> _pump(
  WidgetTester tester, {
  Analytics? analytics,
  bool usMarket = false,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        marketDataRepositoryProvider.overrideWithValue(
          SampleMarketDataRepository(today: DateTime(2026, 12, 12)),
        ),
        if (analytics != null) analyticsProvider.overrideWithValue(analytics),
        // 출시 기본값은 미국 종목 숨김. 미국 화면 테스트만 켠다.
        if (usMarket)
          stockRepositoryProvider.overrideWithValue(
            const BundledStockRepository(),
          ),
      ],
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const CalculatorScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  testWidgets('기본: KODEX 200 · 1,000만 원 · 2020-01-02 → 최근 거래일 결과', (
    tester,
  ) async {
    await _pump(tester);

    expect(find.text('그때 샀더라면'), findsOneWidget);
    expect(find.text('10,000,000'), findsOneWidget);
    expect(find.text('2020. 1. 2. (목)'), findsOneWidget);
    expect(find.text('2026. 12. 11. (금)'), findsOneWidget);
    expect(
      find.textContaining(RegExp('이익이에요|손해예요|본전이에요'), findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('069500 · 코스피'), findsOneWidget);
    // 국내 종목을 원화로 사면 환율 비교가 없다.
    expect(find.text('환율 적용'), findsNothing);
  });

  testWidgets('국내 개별주로 바꾸면 환율 비교가 사라진다', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('인기 개별주'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삼성전자'));
    await tester.pumpAndSettle();

    expect(find.textContaining('005930 · 코스피'), findsOneWidget);
    expect(find.text('환율 적용'), findsNothing);
    expect(
      find.textContaining('삼성전자를 샀다면', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('기본 빌드는 미국 종목을 숨긴다', (tester) async {
    await _pump(tester);

    expect(find.text('미국'), findsNothing); // 국내/미국 전환 없음
    await tester.enterText(find.byType(TextField).first, 'nvda');
    await tester.pumpAndSettle();
    expect(find.text('검색 결과가 없어요'), findsOneWidget);
  });

  testWidgets('미국 종목을 켜면 검색으로 고를 수 있다', (tester) async {
    await _pump(tester, usMarket: true);

    await tester.enterText(find.byType(TextField).first, 'nvda');
    await tester.pumpAndSettle();
    expect(find.text('엔비디아'), findsOneWidget);

    await tester.tap(find.text('엔비디아'));
    await tester.pumpAndSettle();
    expect(find.text('NVDA'), findsWidgets);
    expect(
      find.textContaining('NVDA를 샀다면', findRichText: true),
      findsOneWidget,
    );
    // 미국 종목은 환율 비교가 보인다.
    expect(find.text('환율 적용'), findsOneWidget);
    expect(find.text('환율 때문에 생긴 차이'), findsOneWidget);
  });

  testWidgets('일주일 뒤 프리셋 → 확인할 날 2020-01-09', (tester) async {
    await _pump(tester);

    await tester.ensureVisible(find.text('일주일 뒤'));
    await tester.tap(find.text('일주일 뒤'));
    await tester.pumpAndSettle();
    expect(find.text('2020. 1. 9. (목)'), findsOneWidget);
  });

  testWidgets('달러로 바꾸면 산 날 환율로 금액을 환산한다', (tester) async {
    await _pump(tester);

    await tester.ensureVisible(find.text('달러'));
    await tester.tap(find.text('달러'));
    await tester.pumpAndSettle();
    expect(find.text('달러'), findsWidgets);
    expect(find.text('10,000,000'), findsNothing);
    expect(find.textContaining('약 ₩'), findsOneWidget);
  });

  testWidgets('검색어 입력은 계산을 다시 돌리지 않고, 금액 입력은 다시 계산한다', (tester) async {
    final analytics = _RecordingAnalytics();
    await _pump(tester, analytics: analytics);
    int computed() =>
        analytics.events.where((e) => e == AnalyticsEvent.resultViewed).length;
    final initial = computed();
    expect(initial, 1);

    await tester.enterText(find.byType(TextField).first, '삼성');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '삼성전');
    await tester.pumpAndSettle();
    expect(computed(), initial);

    await tester.enterText(find.byType(TextField).at(1), '5,000,000');
    await tester.pumpAndSettle();
    expect(computed(), initial + 1);
  });
}
