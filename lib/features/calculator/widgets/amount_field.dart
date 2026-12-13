import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/stock.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 매수 금액: 원화/달러 전환 · 콤마 입력 · 그날 환율 환산 안내.
///
/// 리빌드 범위를 줄이려고 변경 단위별로 나눈다.
/// - [_CurrencyToggle]: 통화가 바뀔 때만
/// - [_AmountInput]: 통화가 바뀔 때만 (입력 중에는 TextField 자체만 갱신)
/// - [_FxHint]: 금액·통화·환율이 바뀔 때만
class AmountField extends StatelessWidget {
  const AmountField({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: FieldLabel('매수 금액')),
          _CurrencyToggle(),
        ],
      ),
      _AmountInput(),
      SizedBox(height: 8),
      _FxHint(),
    ],
  );
}

final _currencyProvider = calculatorProvider.select((s) => s.currency);

class _CurrencyToggle extends ConsumerWidget {
  const _CurrencyToggle();

  static const _options = [
    (InputCurrency.krw, '원화'),
    (InputCurrency.usd, '달러'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(_currencyProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (c, label) in _options)
          UnderlineChoice(
            label: label,
            selected: currency == c,
            // 환율은 누를 때만 읽는다. 환율이 바뀌어도 이 위젯은 다시 그리지 않는다.
            onTap: () => ref
                .read(calculatorProvider.notifier)
                .setCurrency(c, fx: ref.read(buyFxValueProvider)?.fx),
          ),
      ],
    );
  }
}

class _AmountInput extends ConsumerStatefulWidget {
  const _AmountInput();

  @override
  ConsumerState<_AmountInput> createState() => _AmountInputState();
}

class _AmountInputState extends ConsumerState<_AmountInput> {
  static const _krwFormatter = _ThousandsFormatter(allowDecimal: false);
  static const _usdFormatter = _ThousandsFormatter(allowDecimal: true);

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
    // 통화 전환으로 금액이 환산되면 입력칸도 맞춘다.
    ref.listen(_currencyProvider, (prev, next) {
      final amount = ref.read(calculatorProvider).amount;
      _text.text = amount > 0
          ? formatAmountInput(amount, usd: next == InputCurrency.usd)
          : '';
    });

    final usd = ref.watch(_currencyProvider) == InputCurrency.usd;
    return TextField(
      controller: _text,
      focusNode: _focus,
      keyboardType: TextInputType.numberWithOptions(decimal: usd),
      inputFormatters: [usd ? _usdFormatter : _krwFormatter],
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
    );
  }
}

/// "약 ₩… · 그날 환율 …원". 결과 문자열이 같으면 다시 그리지 않는다.
final _fxHintProvider = Provider.autoDispose<String>((ref) {
  final (amount, currency) = ref.watch(
    calculatorProvider.select((s) => (s.amount, s.currency)),
  );
  final fx = ref.watch(buyFxValueProvider);
  if (fx == null || amount <= 0) return ' ';
  final converted = currency == InputCurrency.usd
      ? formatKrw(amount * fx.fx)
      : formatUsd(amount / fx.fx);
  return '약 $converted · 그날 환율 ${formatFx(fx.fx)}';
});

class _FxHint extends ConsumerWidget {
  const _FxHint();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Text(
    ref.watch(_fxHintProvider),
    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
  );
}

/// 숫자만 받아 천 단위 콤마를 넣는다. 달러는 소수 2자리까지.
class _ThousandsFormatter extends TextInputFormatter {
  const _ThousandsFormatter({required this.allowDecimal});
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
