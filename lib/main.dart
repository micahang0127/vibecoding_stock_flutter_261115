import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'app/theme.dart';
import 'core/constants/app_strings.dart';
import 'features/calculator/calculator_screen.dart';

Future<void> main() async {
  // ignore: avoid_print
  print('[timing] main ${DateTime.now()}');
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ko_KR');
  // 광고 SDK. 위치는 추후 결정.
  MobileAds.instance.initialize();

  runApp(const ProviderScope(child: ThenBoughtApp()));
}

class ThenBoughtApp extends StatelessWidget {
  const ThenBoughtApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const CalculatorScreen(),
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}
