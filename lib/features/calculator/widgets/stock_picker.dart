import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../data/models/stock.dart';
import '../../../data/repositories/stock_repository.dart';
import '../calculator_controller.dart';
import 'common.dart';

/// 종목: 선택한 종목 정보 · 검색 · 국내/미국 · 인기 ETF/개별주 · 종목 칩.
///
/// 이 위젯은 검색창만 들고 아무것도 구독하지 않는다.
/// 나머지는 바뀌는 값 단위로 나눠 그 값이 바뀔 때만 다시 그린다.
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

  @override
  Widget build(BuildContext context) {
    // 종목을 골라 검색이 닫히면 검색창도 비운다.
    ref.listen(stockBrowserProvider.select((s) => s.query), (_, q) {
      if (q.isEmpty && _search.text.isNotEmpty) _search.clear();
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const FieldLabel('종목'),
        const SizedBox(height: 6),
        const _SelectedStockInfo(),
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          onChanged: ref.read(stockBrowserProvider.notifier).setQuery,
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, size: 18),
            prefixIconConstraints: const BoxConstraints(minWidth: 28),
            hintText:
                ref.watch(stockRepositoryProvider).markets.contains(Market.us)
                ? '종목 검색 (예: 삼성전자, 005930, 엔비디아, NVDA)'
                : '종목 검색 (예: 삼성전자, 005930, KODEX 200)',
            hintStyle: const TextStyle(
              fontSize: 14,
              color: AppColors.textMuted,
            ),
          ),
        ),
        const SizedBox(height: 16),
        const _BrowseArea(),
      ],
    );
  }
}

/// 종목을 고른다: 계산 입력 변경 + 검색 닫기 + 키보드 내리기.
void _pick(BuildContext context, WidgetRef ref, Stock s) {
  FocusScope.of(context).unfocus();
  ref.read(stockBrowserProvider.notifier).pick(s);
}

class _SelectedStockInfo extends ConsumerWidget {
  const _SelectedStockInfo();

  static const _small = TextStyle(fontSize: 12, color: AppColors.textSecondary);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(selectedStockProvider);
    final firstDay = ref.watch(
      currentStockWindowProvider.select((w) => w?.firstDay),
    );

    final listed = formatDateShort(stock.listedOn);
    final rangeNote = firstDay != null && firstDay.isAfter(stock.listedOn)
        ? '상장일 $listed · 시세는 ${formatDateShort(firstDay)}부터 있어요'
        : '상장일 $listed · 이전 날짜는 고를 수 없어요';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stock.displayName,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          stock.market == Market.kr
              ? '${stock.ticker} · ${stock.exchange} · ${stock.description}'
              : stock.description,
          style: _small,
        ),
        Text(rangeNote, style: _small),
      ],
    );
  }
}

/// 검색 중이면 검색 결과, 아니면 인기 종목 목록. 검색 시작/종료 때만 다시 그린다.
class _BrowseArea extends ConsumerWidget {
  const _BrowseArea();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final searching = ref.watch(
      stockBrowserProvider.select((s) => s.searching),
    );
    if (searching) return const _SearchResults();
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _MarketToggle(),
        _KindTabs(),
        SizedBox(height: 4),
        _PopularChips(),
      ],
    );
  }
}

class _MarketToggle extends ConsumerWidget {
  const _MarketToggle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(stockBrowserProvider.select((s) => s.market));
    final ctrl = ref.read(stockBrowserProvider.notifier);
    final markets = ref.watch(stockRepositoryProvider).markets;
    // 시장이 하나뿐이면 전환할 것이 없다.
    if (markets.length < 2) return const SizedBox.shrink();
    return Container(
      height: 36,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(border: Border.all(color: AppColors.ink)),
      child: Row(
        children: [
          for (final m in markets)
            Expanded(
              child: InkWell(
                onTap: () => ctrl.selectMarket(m),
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

class _KindTabs extends ConsumerWidget {
  const _KindTabs();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = ref.watch(stockBrowserProvider.select((s) => s.kind));
    final ctrl = ref.read(stockBrowserProvider.notifier);
    return Row(
      children: [
        for (final k in StockKind.values)
          UnderlineChoice(
            label: k.label,
            selected: kind == k,
            onTap: () => ctrl.selectKind(k),
            padding: const EdgeInsets.only(right: 12, top: 4, bottom: 4),
          ),
      ],
    );
  }
}

class _PopularChips extends ConsumerWidget {
  const _PopularChips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (market, kind) = ref.watch(
      stockBrowserProvider.select((s) => (s.market, s.kind)),
    );
    final selected = ref.watch(selectedStockProvider);
    final stocks = ref.watch(stockRepositoryProvider).popular(market, kind);
    return Wrap(
      spacing: 4,
      children: [
        for (final s in stocks)
          UnderlineChoice(
            label: s.displayName,
            selected: s == selected,
            onTap: () => _pick(context, ref, s),
            fontSize: 15,
            padding: const EdgeInsets.only(right: 10, top: 6, bottom: 6),
          ),
      ],
    );
  }
}

class _SearchResults extends ConsumerWidget {
  const _SearchResults();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(stockBrowserProvider.select((s) => s.query));
    final results = ref.watch(stockRepositoryProvider).search(query);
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
            onTap: () => _pick(context, ref, s),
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
