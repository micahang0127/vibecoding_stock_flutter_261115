import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../domain/trading_calendar.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 산 날 · 확인할 날 · 산 날로부터 프리셋.
class DateFields extends ConsumerWidget {
  const DateFields({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(calculatorProvider);
    final ctrl = ref.read(calculatorProvider.notifier);
    final window = ref.watch(stockWindowProvider(state.stock)).value;
    if (window == null) return const SizedBox(height: 160);

    final cal = window.calendar;
    final latest = cal.latestDay;
    final buySelected = _clamp(
      state.buyDate,
      window.firstDay,
      latest.subtract(const Duration(days: 1)),
    );
    final buyActual = cal.resolveBuyDate(buySelected);
    final resultSelected = state.resultDate ?? latest;
    final resultActual = cal.resolveResultDate(resultSelected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _DateField(
          label: '산 날',
          date: buySelected,
          note: buyActual != null && buyActual != buySelected
              ? '쉬는 날이라 ${formatDateField(buyActual)} 종가로 사요'
              : null,
          onTap: () async {
            final picked = await _pick(
              context,
              initial: buySelected,
              first: window.firstDay,
              last: latest.subtract(const Duration(days: 1)),
              help: '산 날',
            );
            if (picked != null) ctrl.setBuyDate(picked);
          },
        ),
        const SizedBox(height: 24),
        _DateField(
          label: '확인할 날',
          date: resultSelected,
          note: resultActual != null && resultActual != resultSelected
              ? '쉬는 날이라 ${formatDateField(resultActual)} 종가로 계산해요'
              : null,
          onTap: () async {
            final first = (buyActual ?? window.firstDay).add(
              const Duration(days: 1),
            );
            final picked = await _pick(
              context,
              initial: _clamp(resultSelected, first, latest),
              first: first,
              last: latest,
              help: '확인할 날',
            );
            if (picked != null) ctrl.setResultDate(picked);
          },
        ),
        const SizedBox(height: 6),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Text(
                '산 날로부터',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
            for (final p in ResultPreset.values)
              Builder(
                builder: (context) {
                  final target = buyActual == null
                      ? null
                      : cal.presetTarget(p, buyActual);
                  return UnderlineChoice(
                    label: p.label,
                    selected:
                        target != null && state.resultDate == dateOnly(target),
                    onTap: target == null
                        ? null
                        : () => ctrl.setResultDate(target, preset: true),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                  );
                },
              ),
          ],
        ),
      ],
    );
  }

  static DateTime _clamp(DateTime d, DateTime min, DateTime max) =>
      d.isBefore(min) ? min : (d.isAfter(max) ? max : d);

  static Future<DateTime?> _pick(
    BuildContext context, {
    required DateTime initial,
    required DateTime first,
    required DateTime last,
    required String help,
  }) {
    if (last.isBefore(first)) return Future.value(null);
    return showDatePicker(
      context: context,
      initialDate: _clamp(initial, first, last),
      firstDate: first,
      lastDate: last,
      helpText: help,
      locale: const Locale('ko', 'KR'),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
    this.note,
  });

  final String label;
  final DateTime date;
  final VoidCallback onTap;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FieldLabel(label),
        InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    formatDateField(date),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(
                  Icons.expand_more,
                  size: 20,
                  color: AppColors.textSecondary,
                ),
              ],
            ),
          ),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              note!,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}
