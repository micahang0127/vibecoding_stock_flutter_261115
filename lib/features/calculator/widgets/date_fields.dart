import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../domain/trading_calendar.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 산 날 · 확인할 날 · 산 날로부터 프리셋.
///
/// 칸마다 필요한 값만 구독한다. 금액을 입력하거나 종목 목록을 넘겨도 다시 그리지 않는다.
class DateFields extends ConsumerWidget {
  const DateFields({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = ref.watch(
      currentStockWindowProvider.select((w) => w != null),
    );
    if (!ready) return const SizedBox(height: 160);
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _BuyDateField(),
        SizedBox(height: 24),
        _ResultDateField(),
        SizedBox(height: 6),
        _PresetRow(),
      ],
    );
  }
}

Future<DateTime?> _pick(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  required String help,
}) {
  if (last.isBefore(first)) return Future.value(null);
  return showDatePicker(
    context: context,
    initialDate: clampDate(initial, first, last),
    firstDate: first,
    lastDate: last,
    helpText: help,
    locale: const Locale('ko', 'KR'),
  );
}

class _BuyDateField extends ConsumerWidget {
  const _BuyDateField();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sel = ref.watch(buyDateSelectionProvider);
    if (sel == null) return const SizedBox.shrink();
    final (:selected, :actual) = sel;
    return _DateField(
      label: '산 날',
      date: selected,
      note: actual != null && actual != selected
          ? '쉬는 날이라 ${formatDateField(actual)} 종가로 사요'
          : null,
      onTap: () async {
        final window = ref.read(currentStockWindowProvider);
        if (window == null) return;
        final picked = await _pick(
          context,
          initial: selected,
          first: window.firstDay,
          last: window.latestDay.subtract(const Duration(days: 1)),
          help: '산 날',
        );
        if (picked != null) {
          ref.read(calculatorProvider.notifier).setBuyDate(picked);
        }
      },
    );
  }
}

class _ResultDateField extends ConsumerWidget {
  const _ResultDateField();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sel = ref.watch(resultDateSelectionProvider);
    if (sel == null) return const SizedBox.shrink();
    final (:selected, :actual) = sel;
    return _DateField(
      label: '확인할 날',
      date: selected,
      note: actual != null && actual != selected
          ? '쉬는 날이라 ${formatDateField(actual)} 종가로 계산해요'
          : null,
      onTap: () async {
        // 고를 수 있는 범위는 누를 때만 읽는다 (산 날이 바뀌어도 이 칸은 다시 그리지 않는다).
        final window = ref.read(currentStockWindowProvider);
        if (window == null) return;
        final buyActual = ref.read(buyDateSelectionProvider)?.actual;
        final first = (buyActual ?? window.firstDay).add(
          const Duration(days: 1),
        );
        final picked = await _pick(
          context,
          initial: selected,
          first: first,
          last: window.latestDay,
          help: '확인할 날',
        );
        if (picked != null) {
          ref.read(calculatorProvider.notifier).setResultDate(picked);
        }
      },
    );
  }
}

/// 프리셋별 목표 날짜. 산 날이나 종목이 바뀔 때만 다시 계산한다.
final _presetTargetsProvider = Provider.autoDispose<List<DateTime?>>((ref) {
  final window = ref.watch(currentStockWindowProvider);
  final buyActual = ref.watch(
    buyDateSelectionProvider.select((s) => s?.actual),
  );
  return [
    for (final p in ResultPreset.values)
      window == null || buyActual == null
          ? null
          : window.calendar.presetTarget(p, buyActual),
  ];
});

class _PresetRow extends ConsumerWidget {
  const _PresetRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final targets = ref.watch(_presetTargetsProvider);
    final resultDate = ref.watch(
      calculatorProvider.select((s) => s.resultDate),
    );
    final ctrl = ref.read(calculatorProvider.notifier);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Padding(
          padding: EdgeInsets.only(right: 8),
          child: Text(
            '산 날로부터',
            style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
          ),
        ),
        for (final (i, p) in ResultPreset.values.indexed)
          UnderlineChoice(
            label: p.label,
            selected: targets[i] != null && resultDate == dateOnly(targets[i]!),
            onTap: targets[i] == null
                ? null
                : () => ctrl.setResultDate(targets[i]!, preset: true),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          ),
      ],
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
