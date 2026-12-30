import 'ledger_model.dart';
import 'ledger_store.dart';
import 'realtime.dart';

String _p(double? v) => v == null ? '—' : v.toStringAsFixed(2);
String _sgn(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}';

/// 拼给模型的「用户投资台账」文本块：持仓股数、摊薄成本价、每笔批次、已平仓盈亏。
/// rt 给了就用实时/盘前价算市值和未实现盈亏。
String buildLedgerPromptBlock(LedgerData? ld, {RealtimeSnapshot? rt}) {
  if (ld == null) return '';
  final vis = ld.visibleHoldings;
  if (vis.isEmpty && ld.history.isEmpty) return '';
  final sb = StringBuffer();
  sb.writeln('【用户投资台账】（本机台账，摊薄成本法；金额单位 USD，记账汇率 1 USD = ${ld.exchangeRate} HKD；买入手续费已摊入成本）');
  if (vis.isNotEmpty) {
    sb.writeln('当前持仓（${vis.length} 只）：');
    double totalCost = 0, totalMv = 0;
    var priced = 0;
    for (final h in vis) {
      final qty = h.pos.qty;
      final cost = h.costPrice;
      final basis = (cost ?? 0) * qty;
      totalCost += basis;
      final sym = RealtimeHub.cnbcSym(h.ticker);
      final q = rt?.quotes[sym];
      double? px;
      String pxNote = '';
      if (q != null) {
        final ext = (q.extType == 'PRE_MKT' || q.extType == 'POST_MKT') && q.extLast != null;
        px = ext ? q.extLast : q.last;
        if (ext) {
          final tag = q.extType == 'PRE_MKT' ? '盘前' : '盘后';
          pxNote = '（$tag${q.extTime != null && q.extTime!.isNotEmpty ? ' @${q.extTime}' : ''}）';
        } else if (q.lastTime.isNotEmpty) {
          pxNote = '（${q.lastTime}）';
        }
      }
      var line = '- ${h.ticker}: 持股 ${qty.toStringAsFixed(qty == qty.roundToDouble() ? 0 : 2)} 股，成本价 ${_p(cost)} USD';
      if (px != null) {
        priced++;
        final mv = px * qty;
        totalMv += mv;
        final up = cost != null ? (px - cost) * qty : null;
        final pct = (cost != null && cost > 0) ? (px - cost) / cost * 100 : null;
        line += '；现价 $px USD$pxNote；市值 ${mv.toStringAsFixed(2)}；未实现盈亏 ${up != null ? _sgn(up) : '—'} USD${pct != null ? '（${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(2)}%）' : ''}';
      }
      line += '；买入总额 ${h.pos.buyAmount.toStringAsFixed(2)}，已卖回收 ${h.pos.sellAmount.toStringAsFixed(2)}';
      sb.writeln(line);
      if (h.lots.isNotEmpty) {
        final lots = h.lots.take(12).map((l) {
          final d = (l.buyDate ?? '').replaceAll('T', ' ');
          return '${d.isEmpty ? '日期未知' : d} 买入 ${l.quantity.toStringAsFixed(l.quantity == l.quantity.roundToDouble() ? 0 : 2)} 股 @ ${_p(l.buyPrice)}（费 ${l.buyFee.toStringAsFixed(2)}）';
        }).join('；');
        sb.writeln('  批次：$lots${h.lots.length > 12 ? ' …共 ${h.lots.length} 笔' : ''}');
      }
    }
    if (priced == vis.length && totalCost > 0) {
      final up = totalMv - totalCost;
      sb.writeln('合计：持仓成本 ${totalCost.toStringAsFixed(2)} USD，按实时价市值 ${totalMv.toStringAsFixed(2)} USD，未实现盈亏 ${_sgn(up)} USD（${up >= 0 ? '+' : ''}${(up / totalCost * 100).toStringAsFixed(2)}%）。');
    } else {
      sb.writeln('合计：持仓成本 ${totalCost.toStringAsFixed(2)} USD。');
    }
  }
  if (ld.history.isNotEmpty) {
    final total = ld.historyTotalPnlUsd;
    sb.writeln('已平仓记录（累计已实现盈亏 ${_sgn(total)} USD，共 ${ld.history.length} 笔）：');
    final recent = ld.history.length > 12 ? ld.history.sublist(ld.history.length - 12) : ld.history;
    for (final r in recent) {
      sb.writeln('- ${r.ticker}: ${r.date} 卖出 ${r.qty.toStringAsFixed(r.qty == r.qty.roundToDouble() ? 0 : 2)} 股 @ ${_p(r.sellPrice)}'
          '${r.costAtSell != null ? '（当时成本 ${_p(r.costAtSell)}）' : ''}，净盈亏 ${_sgn(r.netProfit)} USD');
    }
    if (ld.history.length > recent.length) {
      sb.writeln('（只列最近 ${recent.length} 笔，其余已计入累计）');
    }
  }
  sb.writeln('使用规则：以上成本价、持股数、批次、已实现盈亏都是用户台账里的真实数据。用户问持仓、成本、盈亏、该不该卖/加仓等问题时直接引用这里的具体数字，不要再向用户要这些数据；涉及买卖判断仍然必须带「这不是投资建议」。');
  return sb.toString();
}
