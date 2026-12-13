import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/stock.dart';
import '../../../domain/calculator.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 오른쪽 패널: 평가 금액 · 차트 · 상세 표.
class ResultPanel extends StatelessWidget {
  const ResultPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return CalculationBuilder(
      builder: (context, v) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ValueHeader(v),
          const SizedBox(height: 28),
          ValueChart(v),
          const SizedBox(height: 32),
          _DetailTable(v),
        ],
      ),
    );
  }
}

class _ValueHeader extends StatelessWidget {
  const _ValueHeader(this.v);
  final CalculationView v;

  @override
  Widget build(BuildContext context) {
    final r = v.result;
    final profit = r.profitKrw(applyFx: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel('${formatDateKo(v.resultDate)} 기준 평가 금액'),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatKrw(r.valueKrwFx),
            style: const TextStyle(
              fontSize: 44,
              fontWeight: FontWeight.w900,
              letterSpacing: -1,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${formatKrw(profit, signed: true)} '
              '${formatPercent(r.returnKrw(applyFx: true))}',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.forValue(profit),
              ),
            ),
            if (v.isUs)
              Text(
                '(${formatUsd(r.valueUsdFx)})',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 평가 금액 흐름 (종목 통화). 점선은 원금.
class ValueChart extends StatelessWidget {
  const ValueChart(this.v, {super.key});
  final CalculationView v;

  static final _int = NumberFormat('#,##0');

  /// 에뮬레이터·저사양 기기를 위해 점 수를 줄인다.
  static const _maxPoints = 300;

  @override
  Widget build(BuildContext context) {
    final pts = _downsample(v.series);
    final spots = [for (final p in pts) FlSpot(_x(p.date), p.value)];
    final cost = v.costInStockCurrency;
    final maxV = math.max(v.high.value, cost);
    final yStep = _niceStep(maxV / 4);
    final maxY = (maxV / yStep).ceil() * yStep;
    final minX = spots.first.x, maxX = spots.last.x;
    final xStep = _xInterval(maxX - minX);
    final usd = v.isUs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 차트는 그리기 비용이 커서 별도 레이어로 분리한다.
        // 스크롤·입력 커서 깜빡임 등 다른 영역의 repaint에 휩쓸리지 않는다.
        RepaintBoundary(
          child: SizedBox(
            height: 220,
            child: LineChart(
              LineChartData(
                minX: minX,
                maxX: maxX,
                minY: 0,
                maxY: maxY,
                lineTouchData: const LineTouchData(enabled: false),
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: yStep,
                  getDrawingHorizontalLine: (_) =>
                      const FlLine(color: AppColors.line, strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  leftTitles: const AxisTitles(),
                  rightTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 58,
                      interval: yStep,
                      getTitlesWidget: (value, meta) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Text(
                          _axisMoney(value, usd: usd),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 24,
                      interval: xStep,
                      minIncluded: false,
                      maxIncluded: false,
                      getTitlesWidget: (value, meta) => Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          _axisDate(value, xStep),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                extraLinesData: ExtraLinesData(
                  horizontalLines: [
                    HorizontalLine(
                      y: cost,
                      color: AppColors.textSecondary,
                      strokeWidth: 1,
                      dashArray: const [2, 3],
                    ),
                  ],
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: spots,
                    color: AppColors.ink,
                    barWidth: 1.2,
                    dotData: const FlDotData(show: false),
                    isStrokeCapRound: true,
                  ),
                ],
              ),
              duration: Duration.zero,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '평가 금액 흐름 (${usd ? '달러' : '원화'}) · 점선은 원금',
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  static List<ValuePoint> _downsample(List<ValuePoint> s) {
    if (s.length <= _maxPoints) return s;
    final step = s.length / _maxPoints;
    return [for (var i = 0; i < _maxPoints; i++) s[(i * step).floor()], s.last];
  }

  /// 날짜 → 연 단위 x값. 매월 1일이 정확히 1/12 배수가 되도록 한다.
  static double _x(DateTime d) {
    final daysInMonth = DateTime(d.year, d.month + 1, 0).day;
    return d.year + (d.month - 1) / 12 + (d.day - 1) / (12 * daysInMonth);
  }

  /// 눈금이 6개 이하가 되는 가장 작은 간격 (월 단위 ~ 5년).
  static double _xInterval(double span) {
    const candidates = [1 / 12, 2 / 12, 3 / 12, 6 / 12, 1.0, 2.0, 5.0, 10.0];
    for (final c in candidates) {
      if (span / c <= 6) return c;
    }
    return 10;
  }

  static String _axisDate(double x, double step) {
    final year = (x + 1e-6).floor();
    if (step >= 1) return '$year';
    final month = ((x - year) * 12 + 1e-6).floor() + 1;
    return month == 1 ? '$year' : '$month월';
  }

  static double _niceStep(double raw) {
    if (raw <= 0) return 1;
    final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final n = raw / mag;
    final nice = n <= 1
        ? 1
        : (n <= 2 ? 2 : (n <= 2.5 ? 2.5 : (n <= 5 ? 5 : 10)));
    return nice * mag;
  }

  static String _axisMoney(double v, {required bool usd}) {
    if (usd) {
      if (v >= 1e6) return '\$${_trim(v / 1e6)}M';
      return '\$${_int.format(v)}';
    }
    if (v >= 1e8) return '${_trim(v / 1e8)}억';
    if (v >= 1e4) return '${_int.format(v / 1e4)}만';
    return '₩${_int.format(v)}';
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

class _DetailTable extends StatelessWidget {
  const _DetailTable(this.v);
  final CalculationView v;

  @override
  Widget build(BuildContext context) {
    final usd = v.isUs;
    final r = v.result;
    final rows = <(String, String?, String)>[
      ('산 날 주가', formatDateIso(v.buyDate), formatMoney(v.buyPrice, usd: usd)),
      (
        '확인할 날 주가',
        formatDateIso(v.resultDate),
        formatMoney(v.resultPrice, usd: usd),
      ),
      ('보유 주식 수', null, formatQuantity(r.quantity)),
      ('투자 원금', null, formatKrw(r.costKrw)),
      (
        '기간 중 가장 높았을 때',
        formatDateIso(v.high.date),
        formatMoney(v.high.value, usd: usd),
      ),
      (
        '기간 중 가장 낮았을 때',
        formatDateIso(v.low.date),
        formatMoney(v.low.value, usd: usd),
      ),
      if (usd || v.currency == InputCurrency.usd)
        (
          '환율 (산 날 → 확인할 날)',
          null,
          '${formatFx(v.buyFx)} → ${formatFx(v.resultFx)}',
        ),
    ];

    return Column(
      children: [
        const Divider(height: 1, thickness: 1.5, color: AppColors.ink),
        for (final (i, (label, sub, value)) in rows.indexed) ...[
          if (i > 0) const DashedDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      Text(label, style: const TextStyle(fontSize: 14)),
                      if (sub != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 1),
                          child: Text(
                            sub,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
        const DashedDivider(),
      ],
    );
  }
}
