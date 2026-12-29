import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/ledger_model.dart';

void main() {
  test('富途买入费：100 股 @ 100 → 2.29', () {
    final r = calcBrokerFees('buy', 100, 100, FeeSchedule.futu());
    expect(r.total, 2.29);
    expect(r.breakdown['sec'], 0);
    expect(r.breakdown['taf'], 0);
  });

  test('富途卖出费：100 股 @ 110 → 2.54（含 SEC/TAF）', () {
    final r = calcBrokerFees('sell', 110, 100, FeeSchedule.futu());
    expect(r.total, 2.54);
    expect(r.breakdown['sec'], closeTo(0.2266, 1e-6));
    expect(r.breakdown['taf'], closeTo(0.0195, 1e-6));
  });

  test('摊薄成本价 = (买入额 - 卖出额) / 数量', () {
    final h = Holding(
      ticker: 'AAPL',
      lots: [Lot(id: 1, buyPrice: 100, quantity: 100, buyFee: 2.29)],
      pos: Pos()..qty = 100..buyAmount = 10000..sellAmount = 0..feePool = 2.29,
    );
    expect(h.costPrice, 100.0);
    h.pos.qty = 50; h.pos.sellAmount = 0; h.pos.buyAmount = 10000;
    expect(h.costPrice, 200.0);
  });

  test('目标卖出价：+10% 收益率 → 价格能让纯利≈10%', () {
    final h = Holding(
      ticker: 'AAPL',
      lots: [Lot(id: 1, buyPrice: 100, quantity: 100, buyFee: 2.29)],
      pos: Pos()..qty = 100..buyAmount = 10000..sellAmount = 0..feePool = 2.29,
    );
    final r = calcTargetSellPrice(h, FeeSchedule.futu(), qty: 100, byPercent: true, target: 10)!;
    expect(r.sellPrice, closeTo(110.06, 0.02));
    // 纯利应约等于总成本(10002.29)的 10%
    expect(r.actualNetProfit, closeTo(1000.23, 2.0));
  });

  test('卖出结算预览：净利 = 卖出额 - 卖出费 - 成本', () {
    final h = Holding(
      ticker: 'AAPL',
      lots: [Lot(id: 1, buyPrice: 100, quantity: 100, buyFee: 2.29)],
      pos: Pos()..qty = 100..buyAmount = 10000..sellAmount = 0..feePool = 2.29,
    );
    final pv = sellPreviewFor(h, FeeSchedule.futu(), 110, 100, 7.82)!;
    expect(pv.buyCostBase, closeTo(10000, 0.01));
    expect(pv.sellFee, closeTo(2.54, 0.01));
    expect(pv.netProfit, closeTo(11000 - 2.54 - 10002.29, 0.05));
    expect(pv.netProfitHkd, closeTo(pv.netProfit * 7.82, 0.05));
  });

  test('V5→V6 迁移：剩余批次 100@100 + 历史卖出 40@120 → 摊薄 pos 正确', () {
    // 旧 V5 里 lots 是「卖出后剩余」，历史记录自带被卖部分的买入本金 —— 迁移时把两边事件重放
    final h = Holding(ticker: 'X', lots: [Lot(id: 1, buyPrice: 100, quantity: 100, buyFee: 1, buyDate: '2026-01-01T10:00')], pos: Pos());
    final rec = RealizedRecord(id: 2, ticker: 'X', date: '02/01 10:00', buyDate: '2026-01-01T10:00', buyPrice: 100, qty: 40, sellPrice: 120, buyFeeStr: 0, sellFeeStr: 1);
    migrateToAmortized([h], [rec]);
    expect(h.pos.qty, closeTo(100, 1e-6)); // 100 剩余 + 40 已卖 = 140 买 / 40 卖 → 100
    expect(h.pos.buyAmount, closeTo(14000, 1e-6));
    expect(h.pos.sellAmount, closeTo(4800, 1e-6));
    expect(h.costPrice, closeTo((14000 - 4800) / 100, 0.01)); // 92
    expect(rec.costAtSell, closeTo(100, 0.01));
    expect(rec.netProfit, closeTo((120 - 100) * 40 - 1 - 1 * 40 / 140, 0.05));
  });
}
