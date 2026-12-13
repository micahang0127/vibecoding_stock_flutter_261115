import 'package:flutter_test/flutter_test.dart';
import 'package:then_bought/data/models/stock.dart';
import 'package:then_bought/data/repositories/stock_repository.dart';

void main() {
  test('국내만 켜면 미국 종목은 목록·검색에 나오지 않는다', () {
    const kr = BundledStockRepository(markets: [Market.kr]);
    expect(kr.markets, [Market.kr]);
    expect(kr.popular(Market.us, StockKind.etf), isEmpty);
    expect(kr.search('NVDA'), isEmpty);
    expect(kr.search('삼성전자'), isNotEmpty);
    expect(kr.defaultStock.ticker, '069500');
  });

  test('기본 생성자는 모든 시장', () {
    const all = BundledStockRepository();
    expect(all.markets, Market.values);
    expect(all.search('NVDA').single.market, Market.us);
  });
}
