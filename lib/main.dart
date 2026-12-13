import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app/theme.dart';
import 'core/config/feature_flags.dart';
import 'core/constants/app_strings.dart';
import 'features/calculator/calculator_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ko_KR');
  runApp(const ProviderScope(child: ThenBoughtApp()));

  // 광고는 데이터 라이선스를 해결하기 전까지 꺼 둔다 (FeatureFlags.adsEnabled 참고).
  if (FeatureFlags.adsEnabled) {
    // 광고 SDK는 첫 화면을 그린 뒤 초기화해 첫 프레임을 늦추지 않는다. 위치는 추후 결정.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      MobileAds.instance.initialize();
    });
  }
}

class ThenBoughtApp extends StatelessWidget {
  const ThenBoughtApp({super.key});

  static final _theme = buildAppTheme();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: _theme,
      home: const CalculatorScreen(),
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
