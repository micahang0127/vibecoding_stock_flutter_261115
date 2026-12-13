/// 확인할 날 프리셋 (산 날로부터).
enum ResultPreset {
  nextDay('다음날'),
  nextWeek('일주일 뒤'),
  nextMonth('한달 뒤');

  const ResultPreset(this.label);
  final String label;
}

/// 거래일 달력. 시장별로 하나씩 존재한다.
///
/// 날짜 규칙 (MVP 전략 문서):
/// - 매수일이 휴장일 → 그 다음 첫 거래일 종가로 매수
/// - 결과일이 휴장일 → 그 직전 거래일 종가로 평가
/// - 결과일은 매수일 이후여야 하고 미래 날짜(최근 종가 이후)는 불가
class TradingCalendar {
  TradingCalendar(Iterable<DateTime> tradingDays)
    : _days = (tradingDays.map(dateOnly).toSet().toList()..sort()) {
    if (_days.isEmpty) {
      throw ArgumentError('tradingDays must not be empty');
    }
  }

  final List<DateTime> _days;

  DateTime get firstDay => _days.first;

  /// 가장 최근 종가가 있는 거래일.
  DateTime get latestDay => _days.last;

  bool isTradingDay(DateTime d) => _indexOf(dateOnly(d)) >= 0;

  /// 선택일 당일 또는 그 이후 첫 거래일. 없으면 null.
  DateTime? resolveBuyDate(DateTime selected) {
    final i = _lowerBound(dateOnly(selected));
    return i < _days.length ? _days[i] : null;
  }

  /// 선택일 당일 또는 그 이전 마지막 거래일. 없으면 null.
  DateTime? resolveResultDate(DateTime selected) {
    final d = dateOnly(selected);
    var i = _lowerBound(d);
    if (i < _days.length && _days[i] == d) return d;
    i -= 1;
    return i >= 0 ? _days[i] : null;
  }

  /// 프리셋이 가리키는 결과일(달력 날짜, 휴장일 보정 전).
  /// [buyDate]는 실제 매수 기준일(거래일)이어야 한다.
  /// 결과가 미래이거나 매수일 이전이면 null → 버튼 비활성화.
  DateTime? presetTarget(ResultPreset preset, DateTime buyDate) {
    final b = dateOnly(buyDate);
    final DateTime? target = switch (preset) {
      ResultPreset.nextDay => _nextTradingDayAfter(b),
      ResultPreset.nextWeek => DateTime(b.year, b.month, b.day + 7),
      ResultPreset.nextMonth => addMonthsClamped(b, 1),
    };
    if (target == null) return null;
    if (target.isAfter(latestDay) || !target.isAfter(b)) return null;
    return target;
  }

  DateTime? _nextTradingDayAfter(DateTime d) {
    final i = _lowerBound(DateTime(d.year, d.month, d.day + 1));
    return i < _days.length ? _days[i] : null;
  }

  int _indexOf(DateTime d) {
    final i = _lowerBound(d);
    return i < _days.length && _days[i] == d ? i : -1;
  }

  int _lowerBound(DateTime d) {
    var lo = 0, hi = _days.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_days[mid].isBefore(d)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// 월 더하기. 대상 월에 같은 날이 없으면 말일로 보정 (1/31 + 1개월 → 2월 말일).
DateTime addMonthsClamped(DateTime d, int months) {
  final firstOfTarget = DateTime(d.year, d.month + months, 1);
  final lastDay = DateTime(firstOfTarget.year, firstOfTarget.month + 1, 0).day;
  return DateTime(
    firstOfTarget.year,
    firstOfTarget.month,
    d.day > lastDay ? lastDay : d.day,
  );
}
