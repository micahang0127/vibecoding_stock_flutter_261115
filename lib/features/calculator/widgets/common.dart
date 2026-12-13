import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../calculator_controller.dart';

/// 작은 회색 섹션 라벨 (종목, 매수 금액, 산 날 …).
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
  );
}

/// 밑줄로 선택 상태를 표시하는 텍스트 버튼 (원화/달러, 인기 ETF, 종목 칩 …).
class UnderlineChoice extends StatelessWidget {
  const UnderlineChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.fontSize = 13,
    this.padding = const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final double fontSize;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Container(
          padding: const EdgeInsets.only(bottom: 2),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? AppColors.ink : Colors.transparent,
                width: 1.5,
              ),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: !enabled
                  ? AppColors.line
                  : selected
                  ? AppColors.ink
                  : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// 점선 구분선.
class DashedDivider extends StatelessWidget {
  const DashedDivider({super.key, this.color = AppColors.line});
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 1,
    width: double.infinity,
    child: CustomPaint(painter: _DashPainter(color)),
  );
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 6) {
      canvas.drawLine(
        Offset(x, 0),
        Offset((x + 3).clamp(0, size.width), 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// 계산 결과가 있을 때만 [builder]를 그린다.
/// 입력이 바뀌어 다시 계산하는 동안에는 이전 결과를 유지한다.
class CalculationBuilder extends ConsumerWidget {
  const CalculationBuilder({
    super.key,
    required this.builder,
    this.showError = false,
  });

  final Widget Function(BuildContext context, CalculationView view) builder;

  /// 계산할 수 없을 때 이유를 보여 줄지. (한 곳에서만 보여 준다)
  final bool showError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(calculationProvider)
        .when(
          skipLoadingOnReload: true,
          data: (v) => builder(context, v),
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (e, _) => showError
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        errorMessage(e),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      if (isRetryable(e))
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            foregroundColor: AppColors.ink,
                          ),
                          onPressed: () {
                            final stock = ref.read(calculatorProvider).stock;
                            ref.invalidate(stockWindowProvider(stock));
                            ref.invalidate(calculationProvider);
                          },
                          child: const Text(
                            '다시 시도',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        );
  }
}

/// 받침 유무에 따라 '을' / '를'. 영문·숫자는 한국어 읽는 소리 기준.
String objectParticle(String word) {
  if (word.isEmpty) return '를';
  final c = word.runes.last;
  if (c >= 0xAC00 && c <= 0xD7A3) return (c - 0xAC00) % 28 == 0 ? '를' : '을';
  final ch = String.fromCharCode(c).toUpperCase();
  // L(엘) M(엠) N(엔) R(알) / 0(영) 1(일) 3(삼) 6(육) 7(칠) 8(팔)
  return 'LMNR013678'.contains(ch) ? '을' : '를';
}
