import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:us_dashboard/ledger_model.dart';
import 'package:us_dashboard/ledger_store.dart';

void main() {
  test('HKD 折算只乘一次汇率（105.92 USD → 830.70 HKD，不是 6507）', () {
    final d = LedgerData(currency: 'USD', exchangeRate: 7.8427);
    d.history = [RealizedRecord(id: 1, ticker: 'X', date: '01/01 00:00', buyDate: null, buyPrice: 10, sellPrice: 11, qty: 1, costAtSell: 10, netProfit: 105.92)];
    expect(d.fmtAmount(d.historyTotalPnlUsd.abs()), '105.92');
    d.currency = 'HKD';
    expect(d.fmtAmount(d.historyTotalPnlUsd.abs()), '830.70');
  });

  test('用真实备份 JSON 走一遍导入（mock prefs）', () async {
    SharedPreferences.setMockInitialValues({});
    final f = File('/Users/janlyn/Desktop/ledger_backup.json');
    if (!f.existsSync()) return; // 备份不在就跳过
    final d = LedgerData();
    final err = await importLedger(d, f.readAsStringSync());
    expect(err, isNull);
    expect(d.holdings.length, greaterThan(0));
    expect(d.history.length, greaterThan(0));
    expect(d.presets.length, 2);
    // 回读一遍确认落到 SharedPreferences
    final back = await loadLedger();
    expect(back.holdings.length, d.holdings.length);
    expect(back.exchangeRate, closeTo(d.exchangeRate, 1e-9));
    // 摊薄成本价 & 可见持仓
    // ignore: avoid_print
    print('DBG holdings=${back.holdings.map((h) => "${h.ticker}:${h.pos.qty}").join(",")} hist=${back.history.length} rate=${back.exchangeRate} totalPnl=${back.historyTotalPnlUsd.toStringAsFixed(2)}');
  });
}
