import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/stock.dart';
import '../../../data/repositories/stock_repository.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 종목: 선택한 종목 정보 · 검색 · 국내/미국 · 인기 ETF/개별주 · 종목 칩.
class StockPicker extends ConsumerStatefulWidget {
  const StockPicker({super.key});

  @override
  ConsumerState<StockPicker> createState() => _StockPickerState();
}

class _StockPickerState extends ConsumerState<StockPicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _select(Stock s) {
    _search.clear();
    FocusScope.of(context).unfocus();
    ref.read(calculatorProvider.notifier).selectStock(s);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(calculatorProvider);
    final ctrl = ref.read(calculatorProvider.notifier);
    final repo = ref.watch(stockRepositoryProvider);
    final stock = state.stock;
    final firstDay = ref
        .watch(stockWindowProvider(stock))
        .whenOrNull(data: (w) => w.firstDay);

    final listed = formatDateShort(stock.listedOn);
    final rangeNote = firstDay != null && firstDay.isAfter(stock.listedOn)
        ? '상장일 $listed · 시세는 ${formatDateShort(firstDay)}부터 있어요'
        : '상장일 $listed · 이전 날짜는 고를 수 없어요';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('종목'),
        const SizedBox(height: 6),
        Text(
          stock.displayName,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          stock.market == Market.kr
              ? '${stock.ticker} · ${stock.exchange} · ${stock.description}'
              : stock.description,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        Text(
          rangeNote,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          onChanged: ctrl.setQuery,
          style: const TextStyle(fontSize: 14),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search, size: 18),
            prefixIconConstraints: BoxConstraints(minWidth: 28),
            hintText: '종목 검색 (예: 삼성전자, 005930, 엔비디아, NVDA)',
            hintStyle: TextStyle(fontSize: 14, color: AppColors.textMuted),
          ),
        ),
        const SizedBox(height: 16),
        if (state.query.trim().isNotEmpty)
          _SearchResults(results: repo.search(state.query), onSelect: _select)
        else ...[
          _MarketToggle(selected: state.market, onChanged: ctrl.selectMarket),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final k in StockKind.values)
                UnderlineChoice(
                  label: k.label,
                  selected: state.kind == k,
                  onTap: () => ctrl.selectKind(k),
                  padding: const EdgeInsets.only(right: 12, top: 4, bottom: 4),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            children: [
              for (final s in repo.popular(state.market, state.kind))
                UnderlineChoice(
                  label: s.displayName,
                  selected: s == stock,
                  onTap: () => _select(s),
                  fontSize: 15,
                  padding: const EdgeInsets.only(right: 10, top: 6, bottom: 6),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MarketToggle extends StatelessWidget {
  const _MarketToggle({required this.selected, required this.onChanged});
  final Market selected;
  final ValueChanged<Market> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 36,
      decoration: BoxDecoration(border: Border.all(color: AppColors.ink)),
      child: Row(
        children: [
          for (final m in Market.values)
            Expanded(
              child: InkWell(
                onTap: () => onChanged(m),
                child: Container(
                  alignment: Alignment.center,
                  color: m == selected ? AppColors.ink : Colors.transparent,
                  child: Text(
                    m.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: m == selected
                          ? AppColors.background
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.results, required this.onSelect});
  final List<Stock> results;
  final ValueChanged<Stock> onSelect;

  @override
  Widget build(BuildContext context) {
    if (results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          '검색 결과가 없어요',
          style: TextStyle(color: AppColors.textSecondary),
        ),
      );
    }
    return Column(
      children: [
        for (final s in results)
          InkWell(
            onTap: () => onSelect(s),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.line)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '${s.ticker} · ${s.market.label}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
