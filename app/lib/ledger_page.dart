/// 投资台账页面（移植 ALLABOUTMONEY）：台账 / 统计 / 调仓 三 tab，纸媒风
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'theme.dart';
import 'ledger_model.dart';
import 'ledger_store.dart';

class LedgerPage extends StatefulWidget {
  const LedgerPage({super.key});
  @override
  State<LedgerPage> createState() => LedgerPageState();
}

class LedgerPageState extends State<LedgerPage> {
  LedgerData? d;
  bool loading = true;
  int tab = 0;
  final Set<String> _expanded = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> reload() async {
    final x = await loadLedger();
    if (!mounted) return;
    setState(() {
      d = x;
      loading = false;
    });
  }

  Future<void> _load() async {
    final x = await loadLedger();
    if (!mounted) return;
    setState(() {
      d = x;
      loading = false;
    });
  }

  Future<void> _saveHoldings() => saveHoldings(d!.holdings);
  Future<void> _saveHistory() => saveHistory(d!.history);

  @override
  Widget build(BuildContext context) {
    final dd = d;
    if (loading || dd == null) {
      return const Center(child: CircularProgressIndicator(color: C.accent));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ledgerTopBar(dd),
        Expanded(
          child: tab == 0
              ? _ledgerTab(dd)
              : tab == 1
                  ? _historyTab(dd)
                  : _rebalanceTab(dd),
        ),
      ],
    );
  }

  // ---------- 顶栏 ----------
  Widget _ledgerTopBar(LedgerData dd) {
    return Container(
      decoration: const BoxDecoration(
        color: C.bg,
        border: Border(bottom: BorderSide(color: C.borderDark)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 2, color: C.ink),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 6),
                    Text('投资台账', style: sans(10, w: FontWeight.w600, color: C.inkLight, ls: 1.3)),
                    Text('我的买卖记录', style: serif(19, w: FontWeight.w700, h: 1.25)),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () {
                  setState(() => dd.currency = dd.currency == 'USD' ? 'HKD' : 'USD');
                  saveCurrency(dd.currency);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(8)),
                  child: Text(dd.currency, style: mono(12, w: FontWeight.w700, color: Colors.white)),
                ),
              ),
              IconButton(
                tooltip: '设置',
                onPressed: () => _openSettingsSheet(dd),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.settings_outlined, color: C.inkSec, size: 22),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                GestureDetector(
                  onTap: () => setState(() => tab = i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: tab == i ? C.accent : C.bgSec,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      ['台账', '统计', '调仓'][i],
                      style: sans(12.5, w: FontWeight.w700, color: tab == i ? Colors.white : C.inkSec),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ---------- Tab 1 台账 ----------
  Widget _ledgerTab(LedgerData dd) {
    final vis = dd.visibleHoldings;
    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
          children: [
            if (vis.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 80),
                child: Column(
                  children: [
                    Text('无持仓记录', style: serif(17, w: FontWeight.w700, color: C.inkSec)),
                    const SizedBox(height: 6),
                    Text('点击右下角 ＋ 添加建仓批次', style: sans(12.5, color: C.inkLight)),
                  ],
                ),
              ),
            for (final h in vis) _holdingCard(dd, h),
          ],
        ),
        Positioned(
          right: 16,
          bottom: 76,
          child: GestureDetector(
            onTap: () => _openLotSheet(dd, ticker: ''),
            child: Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(
                color: C.accent,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x408B1D3D), blurRadius: 14, offset: Offset(0, 5))],
              ),
              child: const Icon(Icons.add, color: Colors.white, size: 26),
            ),
          ),
        ),
      ],
    );
  }

  Widget _holdingCard(LedgerData dd, Holding h) {
    final open = _expanded.contains(h.ticker);
    final cost = h.costPrice;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => setState(() {
                if (open) {
                  _expanded.remove(h.ticker);
                } else {
                  _expanded.add(h.ticker);
                }
              }),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(h.ticker, style: serif(20, w: FontWeight.w700, h: 1.2))),
                        Text('总持有 ${_qty(h.pos.qty)} 股', style: sans(12.5, w: FontWeight.w600, color: C.inkSec)),
                        Icon(open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 18, color: C.inkLight),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('摊薄成本价 ${cost == null ? '—' : dd.fmtMoney(cost)}', style: sans(12.5, color: C.inkSec)),
                  ],
                ),
              ),
            ),
          ),
          if (open) ...[
            Container(height: 1, color: C.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < h.lots.length; i++) _lotRow(dd, h, i),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      _actBtn('卖出结算', () => _openSellSheet(dd, h)),
                      const SizedBox(width: 6),
                      _actBtn('测算挂单价', () => _openCalcSheet(dd, h)),
                      const SizedBox(width: 6),
                      _actBtn('追加批次', () => _openLotSheet(dd, ticker: h.ticker)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _actBtn(String t, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(8)),
          child: Text(t, style: sans(12, w: FontWeight.w700, color: C.accent)),
        ),
      );

  Widget _lotRow(LedgerData dd, Holding h, int idx) {
    final l = h.lots[idx];
    final bd = l.feeBreakdown;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
      decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('批次 ${idx + 1}', style: sans(11, w: FontWeight.w700, color: C.inkLight, ls: 0.5)),
              const Spacer(),
              GestureDetector(onTap: () => _openLotSheet(dd, ticker: h.ticker, editIdx: idx), child: Text('修改', style: sans(11.5, w: FontWeight.w600, color: C.accent))),
              const SizedBox(width: 10),
              GestureDetector(onTap: () => _deleteLot(dd, h, idx), child: Text('删除', style: sans(11.5, color: C.inkLight))),
            ],
          ),
          const SizedBox(height: 3),
          Text('${_qty(l.quantity)} 股 @ ${dd.fmtMoney(l.buyPrice)}', style: sans(13, w: FontWeight.w600)),
          Text('买入 ${_buyStamp(l.buyDate)}', style: sans(11.5, color: C.inkLight)),
          const SizedBox(height: 3),
          Text('总买入费 ${dd.fmtMoney(l.buyFee)}', style: sans(12, color: C.inkSec)),
          if (bd != null)
            Text(
              '佣金 ${bd['commission']?.toStringAsFixed(2)} · 平台 ${bd['platform']?.toStringAsFixed(2)} · 交收 ${bd['settlement']?.toStringAsFixed(2)} · 审计 ${bd['audit']?.toStringAsFixed(4)}',
              style: sans(11, color: C.inkLight, h: 1.5),
            ),
          if (l.isManualFee) Text('★ 手动覆盖', style: sans(11, color: C.gold)),
        ],
      ),
    );
  }

  // ---------- Tab 2 统计 ----------
  Widget _historyTab(LedgerData dd) {
    final total = dd.historyTotalPnl;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('已实现累计总盈亏', style: sans(10.5, w: FontWeight.w700, color: C.inkLight, ls: 1.2)),
              const SizedBox(height: 4),
              Text(
                dd.fmtMoney(total, plus: true),
                style: sans(26, w: FontWeight.w700, ls: -0.5, color: total > 0 ? C.up : (total < 0 ? C.down : C.ink))
                    .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(height: 4),
              Text('已包含双向手续费折算。HKD 按当前设定汇率（${dd.exchangeRate}）折算。', style: sans(11.5, color: C.inkLight, h: 1.5)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text('平仓历史明细', style: sans(11, w: FontWeight.w700, color: C.inkLight, ls: 1.2)),
            const SizedBox(width: 6),
            Text('${dd.history.length} 笔记录', style: sans(11, color: C.inkLight)),
          ],
        ),
        const SizedBox(height: 6),
        if (dd.history.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 40),
            child: Center(child: Text('暂无已平仓的交易统计', style: sans(13, color: C.inkLight))),
          ),
        for (final r in dd.history) _historyCard(dd, r),
      ],
    );
  }

  Widget _historyCard(LedgerData dd, RealizedRecord r) {
    final pnl = r.netProfit;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 11),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(r.ticker, style: serif(17, w: FontWeight.w700)),
              const SizedBox(width: 8),
              Text('卖 ${r.date}', style: sans(11.5, color: C.inkLight)),
              const Spacer(),
              Text(dd.fmtMoney(pnl, plus: true), style: sans(14, w: FontWeight.w700, color: pnl > 0 ? C.up : (pnl < 0 ? C.down : C.ink))),
            ],
          ),
          const SizedBox(height: 4),
          Text('买 ${_buyStamp(r.buyDate)}   成本 ${dd.fmtAmount(r.costAtSell ?? r.buyPrice)}  卖出 ${dd.fmtAmount(r.sellPrice)}  数量 ${_qty(r.qty)} 股',
              style: sans(11.5, color: C.inkSec, h: 1.6)),
          Text('卖出 ${dd.fmtAmount(r.sellPrice * r.qty)} · 卖出费 ${dd.fmtAmount(r.sellFeeStr)} · 分摊买入费 ${dd.fmtAmount(r.buyFeeAllocated > 0 ? r.buyFeeAllocated : r.buyFeeStr)}',
              style: sans(11.5, color: C.inkLight, h: 1.6)),
          const SizedBox(height: 4),
          Row(
            children: [
              const Spacer(),
              GestureDetector(onTap: () => _openHistoryEditSheet(dd, r), child: Text('修正', style: sans(11.5, w: FontWeight.w600, color: C.accent))),
              const SizedBox(width: 12),
              GestureDetector(onTap: () => _deleteHistory(dd, r), child: Text('删除', style: sans(11.5, color: C.inkLight))),
            ],
          ),
        ],
      ),
    );
  }

  // ---------- Tab 3 调仓 ----------
  Widget _rebalanceTab(LedgerData dd) {
    final totalCurrent = dd.rebAssets.fold<double>(0, (s, a) => s + (a.qty ?? 0) * (a.currentPrice ?? 0));
    final totalTarget = totalCurrent + (dd.rebFunds ?? 0);
    final totalPercent = dd.rebAssets.fold<double>(0, (s, a) => s + (a.targetPercent ?? 0));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: _statBox('当前持仓总市值', dd.fmtAmount(totalCurrent))),
                  const SizedBox(width: 8),
                  Expanded(child: _statBox('重分配目标总额', dd.fmtAmount(totalTarget))),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('增/减资金池', style: sans(12, color: C.inkSec)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('funds-${dd.rebFunds}'),
                      initialValue: dd.rebFunds == null ? '' : '${dd.rebFunds}',
                      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                      style: sans(13),
                      decoration: _dec('可负=抽资金'),
                      onChanged: (v) => setState(() {
                        dd.rebFunds = double.tryParse(v.trim());
                        saveReb(dd);
                      }),
                    ),
                  ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: () => setState(() {
                      dd.rebFunds = null;
                      saveReb(dd);
                    }),
                    child: Text('清零', style: sans(12, color: C.inkLight)),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (dd.rebAssets.isNotEmpty && (totalPercent - 100).abs() > 0.01)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('目标占比合计异常：${totalPercent.toStringAsFixed(1)}%（须严格等于 100%）', style: sans(12, color: C.up, w: FontWeight.w600)),
          ),
        const SizedBox(height: 10),
        if (dd.rebAssets.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 30),
            child: Center(child: Text('计算器内暂无资产', style: sans(13, color: C.inkLight))),
          ),
        for (final a in dd.rebAssets) _rebRow(dd, a, totalTarget),
        const SizedBox(height: 8),
        Row(
          children: [
            _actBtn('同步台账持仓', () {
              if (dd.visibleHoldings.isEmpty) {
                _toast('当前交易台账中无持仓数据');
                return;
              }
              for (final h in dd.visibleHoldings) {
                final idx = dd.rebAssets.indexWhere((x) => x.ticker == h.ticker);
                if (idx >= 0) {
                  dd.rebAssets[idx].qty = h.pos.qty;
                  dd.rebAssets[idx].isImported = true;
                } else {
                  dd.rebAssets.add(RebAsset(id: (DateTime.now().millisecondsSinceEpoch + dd.rebAssets.length).toDouble(), ticker: h.ticker, isImported: true, qty: h.pos.qty));
                }
              }
              saveReb(dd);
              setState(() {});
            }),
            const SizedBox(width: 6),
            _actBtn('＋ 手动新增标的', () {
              setState(() => dd.rebAssets.add(RebAsset(id: (DateTime.now().millisecondsSinceEpoch + dd.rebAssets.length).toDouble(), ticker: '')));
            }),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _actBtn('存为本地配置', () async {
              await saveReb(dd);
              _toast('配置已在本地安全缓存');
            }),
            const SizedBox(width: 6),
            _actBtn('清空缓存', () {
              setState(() {
                dd.rebAssets.clear();
                dd.rebFunds = null;
              });
              saveReb(dd);
            }),
          ],
        ),
      ],
    );
  }

  Widget _statBox(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: sans(10.5, w: FontWeight.w600, color: C.inkLight)),
          const SizedBox(height: 2),
          Text(value, style: sans(16, w: FontWeight.w700).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      );

  Widget _rebRow(LedgerData dd, RebAsset a, double totalTarget) {
    final curVal = (a.qty ?? 0) * (a.currentPrice ?? 0);
    final targetVal = totalTarget * ((a.targetPercent ?? 0) / 100);
    final diff = targetVal - curVal;
    final diffTxt = diff.abs() <= 0.01 ? '✅ 无需调整' : (diff > 0 ? '需加仓 ${dd.fmtAmount(diff)}' : '需减仓 ${dd.fmtAmount(-diff)}');
    Widget numField(String label, double? v, ValueChanged<String> onC) => Expanded(
          child: TextFormField(
            key: ValueKey('${a.id}-$label-${v ?? ''}'),
            initialValue: v == null ? '' : _trimNum(v),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: sans(12.5),
            decoration: _dec(label),
            onChanged: onC,
          ),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SizedBox(
                width: 76,
                child: TextFormField(
                  key: ValueKey('t-${a.id}'),
                  initialValue: a.ticker,
                  textCapitalization: TextCapitalization.characters,
                  style: serif(16, w: FontWeight.w700),
                  decoration: _dec('代码'),
                  onChanged: (v) {
                    a.ticker = v.trim().toUpperCase();
                    saveReb(dd);
                  },
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  setState(() => dd.rebAssets.remove(a));
                  saveReb(dd);
                },
                child: Text('删除', style: sans(11.5, color: C.inkLight)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              numField('当前数量/股', a.qty, (v) {
                a.qty = double.tryParse(v.trim());
                saveReb(dd);
                setState(() {});
              }),
              const SizedBox(width: 6),
              numField('今日股价 USD', a.currentPrice, (v) {
                a.currentPrice = double.tryParse(v.trim());
                saveReb(dd);
                setState(() {});
              }),
              const SizedBox(width: 6),
              numField('目标占比 %', a.targetPercent, (v) {
                a.targetPercent = double.tryParse(v.trim());
                saveReb(dd);
                setState(() {});
              }),
            ],
          ),
          const SizedBox(height: 6),
          Text('当前市值 ${dd.fmtAmount(curVal)} · $diffTxt', style: sans(11.5, color: C.inkSec)),
        ],
      ),
    );
  }

  // ---------- 公共小工具 ----------
  InputDecoration _dec(String hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: sans(12, color: C.inkLight),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: C.border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: C.accent)),
      );

  String _qty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
  String _trimNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  String _buyStamp(String? v) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})').firstMatch(v ?? '');
    return m == null ? '未记录' : '${m.group(2)}/${m.group(3)} ${m.group(4)}:${m.group(5)}';
  }

  void _toast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s, style: sans(13, color: Colors.white)), backgroundColor: C.ink, behavior: SnackBarBehavior.floating));
  }

  // ---------- 批次增删改 ----------
  Future<void> _deleteLot(LedgerData dd, Holding h, int idx) async {
    final lot = h.lots[idx];
    if (h.pos.qty - lot.quantity < -0.0001) {
      _toast('该批次对应股数已部分卖出，删除会导致持仓数量为负，无法删除');
      return;
    }
    h.pos.qty = m4(h.pos.qty - lot.quantity);
    h.pos.buyAmount = m4(h.pos.buyAmount - lot.buyPrice * lot.quantity);
    h.pos.feePool = (m4(h.pos.feePool - lot.buyFee) < 0) ? 0 : m4(h.pos.feePool - lot.buyFee);
    h.lots.removeAt(idx);
    if (h.lots.isEmpty) dd.holdings.remove(h);
    await _saveHoldings();
    if (mounted) setState(() {});
  }

  Future<void> _openLotSheet(LedgerData dd, {required String ticker, int? editIdx}) async {
    final editing = editIdx != null;
    final old = editing ? dd.holdings.firstWhere((h) => h.ticker == ticker).lots[editIdx] : null;
    final fTicker = TextEditingController(text: ticker);
    final fPrice = TextEditingController(text: old == null ? '' : _trimNum(old.buyPrice));
    final fQty = TextEditingController(text: old == null ? '' : _qty(old.quantity));
    final fFee = TextEditingController(text: old == null ? '' : old.buyFee.toStringAsFixed(2));
    final fDate = TextEditingController(text: old?.buyDate ?? _nowBuyInput());
    String? presetId = old?.presetId ?? (dd.presets.isNotEmpty ? dd.presets.first.id : null);
    Map<String, dynamic>? breakdown = old?.feeBreakdown;
    bool manual = old?.isManualFee ?? false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setSheet) {
          void recalc() {
            final p = double.tryParse(fPrice.text.trim()) ?? 0;
            final q = double.tryParse(fQty.text.trim()) ?? 0;
            if (!editing && presetId != null && p > 0 && q > 0) {
              final fr = calcBrokerFees('buy', p, q, dd.feesOf(presetId));
              fFee.text = fr.total.toStringAsFixed(2);
              breakdown = fr.breakdown;
              manual = false;
            }
          }

          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(editing ? '修改批次' : (ticker.isEmpty ? '记录新买入批次' : '追加 $ticker 批次'), style: serif(17, w: FontWeight.w700)),
                  const SizedBox(height: 12),
                  _sheetField('股票代码', fTicker, onChanged: (_) => setSheet(() {}), enabled: !editing),
                  const SizedBox(height: 8),
                  _sheetField('买入时间（YYYY-MM-DDTHH:mm，可留空）', fDate),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _sheetField('买入单价 (USD)', fPrice, onChanged: (_) {
                        recalc();
                        setSheet(() {});
                      })),
                      const SizedBox(width: 8),
                      Expanded(child: _sheetField('买入股数', fQty, onChanged: (_) {
                        recalc();
                        setSheet(() {});
                      })),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _sheetField('总计买入手续费', fFee, onChanged: (_) {
                    final sys = calcBrokerFees('buy', double.tryParse(fPrice.text) ?? 0, double.tryParse(fQty.text) ?? 0, dd.feesOf(presetId)).total;
                    final cur = double.tryParse(fFee.text.trim()) ?? 0;
                    if ((cur - sys).abs() > 0.02) {
                      breakdown = null;
                      manual = true;
                      presetId = null;
                    }
                    setSheet(() {});
                  }),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in dd.presets)
                        GestureDetector(
                          onTap: () {
                            presetId = p.id;
                            manual = false;
                            recalc();
                            setSheet(() {});
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: presetId == p.id ? C.accent : C.bgSec,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(p.name, style: sans(12, w: FontWeight.w600, color: presetId == p.id ? Colors.white : C.inkSec)),
                          ),
                        ),
                    ],
                  ),
                  if (breakdown != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('↳ 佣金 ${breakdown!['commission']?.toStringAsFixed(2)} · 平台 ${breakdown!['platform']?.toStringAsFixed(2)} · 交收 ${breakdown!['settlement']?.toStringAsFixed(2)} · 审计 ${breakdown!['audit']?.toStringAsFixed(4)}', style: sans(11.5, color: C.inkLight)),
                    ),
                  if (manual) Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('★ 手动干预数值（系统估算已忽略）', style: sans(11, color: C.gold)),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            final code = fTicker.text.trim().toUpperCase();
                            final price = double.tryParse(fPrice.text.trim());
                            final qty = double.tryParse(fQty.text.trim());
                            final fee = double.tryParse(fFee.text.trim());
                            if (code.isEmpty || price == null || qty == null || qty <= 0 || fee == null) {
                              _toast('请填写完整数据');
                              return;
                            }
                            final lot = Lot(
                              id: old?.id ?? DateTime.now().millisecondsSinceEpoch,
                              buyPrice: price,
                              quantity: qty,
                              buyFee: fee,
                              feeBreakdown: breakdown,
                              isManualFee: manual,
                              presetId: presetId,
                              buyDate: fDate.text.trim().isEmpty ? null : fDate.text.trim(),
                            );
                            if (editing) {
                              final st = dd.holdings.firstWhere((h) => h.ticker == code);
                              st.lots[editIdx] = lot;
                              st.pos.qty = m4(st.pos.qty + lot.quantity - old!.quantity);
                              st.pos.buyAmount = m4(st.pos.buyAmount + lot.buyPrice * lot.quantity - old.buyPrice * old.quantity);
                              final fp = m4(st.pos.feePool + lot.buyFee - old.buyFee);
                              st.pos.feePool = fp < 0 ? 0 : fp;
                            } else {
                              final i = dd.holdings.indexWhere((h) => h.ticker == code);
                              if (i < 0) {
                                dd.holdings.insert(0, Holding(ticker: code, lots: [lot], pos: Pos()
                                  ..qty = lot.quantity
                                  ..buyAmount = m4(lot.buyPrice * lot.quantity)
                                  ..feePool = m4(lot.buyFee)));
                                _expanded.add(code);
                              } else {
                                final st = dd.holdings[i];
                                st.lots.insert(0, lot);
                                st.pos.qty = m4(st.pos.qty + lot.quantity);
                                st.pos.buyAmount = m4(st.pos.buyAmount + lot.buyPrice * lot.quantity);
                                st.pos.feePool = m4(st.pos.feePool + lot.buyFee);
                              }
                            }
                            _saveHoldings();
                            Navigator.pop(ctx);
                            setState(() {});
                          },
                          child: _primaryBtn('保存批次入账'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(onTap: () => Navigator.pop(ctx), child: _ghostBtn('取消')),
                    ],
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
  }

  Future<void> _openCalcSheet(LedgerData dd, Holding h) async {
    final fQty = TextEditingController(text: _qty(h.pos.qty));
    final fTarget = TextEditingController();
    var byPercent = true;
    var inHkd = false;
    String? presetId = h.lots.isNotEmpty ? h.lots.first.presetId : (dd.presets.isNotEmpty ? dd.presets.first.id : null);
    CalcResult? res;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${h.ticker} 测算目标卖出价', style: serif(17, w: FontWeight.w700)),
                const SizedBox(height: 10),
                _sheetField('计划卖出的股数（成本按摊薄成本价核算）', fQty),
                const SizedBox(height: 8),
                Row(children: [
                  _chip('按收益率 %', active: byPercent, onTap: () => setSheet(() => byPercent = true)),
                  const SizedBox(width: 6),
                  _chip('按固定金额', active: !byPercent, onTap: () => setSheet(() => byPercent = false)),
                  if (!byPercent) ...[
                    const SizedBox(width: 6),
                    _chip(inHkd ? 'HKD' : 'USD', active: false, onTap: () => setSheet(() => inHkd = !inHkd)),
                  ],
                ]),
                const SizedBox(height: 8),
                _sheetField(byPercent ? '目标收益率（%）' : '目标净利（${inHkd ? 'HKD' : 'USD'}）', fTarget),
                const SizedBox(height: 8),
                Wrap(spacing: 6, children: [
                  for (final p in dd.presets)
                    _chip(p.name, active: presetId == p.id, onTap: () => setSheet(() => presetId = p.id)),
                ]),
                const SizedBox(height: 10),
                GestureDetector(
                  onTap: () {
                    final qty = double.tryParse(fQty.text.trim()) ?? 0;
                    final tv = double.tryParse(fTarget.text.trim()) ?? 0;
                    final r = calcTargetSellPrice(h, dd.feesOf(presetId), qty: qty, byPercent: byPercent, target: tv, exchangeRate: dd.exchangeRate, targetInHkd: inHkd);
                    setSheet(() => res = r);
                  },
                  child: _primaryBtn('计算'),
                ),
                if (res != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(10)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('为达成目标，限价单应挂：', style: sans(12, color: C.inkSec)),
                        const SizedBox(height: 2),
                        Text('\$${res!.sellPrice.toStringAsFixed(2)} / 股', style: sans(22, w: FontWeight.w700)),
                        const SizedBox(height: 6),
                        Text('摊薄成本总额: ${dd.fmtMoney(res!.baseCost)}   分摊买入手续费: ${dd.fmtMoney(res!.buyFee)}', style: sans(12, color: C.inkSec)),
                        Text('预估卖出费总计: ${dd.fmtMoney(res!.sellFee)}', style: sans(12, color: C.inkSec)),
                        Text('佣金 ${res!.sellBreakdown['commission']?.toStringAsFixed(2)} · 平台 ${res!.sellBreakdown['platform']?.toStringAsFixed(2)} · 证监会 ${res!.sellBreakdown['sec']?.toStringAsFixed(2)} · 活动费 ${res!.sellBreakdown['taf']?.toStringAsFixed(2)} · 交收 ${res!.sellBreakdown['settlement']?.toStringAsFixed(2)} · 审计 ${res!.sellBreakdown['audit']?.toStringAsFixed(4)}', style: sans(11, color: C.inkLight, h: 1.5)),
                        const SizedBox(height: 4),
                        Text('扣费后到手纯利: ${dd.fmtMoney(res!.actualNetProfit, plus: true)}', style: sans(14, w: FontWeight.w700, color: res!.actualNetProfit >= 0 ? C.up : C.down)),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      }),
    );
  }

  Future<void> _openSellSheet(LedgerData dd, Holding h) async {
    final fPrice = TextEditingController();
    final fQty = TextEditingController(text: _qty(h.pos.qty));
    String? presetId = h.lots.isNotEmpty ? h.lots.first.presetId : (dd.presets.isNotEmpty ? dd.presets.first.id : null);
    SellPreview? pv;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        void recalc() {
          final price = double.tryParse(fPrice.text.trim()) ?? 0;
          final qty = double.tryParse(fQty.text.trim()) ?? 0;
          pv = sellPreviewFor(h, dd.feesOf(presetId), price, qty, dd.exchangeRate);
        }
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('真实卖出结算: ${h.ticker}', style: serif(17, w: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('当前摊薄成本价 ${(h.costPrice ?? 0).toStringAsFixed(2)} · 当前可卖 ${_qty(h.pos.qty)} 股', style: sans(12, color: C.inkSec)),
                const SizedBox(height: 10),
                _sheetField('成交卖出单价', fPrice, onChanged: (_) => setSheet(recalc)),
                const SizedBox(height: 8),
                _sheetField('本次卖出股数', fQty, onChanged: (_) => setSheet(recalc)),
                const SizedBox(height: 8),
                Wrap(spacing: 6, children: [
                  for (final p in dd.presets) _chip(p.name, active: presetId == p.id, onTap: () => setSheet(() {
                        presetId = p.id;
                        recalc();
                      })),
                ]),
                if (pv != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(10)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('卖出时摊薄成本价: ${pv!.costPrice.toStringAsFixed(2)} · 成本扣除总额: ${(pv!.buyCostBase + pv!.buyFeeAllocated).toStringAsFixed(2)}', style: sans(12, color: C.inkSec)),
                        Text('佣金 ${pv!.sellBreakdown['commission']?.toStringAsFixed(2)} · 平台 ${pv!.sellBreakdown['platform']?.toStringAsFixed(2)} · 证监会 ${pv!.sellBreakdown['sec']?.toStringAsFixed(2)} · 活动费(TAF) ${pv!.sellBreakdown['taf']?.toStringAsFixed(2)} · 交收 ${pv!.sellBreakdown['settlement']?.toStringAsFixed(2)} · 审计 ${pv!.sellBreakdown['audit']?.toStringAsFixed(4)}', style: sans(11, color: C.inkLight, h: 1.5)),
                        const SizedBox(height: 4),
                        Text('最终净利预演: ${dd.fmtMoney(pv!.netProfit, plus: true)}（HKD ${pv!.netProfitHkd.toStringAsFixed(2)}）', style: sans(14, w: FontWeight.w700, color: pv!.netProfit >= 0 ? C.up : C.down)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: () {
                    if (pv == null) return;
                    final price = double.tryParse(fPrice.text.trim()) ?? 0;
                    final qty = double.tryParse(fQty.text.trim()) ?? 0;
                    final cost = h.costPrice ?? 0;
                    final buyFeeAllocated = h.pos.qty > 0 ? h.pos.feePool * (qty / h.pos.qty) : 0.0;
                    dd.history.insert(0, RealizedRecord(
                      id: DateTime.now().millisecondsSinceEpoch,
                      ticker: h.ticker,
                      date: _nowSellStamp(),
                      buyDate: null,
                      buyPrice: double.parse(cost.toStringAsFixed(4)),
                      costAtSell: double.parse(cost.toStringAsFixed(4)),
                      sellPrice: price,
                      qty: qty,
                      buyPrincipalStr: pv!.buyCostBase,
                      buyFeeStr: pv!.buyFeeAllocated,
                      buyFeeAllocated: double.parse(buyFeeAllocated.toStringAsFixed(2)),
                      sellFeeStr: pv!.sellFee,
                      netProfit: double.parse(pv!.netProfit.toStringAsFixed(2)),
                    ));
                    h.pos.qty = m4(h.pos.qty - qty);
                    if (h.pos.qty <= kQtyEps) h.pos.qty = 0;
                    h.pos.sellAmount = m4(h.pos.sellAmount + price * qty);
                    final fp = m4(h.pos.feePool - buyFeeAllocated);
                    h.pos.feePool = fp < 0 ? 0 : fp;
                    _saveHoldings();
                    _saveHistory();
                    Navigator.pop(ctx);
                    setState(() {});
                  },
                  child: _primaryBtn('确认卖出并记录统计'),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  Future<void> _openHistoryEditSheet(LedgerData dd, RealizedRecord r) async {
    final fBuy = TextEditingController(text: (r.costAtSell ?? r.buyPrice).toString());
    final fSell = TextEditingController(text: r.sellPrice.toString());
    final fNet = TextEditingController(text: r.netProfit.toString());
    final fDate = TextEditingController(text: r.buyDate ?? '');
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('修正历史统计', style: serif(17, w: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('仅修改统计面板展示数据，不对台账持仓产生二次影响。', style: sans(12, color: C.inkLight)),
              const SizedBox(height: 8),
              _sheetField('成本价(USD)', fBuy),
              const SizedBox(height: 8),
              _sheetField('卖出单价(USD)', fSell),
              const SizedBox(height: 8),
              _sheetField('真实最终净利(USD)', fNet),
              const SizedBox(height: 8),
              _sheetField('买入时间（可留空）', fDate),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: () {
                  r.costAtSell = double.tryParse(fBuy.text.trim()) ?? r.buyPrice;
                  r.buyPrice = r.costAtSell ?? r.buyPrice;
                  r.sellPrice = double.tryParse(fSell.text.trim()) ?? r.sellPrice;
                  r.netProfit = double.tryParse(fNet.text.trim()) ?? r.netProfit;
                  r.buyDate = fDate.text.trim().isEmpty ? null : fDate.text.trim();
                  _saveHistory();
                  Navigator.pop(ctx);
                  setState(() {});
                },
                child: _primaryBtn('保存修正数据'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deleteHistory(LedgerData dd, RealizedRecord r) async {
    // 抹除卖出记录的同时，把该笔卖出对持仓汇总的影响撤销
    final i = dd.holdings.indexWhere((h) => h.ticker == r.ticker);
    if (i >= 0) {
      final p = dd.holdings[i].pos;
      p.qty = m4(p.qty + r.qty);
      p.sellAmount = m4(p.sellAmount - r.sellPrice * r.qty);
      p.feePool = m4(p.feePool + (r.buyFeeAllocated != 0 ? r.buyFeeAllocated : r.buyFeeStr));
    }
    dd.history.remove(r);
    await _saveHoldings();
    await _saveHistory();
    if (mounted) setState(() {});
  }

  // ---------- 设置 sheet（汇率 / 费率预设 / 导入导出） ----------
  Future<void> _openSettingsSheet(LedgerData dd) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => _LedgerSettingsSheet(dd: dd, onChanged: () => setState(() {})),
    );
    if (mounted) setState(() {});
  }
}

// =====================================================================
// 设置 sheet：汇率 / 费率预设 / 导入导出
// =====================================================================
class _LedgerSettingsSheet extends StatefulWidget {
  final LedgerData dd;
  final VoidCallback onChanged;
  const _LedgerSettingsSheet({required this.dd, required this.onChanged});
  @override
  State<_LedgerSettingsSheet> createState() => _LedgerSettingsSheetState();
}

class _LedgerSettingsSheetState extends State<_LedgerSettingsSheet> {
  int tab = 0; // 0 汇率 1 费率 2 数据
  late final TextEditingController fRate;
  late final TextEditingController fKey;
  String rateSource = 'hkma';
  String fetchStatus = 'idle';

  @override
  void initState() {
    super.initState();
    fRate = TextEditingController(text: widget.dd.exchangeRate.toString());
    fKey = TextEditingController(text: widget.dd.freeCurrencyApiKey);
    rateSource = widget.dd.rateSource;
  }

  Future<void> _fetchRate() async {
    setState(() => fetchStatus = 'loading');
    try {
      double? rate;
      if (rateSource == 'hkma') {
        final r = await http.get(Uri.parse('https://api.hkma.gov.hk/public/market-data-and-statistics/monthly-statistical-bulletin/er-ir/er-eeri-daily?sortby=end_of_date&sortorder=desc&offset=0')).timeout(const Duration(seconds: 15));
        final j = jsonDecode(r.body);
        rate = dnum(j['result']['records'][0]['usd']);
      } else if (rateSource == 'fawazahmed0') {
        final r = await http.get(Uri.parse('https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json')).timeout(const Duration(seconds: 15));
        rate = dnum(jsonDecode(r.body)['usd']['hkd']);
      } else {
        if (fKey.text.trim().isEmpty) throw 'Empty Key';
        final r = await http.get(Uri.parse('https://api.freecurrencyapi.com/v1/latest?apikey=${fKey.text.trim()}&base_currency=USD&currencies=HKD')).timeout(const Duration(seconds: 15));
        rate = dnum(jsonDecode(r.body)['data']['HKD']);
      }
      if (rate == null || rate < 7.75 || rate > 7.85) throw 'Data Validation Failed';
      fRate.text = rate.toStringAsFixed(4);
      setState(() => fetchStatus = 'success');
    } catch (_) {
      setState(() => fetchStatus = 'error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dd = widget.dd;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.86),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('系统配置中心', style: serif(17, w: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(children: [
                for (var i = 0; i < 3; i++) ...[
                  GestureDetector(
                    onTap: () => setState(() => tab = i),
                    child: Container(
                      margin: const EdgeInsets.only(right: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: tab == i ? C.accent : C.bgSec, borderRadius: BorderRadius.circular(8)),
                      child: Text(['汇率设置', '费率预设', '数据导入导出'][i], style: sans(12, w: FontWeight.w700, color: tab == i ? Colors.white : C.inkSec)),
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: 12),
              if (tab == 0) ..._rateTab(),
              if (tab == 1) ..._feeTab(),
              if (tab == 2) ..._dataTab(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _rateTab() {
    final dd = widget.dd;
    Widget radio(String val, String label) => GestureDetector(
          onTap: () => setState(() => rateSource = val),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Icon(rateSource == val ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 18, color: rateSource == val ? C.accent : C.inkLight),
              const SizedBox(width: 6),
              Expanded(child: Text(label, style: sans(13))),
            ]),
          ),
        );
    return [
      Text('USD 兑 HKD 汇率', style: sans(11, color: C.inkLight)),
      TextFormField(
        controller: fRate,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: sans(15, w: FontWeight.w700),
        decoration: const InputDecoration(isDense: true, border: UnderlineInputBorder(borderSide: BorderSide(color: C.border))),
      ),
      const SizedBox(height: 10),
      Text('自动更新数据源', style: sans(11, color: C.inkLight)),
      const SizedBox(height: 6),
      radio('hkma', '香港金管局 (HKMA) - 官方发布'),
      radio('fawazahmed0', 'Fawazahmed0 (NPM 开源稳定版)'),
      radio('freecurrencyapi', 'FreeCurrencyAPI (需填 Key)'),
      if (rateSource == 'freecurrencyapi') ...[
        TextFormField(
          controller: fKey,
          style: sans(13),
          decoration: const InputDecoration(isDense: true, hintText: 'FreeCurrencyAPI Key', border: UnderlineInputBorder(borderSide: BorderSide(color: C.border))),
        ),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 8),
      GestureDetector(
        onTap: fetchStatus == 'loading' ? null : _fetchRate,
        child: _primaryBtn(fetchStatus == 'loading' ? '正在联机抓取...' : '智能更新当前实时汇率'),
      ),
      if (fetchStatus == 'success') Padding(padding: const EdgeInsets.only(top: 6), child: Text('✅ 更新成功并校验通过', style: sans(12, color: C.down))),
      if (fetchStatus == 'error') Padding(padding: const EdgeInsets.only(top: 6), child: Text('获取失败：数据源拒绝连接、超时或触发安全校验，请稍后重试', style: sans(12, color: C.up))),
      const SizedBox(height: 12),
      GestureDetector(
        onTap: () async {
          dd.exchangeRate = double.tryParse(fRate.text.trim()) ?? dd.exchangeRate;
          dd.rateSource = rateSource;
          dd.freeCurrencyApiKey = fKey.text.trim();
          await saveConfig(dd);
          widget.onChanged();
          if (mounted) Navigator.pop(context);
        },
        child: _primaryBtn('保存并应用修改'),
      ),
    ];
  }

  List<Widget> _feeTab() {
    final dd = widget.dd;
    return [
      Text('费率预设：买入/卖出时点选一套，按对应券商费率自动估算手续费。', style: sans(12, color: C.inkLight, h: 1.5)),
      const SizedBox(height: 8),
      for (final p in dd.presets)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.border)),
          child: Row(children: [
            Expanded(child: Text(p.name, style: sans(14, w: FontWeight.w600))),
            if (p.builtIn) Text('内置', style: sans(11, color: C.inkLight)),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () async {
                await showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: C.card,
                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
                  builder: (ctx2) => _PresetEditorSheet(dd: dd, preset: p, onChanged: () => setState(() {})),
                );
                widget.onChanged();
                if (mounted) setState(() {});
              },
              child: Text('编辑 ›', style: sans(12.5, w: FontWeight.w600, color: C.accent)),
            ),
          ]),
        ),
      GestureDetector(
        onTap: () async {
          final np = FeePreset(id: 'p${DateTime.now().millisecondsSinceEpoch}', name: '', fees: FeeSchedule());
          await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: C.card,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
            builder: (ctx2) => _PresetEditorSheet(dd: dd, preset: np, isNew: true, onChanged: () => setState(() {})),
          );
          widget.onChanged();
          if (mounted) setState(() {});
        },
        child: _primaryBtn('＋ 添加预设'),
      ),
    ];
  }

  List<Widget> _dataTab() {
    return const [_ImportExportPanel()];
  }
}

// =====================================================================
// 费率预设编辑
// =====================================================================
class _PresetEditorSheet extends StatefulWidget {
  final LedgerData dd;
  final FeePreset preset;
  final bool isNew;
  final VoidCallback onChanged;
  const _PresetEditorSheet({required this.dd, required this.preset, this.isNew = false, required this.onChanged});
  @override
  State<_PresetEditorSheet> createState() => _PresetEditorSheetState();
}

class _PresetEditorSheetState extends State<_PresetEditorSheet> {
  late TextEditingController fName;
  final Map<String, TextEditingController> ctrls = {};

  static const fields = [
    ['commissionPerShare', '每股佣金'],
    ['minCommission', '单笔保底'],
    ['platformPerShare', '每股平台费'],
    ['minPlatform', '平台保底'],
    ['maxPercentRatio', '单项最高收费比率(0.005=0.5%)'],
    ['settlementPerShare', '交收费(每股)'],
    ['auditPerShare', '审计费(每股)'],
    ['secRate', 'SEC规费(卖出)'],
    ['minSec', 'SEC保底'],
    ['tafPerShare', 'TAF活动费(每股, 卖出)'],
    ['minTaf', 'TAF保底'],
    ['maxTaf', 'TAF最高限额'],
  ];

  @override
  void initState() {
    super.initState();
    fName = TextEditingController(text: widget.preset.name);
    final j = widget.preset.fees.toJson();
    for (final f in fields) {
      ctrls[f[0]] = TextEditingController(text: '${j[f[0]] ?? 0}');
    }
  }

  FeeSchedule collect() {
    double v(String k) => double.tryParse(ctrls[k]?.text.trim() ?? '') ?? 0;
    return FeeSchedule()
      ..commissionPerShare = v('commissionPerShare')
      ..minCommission = v('minCommission')
      ..platformPerShare = v('platformPerShare')
      ..minPlatform = v('minPlatform')
      ..maxPercentRatio = v('maxPercentRatio')
      ..settlementPerShare = v('settlementPerShare')
      ..auditPerShare = v('auditPerShare')
      ..secRate = v('secRate')
      ..minSec = v('minSec')
      ..tafPerShare = v('tafPerShare')
      ..minTaf = v('minTaf')
      ..maxTaf = v('maxTaf');
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.86),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.isNew ? '新建预设' : '编辑预设', style: serif(17, w: FontWeight.w700)),
              const SizedBox(height: 10),
              Text('预设名称', style: sans(11, color: C.inkLight)),
              TextFormField(controller: fName, style: sans(14), decoration: const InputDecoration(isDense: true, border: UnderlineInputBorder(borderSide: BorderSide(color: C.border)))),
              const SizedBox(height: 10),
              for (final f in fields) ...[
                Text(f[1], style: sans(11, color: C.inkLight)),
                TextFormField(
                  controller: ctrls[f[0]],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: sans(13.5),
                  decoration: const InputDecoration(isDense: true, border: UnderlineInputBorder(borderSide: BorderSide(color: C.border))),
                ),
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () async {
                      final name = fName.text.trim();
                      if (name.isEmpty) return;
                      if (widget.isNew) {
                        widget.dd.presets.add(FeePreset(id: widget.preset.id, name: name, fees: collect()));
                      } else {
                        widget.preset.name = name;
                        widget.preset.fees = collect();
                      }
                      await savePresets(widget.dd.presets);
                      widget.onChanged();
                      if (mounted) Navigator.pop(context);
                    },
                    child: _primaryBtn('保存预设'),
                  ),
                ),
                const SizedBox(width: 8),
                if (!widget.isNew && !widget.preset.builtIn)
                  GestureDetector(
                    onTap: () async {
                      final used = widget.dd.holdings.any((h) => h.lots.any((l) => l.presetId == widget.preset.id));
                      if (used) return;
                      widget.dd.presets.removeWhere((p) => p.id == widget.preset.id);
                      await savePresets(widget.dd.presets);
                      widget.onChanged();
                      if (mounted) Navigator.pop(context);
                    },
                    child: _ghostBtn('删除'),
                  ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// 数据导入导出（粘贴 JSON）
// =====================================================================
class _ImportExportPanel extends StatefulWidget {
  const _ImportExportPanel();
  @override
  State<_ImportExportPanel> createState() => _ImportExportPanelState();
}

class _ImportExportPanelState extends State<_ImportExportPanel> {
  final ctrl = TextEditingController();
  String msg = '';
  bool ok = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('导出（备份用）', style: sans(11, color: C.inkLight)),
        const SizedBox(height: 4),
        GestureDetector(
          onTap: () async {
            final dd = await loadLedger();
            await Clipboard.setData(ClipboardData(text: exportLedgerJson(dd)));
            if (mounted) setState(() {
              msg = '已复制当前台账 JSON 到剪贴板';
              ok = true;
            });
          },
          child: _ghostBtn('复制导出 JSON'),
        ),
        const SizedBox(height: 14),
        Text('导入（粘贴旧 App 的 JSON：{"appHoldingsV5.1": [...], "appRealizedHistoryV5.2": [...], ...}）', style: sans(11, color: C.inkLight, h: 1.5)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          maxLines: 5,
          style: mono(11.5),
          decoration: const InputDecoration(
            isDense: true,
            hintText: '在这里粘贴 JSON…',
            border: OutlineInputBorder(borderSide: BorderSide(color: C.border)),
          ),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: () async {
            final data = await Clipboard.getData('text/plain');
            final t = data?.text ?? '';
            if (!mounted) return;
            if (t.trim().isEmpty) {
              setState(() {
                msg = '剪贴板里没有文本';
                ok = false;
              });
              return;
            }
            ctrl.text = t;
            setState(() {});
          },
          child: _ghostBtn('从剪贴板粘贴'),
        ),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () async {
            final dd = await loadLedger();
            final err = await importLedger(dd, ctrl.text);
            if (!mounted) return;
            setState(() {
              msg = err ?? '导入成功';
              ok = err == null;
            });
          },
          child: _primaryBtn('导入台账数据'),
        ),
        if (msg.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(msg, style: sans(12.5, color: ok ? C.down : C.up)),
          ),
      ],
    );
  }
}

// =====================================================================
// 小部件
// =====================================================================
Widget _sheetField(String label, TextEditingController c, {ValueChanged<String>? onChanged, bool enabled = true}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: sans(11, color: C.inkLight)),
        TextFormField(
          controller: c,
          enabled: enabled,
          onChanged: onChanged,
          style: sans(14),
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 6),
            enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: C.border)),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: C.accent)),
          ),
        ),
      ],
    );

Widget _chip(String text, {bool active = false, VoidCallback? onTap}) => GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: active ? C.accent : C.bgSec, borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: sans(12, w: FontWeight.w600, color: active ? Colors.white : C.inkSec)),
      ),
    );

Widget _primaryBtn(String text) => Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: sans(13.5, w: FontWeight.w700, color: Colors.white)),
    );

Widget _ghostBtn(String text) => Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
      decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: sans(13, w: FontWeight.w600, color: C.inkSec)),
    );

String _nowSellStamp() {
  final d = DateTime.now();
  String p(int n) => n.toString().padLeft(2, '0');
  return '${p(d.month)}/${p(d.day)} ${p(d.hour)}:${p(d.minute)}';
}

String _nowBuyInput() {
  final d = DateTime.now();
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)}T${p(d.hour)}:${p(d.minute)}';
}
