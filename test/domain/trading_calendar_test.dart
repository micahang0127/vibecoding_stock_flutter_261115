import 'package:flutter_test/flutter_test.dart';
import 'package:then_bought/domain/trading_calendar.dart';

/// 평일만 거래일로 가정한 테스트용 달력 (공휴일 일부 제외).
TradingCalendar weekdays(
  DateTime from,
  DateTime to, {
  Set<DateTime> holidays = const {},
}) {
  final days = <DateTime>[];
  for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
    if (d.weekday <= 5 && !holidays.contains(d)) days.add(d);
  }
  return TradingCalendar(days);
}

void main() {
  final cal = weekdays(
    DateTime(2024, 1, 1),
    DateTime(2025, 6, 30),
    holidays: {DateTime(2024, 3, 29)}, // Good Friday (US)
  );

  group('휴장일 보정', () {
    test('매수일이 토요일이면 다음 월요일로 매수', () {
      expect(cal.resolveBuyDate(DateTime(2024, 3, 2)), DateTime(2024, 3, 4));
    });

    test('결과일이 일요일이면 직전 금요일로 평가', () {
      expect(cal.resolveResultDate(DateTime(2024, 4, 7)), DateTime(2024, 4, 5));
    });

    test('결과일이 공휴일이면 직전 거래일', () {
      expect(
        cal.resolveResultDate(DateTime(2024, 3, 31)),
        DateTime(2024, 3, 28),
      );
    });

    test('거래일이면 그대로', () {
      expect(cal.resolveBuyDate(DateTime(2024, 3, 4)), DateTime(2024, 3, 4));
      expect(cal.isTradingDay(DateTime(2024, 3, 29)), isFalse);
    });
  });

  group('프리셋', () {
    final buy = DateTime(2024, 3, 4);

    test('다음날 = 다음 거래일', () {
      expect(
        cal.presetTarget(ResultPreset.nextDay, DateTime(2024, 3, 28)),
        DateTime(2024, 4, 1), // 3/29 휴장, 주말 건너뜀
      );
    });

    test('일주일 뒤 = +7일', () {
      expect(
        cal.presetTarget(ResultPreset.nextWeek, buy),
        DateTime(2024, 3, 11),
      );
    });

    test('한달 뒤 = 같은 날 (디자인 초안: 3/4 → 4/4)', () {
      expect(
        cal.presetTarget(ResultPreset.nextMonth, buy),
        DateTime(2024, 4, 4),
      );
    });

    test('한달 뒤 월말 보정: 1/31 → 2월 말일', () {
      expect(
        cal.presetTarget(ResultPreset.nextMonth, DateTime(2024, 1, 31)),
        DateTime(2024, 2, 29),
      );
      expect(addMonthsClamped(DateTime(2025, 1, 31), 1), DateTime(2025, 2, 28));
    });

    test('결과가 미래면 null (버튼 비활성화)', () {
      final lateBuy = DateTime(2025, 6, 2);
      expect(cal.presetTarget(ResultPreset.nextMonth, lateBuy), isNull);
      expect(cal.presetTarget(ResultPreset.nextWeek, lateBuy), isNotNull);
    });

    test('산 날이 최근 종가일이면 프리셋 모두 비활성화', () {
      for (final p in ResultPreset.values) {
        expect(cal.presetTarget(p, cal.latestDay), isNull);
      }
    });

    test('프리셋 라벨 (디자인: 다음날 · 일주일 뒤 · 한달 뒤)', () {
      expect(ResultPreset.values.map((p) => p.label), ['다음날', '일주일 뒤', '한달 뒤']);
    });
  });
}
