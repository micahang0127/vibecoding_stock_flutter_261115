import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/constants/app_strings.dart';
import '../../core/utils/formatters.dart';
import 'widgets/amount_field.dart';
import 'widgets/conclusion_section.dart';
import 'widgets/date_fields.dart';
import 'widgets/result_panel.dart';
import 'widgets/stock_picker.dart';

/// 한 화면 계산기. 넓은 화면은 2단(입력 | 결과), 폰은 1단 세로 스크롤.
class CalculatorScreen extends StatelessWidget {
  const CalculatorScreen({super.key});

  static const _wideBreakpoint = 840.0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          behavior: HitTestBehavior.translucent,
          child: LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= _wideBreakpoint;
              final pad = wide ? 32.0 : 20.0;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(pad, 12, pad, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _Header(),
                        const SizedBox(height: 28),
                        const Divider(height: 1, color: AppColors.line),
                        if (wide)
                          const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 300,
                                child: Padding(
                                  padding: EdgeInsets.only(top: 28, right: 32),
                                  child: _InputColumn(),
                                ),
                              ),
                              Expanded(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    border: Border(
                                      left: BorderSide(color: AppColors.line),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(32, 28, 0, 28),
                                    child: ResultPanel(),
                                  ),
                                ),
                              ),
                            ],
                          )
                        else ...const [
                          SizedBox(height: 24),
                          _InputColumn(),
                          SizedBox(height: 40),
                          ResultPanel(),
                        ],
                        const SizedBox(height: 24),
                        const Divider(height: 1, color: AppColors.line),
                        const SizedBox(height: 16),
                        const _Footer(),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 12, color: AppColors.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Text(AppStrings.tagline, style: small)),
            Text(formatDateWithWeekday(DateTime.now()), style: small),
          ],
        ),
        const SizedBox(height: 8),
        const Divider(height: 1, color: AppColors.line),
        const SizedBox(height: 28),
        const Text(
          AppStrings.appName,
          style: TextStyle(
            fontSize: 44,
            fontWeight: FontWeight.w900,
            letterSpacing: -1.5,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          AppStrings.subtitle,
          style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class _InputColumn extends StatelessWidget {
  const _InputColumn();

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      StockPicker(),
      SizedBox(height: 28),
      AmountField(),
      SizedBox(height: 20),
      DateFields(),
      SizedBox(height: 32),
      ConclusionSection(),
    ],
  );
}

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(
      fontSize: 11,
      height: 1.5,
      color: AppColors.textSecondary,
    );
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(AppStrings.footer, style: style),
        SizedBox(height: 4),
        Text(AppStrings.disclaimer, style: style),
        SizedBox(height: 4),
        Text(AppStrings.dataSource, style: style),
      ],
    );
  }
}
