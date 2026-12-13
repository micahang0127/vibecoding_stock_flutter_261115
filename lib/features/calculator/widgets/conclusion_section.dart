import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/stock.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 결론: 한 문장 요약 · 손익 · (미국 종목) 환율 적용/미적용 비교.
class ConclusionSection extends StatelessWidget {
  const ConclusionSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(top: 20),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.lineStrong, width: 2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FieldLabel('결론'),
          const SizedBox(height: 8),
          CalculationBuilder(
            showError: true,
            builder: (context, v) => _Body(v),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.v);
  final CalculationView v;

  @override
  Widget build(BuildContext context) {
    final r = v.result;
    final profit = r.profitKrw(applyFx: true);
    final ratio = r.returnKrw(applyFx: true);
    final name = v.stock.displayName;
    final amountText = v.currency == InputCurrency.usd
        ? formatUsd(v.amount)
        : formatKrw(v.amount);
    final verdict = profit > 0 ? '이익이에요' : (profit < 0 ? '손해예요' : '본전이에요');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            style: const TextStyle(fontSize: 16, height: 1.6),
            children: [
              TextSpan(text: '${formatDateKo(v.buyDate)}에 '),
              TextSpan(
                text: amountText,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(
                text:
                    '어치 $name${objectParticle(name)} 샀다면, '
                    '${formatDateKo(v.resultDate)}에는',
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          formatKrw(profit, signed: true),
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            color: AppColors.forValue(profit),
          ),
        ),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            style: const TextStyle(fontSize: 14),
            children: [
              TextSpan(text: '$verdict '),
              TextSpan(
                text: '(${formatPercent(ratio)})',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.forValue(profit),
                ),
              ),
            ],
          ),
        ),
        if (v.isUs) ...[
          const SizedBox(height: 24),
          const Divider(height: 1, color: AppColors.line),
          _FxRow(
            title: '환율 적용',
            caption: '확인할 날 환율로 바꾼 금액',
            value: r.valueKrwFx,
            profit: r.profitKrw(applyFx: true),
            ratio: r.returnKrw(applyFx: true),
          ),
          const DashedDivider(),
          _FxRow(
            title: '환율 미적용',
            caption: '산 날 환율 그대로 둔 금액',
            value: r.valueKrwNoFx,
            profit: r.profitKrw(applyFx: false),
            ratio: r.returnKrw(applyFx: false),
          ),
          const DashedDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                const Expanded(
                  child: Text('환율 때문에 생긴 차이', style: TextStyle(fontSize: 13)),
                ),
                Text(
                  formatKrw(r.fxGainKrw, signed: true),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.forValue(r.fxGainKrw),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _FxRow extends StatelessWidget {
  const _FxRow({
    required this.title,
    required this.caption,
    required this.value,
    required this.profit,
    required this.ratio,
  });

  final String title;
  final String caption;
  final double value;
  final double profit;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  caption,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatKrw(value),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${formatKrw(profit, signed: true)} (${formatPercent(ratio)})',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColors.forValue(profit),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
