import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/stock.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 매수 금액: 원화/달러 전환 · 콤마 입력 · 그날 환율 환산 안내.
class AmountField extends ConsumerStatefulWidget {
  const AmountField({super.key});

  @override
  ConsumerState<AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends ConsumerState<AmountField> {
  late final TextEditingController _text;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    final s = ref.read(calculatorProvider);
    _text = TextEditingController(
      text: formatAmountInput(s.amount, usd: s.currency == InputCurrency.usd),
    );
    _focus.addListener(() {
      if (!_focus.hasFocus) ref.read(calculatorProvider.notifier).logAmount();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 통화 전환으로 금액이 바뀌면 입력칸도 맞춘다.
    ref.listen(calculatorProvider.select((s) => (s.amount, s.currency)), (
      prev,
      next,
    ) {
      if (prev?.$2 != next.$2) {
        _text.text = next.$1 > 0
            ? formatAmountInput(next.$1, usd: next.$2 == InputCurrency.usd)
            : '';
      }
    });

    final state = ref.watch(calculatorProvider);
    final usd = state.currency == InputCurrency.usd;
    final fx = ref.watch(buyFxProvider).value;

    String? hint;
    if (fx != null && state.amount > 0) {
      final converted = usd
          ? formatKrw(state.amount * fx.fx)
          : formatUsd(state.amount / fx.fx);
      hint = '약 $converted · 그날 환율 ${formatFx(fx.fx)}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: FieldLabel('매수 금액')),
            for (final (c, label) in const [
              (InputCurrency.krw, '원화'),
              (InputCurrency.usd, '달러'),
            ])
              UnderlineChoice(
                label: label,
                selected: state.currency == c,
                onTap: () => ref
                    .read(calculatorProvider.notifier)
                    .setCurrency(c, fx: fx?.fx),
              ),
          ],
        ),
        TextField(
          controller: _text,
          focusNode: _focus,
          keyboardType: TextInputType.numberWithOptions(decimal: usd),
          inputFormatters: [_ThousandsFormatter(allowDecimal: usd)],
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            hintText: '0',
            suffixText: usd ? '달러' : '원',
            suffixStyle: const TextStyle(
              fontSize: 16,
              color: AppColors.textSecondary,
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
          ),
          onChanged: (t) => ref
              .read(calculatorProvider.notifier)
              .setAmount(double.tryParse(t.replaceAll(',', '')) ?? 0),
        ),
        const SizedBox(height: 8),
        Text(
          hint ?? ' ',
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

/// 숫자만 받아 천 단위 콤마를 넣는다. 달러는 소수 2자리까지.
class _ThousandsFormatter extends TextInputFormatter {
  _ThousandsFormatter({required this.allowDecimal});
  final bool allowDecimal;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var raw = newValue.text.replaceAll(
      RegExp(allowDecimal ? r'[^0-9.]' : r'[^0-9]'),
      '',
    );
    if (raw.isEmpty) return const TextEditingValue();

    String intPart = raw, decPart = '';
    final dot = raw.indexOf('.');
    final hasDot = dot >= 0;
    if (hasDot) {
      intPart = raw.substring(0, dot);
      decPart = raw.substring(dot + 1).replaceAll('.', '');
      if (decPart.length > 2) decPart = decPart.substring(0, 2);
    }
    intPart = intPart.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (intPart.isEmpty) intPart = '0';
    if (intPart.length > 13) return oldValue; // 10조 이상은 받지 않는다.

    final buf = StringBuffer();
    for (var i = 0; i < intPart.length; i++) {
      if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(',');
      buf.write(intPart[i]);
    }
    if (hasDot) buf.write('.$decPart');
    final text = buf.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
