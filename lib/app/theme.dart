import 'package:material_ui/material_ui.dart';

/// 디자인 기준 색상 (크림 배경 · 먹색 텍스트 · 얇은 구분선).
abstract final class AppColors {
  static const background = Color(0xFFF8F6F1);
  static const ink = Color(0xFF1C1A17);
  static const textPrimary = ink;
  static const textSecondary = Color(0xFF6B665E);
  static const textMuted = Color(0xFF9A958C);
  static const line = Color(0xFFD9D5CC);
  static const lineStrong = ink;

  /// 국내 관례: 상승 빨강 / 하락 파랑.
  static const gain = Color(0xFFD23A2C);
  static const loss = Color(0xFF2563EB);

  static Color forValue(num v) => v > 0 ? gain : (v < 0 ? loss : textPrimary);
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.ink,
    primary: AppColors.ink,
    surface: AppColors.background,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    dividerColor: AppColors.line,
    textTheme: const TextTheme().apply(
      bodyColor: AppColors.textPrimary,
      displayColor: AppColors.textPrimary,
    ),
    inputDecorationTheme: const InputDecorationTheme(
      isDense: true,
      border: UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.line),
      ),
      enabledBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.line),
      ),
      focusedBorder: UnderlineInputBorder(
        borderSide: BorderSide(color: AppColors.ink, width: 1.5),
      ),
      hintStyle: TextStyle(color: AppColors.textMuted),
    ),
    datePickerTheme: const DatePickerThemeData(
      backgroundColor: AppColors.background,
    ),
  );
}
