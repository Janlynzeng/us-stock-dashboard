import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:us_dashboard/ledger_model.dart';
import 'package:us_dashboard/ledger_prompt.dart';
import 'package:us_dashboard/ledger_store.dart';
import 'package:us_dashboard/realtime.dart';

RealtimeSnapshot _rt() => RealtimeSnapshot(
      fetchedAt: DateTime(2026, 12, 30, 17, 42),
      quotes: {
        'MU': RtQuote(symbol: 'MU', name: 'Micron', last: 712.35, chgPct: -4.54, lastTime: '2026-12-29',
            extType: 'PRE_MKT', extLast: 715.65, extChgPct: 0.46, extTime: '4:27 AM EST'),
      },
    );

LedgerData _ld() {
  final h = Holding(
    ticker: 'MU',
    lots: [Lot(id: 1, buyPrice: 700, quantity: 1, buyFee: 1.99, buyDate: '2026-12-01T10:30')],
    pos: Pos()
      ..qty = 1
      ..buyAmount = 700
      ..sellAmount = 0,
  );
  return LedgerData(
    holdings: [h],
    history: [RealizedRecord(id: 1, ticker: 'TSLA', date: '12/01 09:00', buyPrice: 240, sellPrice: 250, qty: 5, costAtSell: 240, netProfit: 105.92)],
    exchangeRate: 7.8427,
  );
}

void main() {
  test('台账 prompt 块：股数/摊薄成本/批次/盘前现价与未实现盈亏/已实现累计', () {
    final b = buildLedgerPromptBlock(_ld(), rt: _rt());
    expect(b, contains('【用户投资台账】'));
    expect(b, contains('- MU: 持股 1 股，成本价 700.00 USD'));
    expect(b, contains('现价 715.65 USD（盘前 @4:27 AM EST）'));
    expect(b, contains('市值 715.65'));
    expect(b, contains('未实现盈亏 +15.65 USD（+2.24%）'));
    expect(b, contains('2026-12-01 10:30 买入 1 股 @ 700.00（费 1.99）'));
    expect(b, contains('持仓成本 700.00 USD，按实时价市值 715.65 USD'));
    expect(b, contains('累计已实现盈亏 +105.92 USD'));
    expect(b, contains('- TSLA: 12/01 09:00 卖出 5 股 @ 250.00（当时成本 240.00），净盈亏 +105.92 USD'));
    expect(b, contains('不要再向用户要这些数据'));
  });

  test('没有实时价时不出数字（不瞎编现价）', () {
    final b = buildLedgerPromptBlock(_ld());
    expect(b, contains('持股 1 股，成本价 700.00 USD'));
    expect(b.contains('现价'), isFalse);
    expect(b.contains('未实现盈亏'), isFalse);
  });

  test('真实备份：台账块里能看到每只持仓的股数与成本价', () async {
    SharedPreferences.setMockInitialValues({});
    final f = File('/Users/janlyn/Desktop/ledger_backup.json');
    if (!f.existsSync()) return;
    final d = LedgerData();
    final err = await importLedger(d, f.readAsStringSync());
    expect(err, isNull);
    final b = buildLedgerPromptBlock(d);
    // ignore: avoid_print
    print(b);
    for (final h in d.visibleHoldings) {
      expect(b, contains('- ${h.ticker}: 持股 '));
    }
    expect(b, contains('成本价'));
  });
}
