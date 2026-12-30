/// 投资台账页面（移植 ALLABOUTMONEY）——还原旧 App 的 slate 风格 UI
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'theme.dart'; // 只为复用 sans() 字体函数
import 'fab.dart';
import 'ledger_model.dart';
import 'ledger_store.dart';

// ---- 旧 App（tailwind slate）配色 ----
const lBg = Color(0xFFF1F5F9);
const lCard = Colors.white;
const lBorder = Color(0xFFE2E8F0);
const lInk = Color(0xFF1E293B);
const l700 = Color(0xFF334155);
const l600 = Color(0xFF475569);
const l500 = Color(0xFF64748B);
const l400 = Color(0xFF94A3B8);
const l300 = Color(0xFFCBD5E1);
const l200 = Color(0xFFE2E8F0);
const l100 = Color(0xFFF1F5F9);
const l50 = Color(0xFFF8FAFC);
const lEmerald = Color(0xFF059669);
const lRose = Color(0xFFE11D48);
const lRoseLight = Color(0xFFF43F5E);
const lBlue = Color(0xFF2563EB);
const lRed = Color(0xFFEF4444);
const lOrange = Color(0xFFF97316);
const lIndigo = Color(0xFF4F46E5);
const lIndigo50 = Color(0xFFEEF2FF);
const lIndigo200 = Color(0xFFC7D2FE);

class LedgerPage extends StatefulWidget {
  final VoidCallback? onOpenChat; // 右下角 AI 问答按钮（由主页传入，打开整份报告问答）
  const LedgerPage({super.key, this.onOpenChat});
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
      return Container(color: lBg, child: const Center(child: CircularProgressIndicator(color: lInk)));
    }
    return Container(
      color: lBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _topBar(dd),
          Expanded(child: tab == 0 ? _ledgerTab(dd) : (tab == 1 ? _historyTab(dd) : _rebalanceTab(dd))),
        ],
      ),
    );
  }

  // ---------- 顶栏（旧 App：白底 + 中间分段 tab + 右侧齿轮）----------
  Widget _topBar(LedgerData dd) {
    final totalPercent = dd.rebAssets.fold<double>(0, (s, a) => s + (a.targetPercent ?? 0));
    final warn = dd.rebAssets.isNotEmpty && (totalPercent - 100).abs() > 0.01;
    Widget seg(int i, String label, {bool dot = false}) {
      final active = tab == i;
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => tab = i),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              color: active ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              boxShadow: active ? const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))] : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(label, style: sans(13, w: FontWeight.w700, color: active ? lInk : l500)),
                if (dot)
                  Positioned(
                    right: 6,
                    top: 0,
                    child: Container(width: 6, height: 6, decoration: const BoxDecoration(color: lRed, shape: BoxShape.circle)),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Color(0x0F000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      child: Row(
        children: [
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: l100, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [seg(0, '台账'), seg(1, '统计'), seg(2, '调仓', dot: warn)],
              ),
            ),
          ),
          IconButton(
            tooltip: '系统设置',
            onPressed: () => _openSettingsSheet(dd),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.settings_outlined, color: l500, size: 22),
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
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 120),
          children: [
            if (vis.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 60),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(color: l200, shape: BoxShape.circle),
                      child: const Icon(Icons.inbox_outlined, size: 32, color: l400),
                    ),
                    const SizedBox(height: 16),
                    Text('无持仓记录', style: sans(14, w: FontWeight.w500, color: l500)),
                    const SizedBox(height: 4),
                    Text('点击右下角添加建仓批次', style: sans(13, color: l400)),
                  ],
                ),
              ),
            for (final h in vis) _holdingCard(dd, h),
          ],
        ),
        // 右下角两个圆形按钮：货币切换 + 新增批次（整体上移，给下方 AI 按钮让位）
        Positioned(
          right: 16,
          bottom: 96,
          child: Column(
            children: [
              GestureDetector(
                onTap: () {
                  setState(() => dd.currency = dd.currency == 'USD' ? 'HKD' : 'USD');
                  saveCurrency(dd.currency);
                },
                child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: lInk,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
                  ),
                  child: Text(dd.currency, style: sans(13, w: FontWeight.w900, color: Colors.white)),
                ),
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () => _openLotSheet(dd, ticker: ''),
                child: Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: lInk,
                    shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 26),
                ),
              ),
            ],
          ),
        ),
        if (widget.onOpenChat != null)
          Positioned(
            right: 16,
            bottom: 16,
            child: ChatFab(onTap: widget.onOpenChat!),
          ),
      ],
    );
  }

  Widget _holdingCard(LedgerData dd, Holding h) {
    final open = _expanded.contains(h.ticker);
    final cost = h.costPrice;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: lCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: lBorder),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 3, offset: Offset(0, 1))],
      ),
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
              child: Container(
                decoration: const BoxDecoration(
                  border: Border(left: BorderSide(color: lInk, width: 6)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(h.ticker, style: sans(24, w: FontWeight.w900, color: lInk, h: 1.1)),
                          const SizedBox(height: 4),
                          Text.rich(
                            TextSpan(
                              style: sans(13.5, w: FontWeight.w500, color: l500),
                              children: [
                                const TextSpan(text: '总持有: '),
                                TextSpan(text: _qty(h.pos.qty), style: sans(13.5, w: FontWeight.w700, color: lInk)),
                                const TextSpan(text: ' 股'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('摊薄成本价', style: sans(11.5, w: FontWeight.w500, color: l500)),
                        const SizedBox(height: 2),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2, right: 2),
                              child: Text(dd.currency, style: sans(10, w: FontWeight.w900, color: l400)),
                            ),
                            Text(
                              cost == null ? '—' : dd.fmtAmount(cost, signed: true),
                              style: sans(20, w: FontWeight.w700, color: lInk, h: 1.1).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _openLotSheet(dd, ticker: h.ticker),
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: l100,
                          shape: BoxShape.circle,
                          border: Border.all(color: lBorder),
                        ),
                        child: const Icon(Icons.add, size: 18, color: l500),
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 300),
                      child: const Icon(Icons.keyboard_arrow_down, size: 22, color: l400),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (open)
            Container(
              decoration: const BoxDecoration(
                color: l50,
                border: Border(top: BorderSide(color: l100)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < h.lots.length; i++) _lotCard(dd, h, i),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _openSellSheet(dd, h),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: lEmerald,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 4, offset: Offset(0, 2))],
                              ),
                              child: Text('卖出结算', style: sans(14, w: FontWeight.w700, color: Colors.white)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _openCalcSheet(dd, h),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: lBlue,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 4, offset: Offset(0, 2))],
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.trending_up, size: 18, color: Colors.white),
                                  const SizedBox(width: 4),
                                  Text('测算目标卖出价', style: sans(14, w: FontWeight.w700, color: Colors.white)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _lotCard(LedgerData dd, Holding h, int idx) {
    final l = h.lots[idx];
    final bd = l.feeBreakdown;
    Widget bdCell(String label, String v) => Expanded(
          child: Text('$label: $v', style: sans(11, w: FontWeight.w500, color: l500)),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: lBorder),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: l200, borderRadius: BorderRadius.circular(4)),
                      child: Text('批次 ${idx + 1}', style: sans(12, w: FontWeight.w700, color: l600)),
                    ),
                    const SizedBox(height: 4),
                    Text('${_qty(l.quantity)} 股 @ ${dd.fmtMoney(l.buyPrice)}', style: sans(14, w: FontWeight.w700, color: lInk)),
                    const SizedBox(height: 2),
                    Text(
                      l.buyDate == null || l.buyDate!.isEmpty ? '买入时间未记录' : '买入 ${_buyStamp(l.buyDate)}',
                      style: sans(11, w: FontWeight.w500, color: l.buyDate == null || l.buyDate!.isEmpty ? l400 : l500),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('总买入费', style: sans(12, w: FontWeight.w500, color: l500)),
                  Text(dd.fmtMoney(l.buyFee), style: sans(14, w: FontWeight.w700, color: l700)),
                ],
              ),
            ],
          ),
          if (bd != null)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: l50, borderRadius: BorderRadius.circular(4)),
              child: Column(
                children: [
                  Row(children: [
                    bdCell('佣金', dd.fmtMoney(dnum(bd['commission']))),
                    bdCell('平台', dd.fmtMoney(dnum(bd['platform']))),
                  ]),
                  const SizedBox(height: 4),
                  Row(children: [
                    bdCell('交收', dd.fmtMoney(dnum(bd['settlement']))),
                    bdCell('审计', dd.fmtMoney(dnum(bd['audit']))),
                  ]),
                ],
              ),
            ),
          if (bd == null && l.isManualFee)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: const Color(0xFFFFF7ED), borderRadius: BorderRadius.circular(4)),
              child: Text('★ 手动覆盖/旧系统数据', style: sans(11, w: FontWeight.w600, color: lOrange)),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.only(top: 12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: l100))),
            child: Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => _openLotSheet(dd, ticker: h.ticker, editIdx: idx),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: l100, borderRadius: BorderRadius.circular(8)),
                      child: Text('修改', style: sans(12, w: FontWeight.w700, color: l500)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GestureDetector(
                    onTap: () => _deleteLot(dd, h, idx),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(8)),
                      child: Text('删除', style: sans(12, w: FontWeight.w700, color: lRed)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Tab 2 统计 ----------
  Widget _historyTab(LedgerData dd) {
    final total = dd.historyTotalPnlUsd; // 始终 USD；显示时由 fmtAmount 折算一次
    final pos = total >= 0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 120),
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: pos ? lEmerald : lRose,
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 6))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('已实现累计总盈亏', style: sans(12, w: FontWeight.w700, color: Colors.white.withValues(alpha: 0.8))),
                        const SizedBox(height: 4),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(total > 0 ? '+' : (total < 0 ? '-' : ''), style: sans(30, w: FontWeight.w900, color: Colors.white, h: 1.0, ls: -0.5)),
                            Padding(
                              padding: const EdgeInsets.only(top: 4, left: 2, right: 2),
                              child: Text(dd.currency, style: sans(14, w: FontWeight.w900, color: Colors.white.withValues(alpha: 0.7))),
                            ),
                            Text(
                              dd.fmtAmount(total.abs()),
                              style: sans(30, w: FontWeight.w900, color: Colors.white, h: 1.0, ls: -0.5).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
                    child: Row(
                      children: [
                        for (final cur in ['USD', 'HKD'])
                          GestureDetector(
                            onTap: () {
                              setState(() => dd.currency = cur);
                              saveCurrency(cur);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: dd.currency == cur ? Colors.white : Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(cur, style: sans(12, w: FontWeight.w700, color: dd.currency == cur ? lInk : Colors.white)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.info_outline, size: 12, color: Colors.white70),
                  const SizedBox(width: 4),
                  Expanded(child: Text('统计已包含双向手续费折算。HKD 按当前设定汇率折算。', style: sans(11, color: Colors.white.withValues(alpha: 0.7)))),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Text('平仓历史明细', style: sans(14, w: FontWeight.w900, color: l700))),
            Text('${dd.history.length} 笔记录', style: sans(12, w: FontWeight.w700, color: l400)),
          ],
        ),
        const SizedBox(height: 12),
        if (dd.history.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Center(child: Text('暂无已平仓的交易统计', style: sans(13, color: l400))),
          ),
        for (final r in dd.history) _historyCard(dd, r),
      ],
    );
  }

  Widget _historyCard(LedgerData dd, RealizedRecord r) {
    final pnl = r.netProfit;
    final cost = r.costAtSell ?? r.buyPrice;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: lCard,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: lBorder),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(r.ticker, style: sans(18, w: FontWeight.w900, color: lInk)),
              const Spacer(),
              Text(dd.fmtMoney(pnl, plus: true), style: sans(14, w: FontWeight.w700, color: pnl >= 0 ? lEmerald : lRoseLight)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: r.buyDate != null ? l100 : l50,
                  borderRadius: BorderRadius.circular(4),
                  border: r.buyDate != null ? null : Border.all(color: lBorder),
                ),
                child: Text('买 ${_buyStamp(r.buyDate)}', style: sans(10, w: FontWeight.w500, color: r.buyDate != null ? l500 : l400)),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: l100, borderRadius: BorderRadius.circular(4)),
                child: Text('卖 ${r.date}', style: sans(10, w: FontWeight.w500, color: l500)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: l50, borderRadius: BorderRadius.circular(8), border: Border.all(color: l100)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Text.rich(TextSpan(style: sans(13, color: l500), children: [
                  const TextSpan(text: '成本: '),
                  TextSpan(text: dd.fmtMoney(cost), style: sans(13, w: FontWeight.w700, color: lInk)),
                ])),
                Text('|', style: sans(13, color: l300)),
                Text.rich(TextSpan(style: sans(13, color: l500), children: [
                  const TextSpan(text: '卖出: '),
                  TextSpan(text: dd.fmtMoney(r.sellPrice), style: sans(13, w: FontWeight.w700, color: lInk)),
                ])),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: Text.rich(TextSpan(style: sans(12, color: l500), children: [
                const TextSpan(text: '卖出数量: '),
                TextSpan(text: '${_qty(r.qty)} 股', style: sans(12, w: FontWeight.w700, color: l700)),
              ]))),
              Text.rich(TextSpan(style: sans(12, color: l500), children: [
                const TextSpan(text: '卖出费: '),
                TextSpan(text: dd.fmtMoney(r.sellFeeStr), style: sans(12, w: FontWeight.w700, color: l700)),
              ])),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: Text.rich(TextSpan(style: sans(12, color: l500), children: [
                const TextSpan(text: '分摊买入费: '),
                TextSpan(text: dd.fmtMoney(r.buyFeeAllocated > 0 ? r.buyFeeAllocated : r.buyFeeStr), style: sans(12, w: FontWeight.w700, color: l700)),
              ]))),
            ],
          ),
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.only(top: 6),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: l100))),
            child: Row(
              children: [
                Text('卖出所得:', style: sans(12, w: FontWeight.w700, color: l500)),
                const Spacer(),
                Text(dd.fmtMoney(r.buyPrincipalStr + r.netProfit), style: sans(12, w: FontWeight.w700, color: lInk)),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => _openHistoryEditSheet(dd, r),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: l50, borderRadius: BorderRadius.circular(8), border: Border.all(color: lBorder)),
                    child: Text('修正', style: sans(12, w: FontWeight.w700, color: l500)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  onTap: () => _deleteHistory(dd, r),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFFEE2E2))),
                    child: Text('删除', style: sans(12, w: FontWeight.w700, color: lRed)),
                  ),
                ),
              ),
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
    final bad = dd.rebAssets.isNotEmpty && (totalPercent - 100).abs() > 0.01;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 6))],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned(
                  right: -16,
                  top: -16,
                  child: Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.05), shape: BoxShape.circle),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('当前持仓总市值', style: sans(12, w: FontWeight.w700, color: const Color(0xFFCBD5E1))),
                                const SizedBox(height: 4),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3, right: 2),
                                      child: Text(dd.currency, style: sans(13, w: FontWeight.w900, color: l400, h: 1.0)),
                                    ),
                                    Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          dd.fmtAmount(totalCurrent),
                                          style: sans(28, w: FontWeight.w900, color: Colors.white, h: 1.0, ls: -0.5)
                                              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('重分配目标总额', style: sans(12, w: FontWeight.w700, color: const Color(0xFFA5B4FC))),
                              const SizedBox(height: 4),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2, right: 2),
                                    child: Text(dd.currency, style: sans(11, w: FontWeight.w900, color: const Color(0xCCA5B4FC))),
                                  ),
                                  Text(
                                    dd.fmtAmount(totalTarget),
                                    style: sans(19, w: FontWeight.w700, color: const Color(0xFFE0E7FF)).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0x800F172A),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0x80334155)),
                        ),
                        child: Row(
                          children: [
                            Text.rich(
                              TextSpan(style: sans(13, w: FontWeight.w700, color: const Color(0xFFCBD5E1)), children: const [
                                TextSpan(text: '增/减资金池 '),
                                TextSpan(text: '(USD)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w400, color: l400)),
                              ]),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                key: ValueKey('funds-${dd.rebFunds}'),
                                initialValue: dd.rebFunds == null ? '' : _trimNum(dd.rebFunds!),
                                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                                textAlign: TextAlign.right,
                                style: sans(18, w: FontWeight.w700, color: Colors.white),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  hintText: '追加金额',
                                  hintStyle: TextStyle(color: Color(0xFF475569), fontSize: 15, fontWeight: FontWeight.w600),
                                  contentPadding: EdgeInsets.only(bottom: 4),
                                  border: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF475569), width: 2)),
                                  enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF475569), width: 2)),
                                  focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF818CF8), width: 2)),
                                ),
                                onChanged: (v) {
                                  setState(() => dd.rebFunds = double.tryParse(v.trim()));
                                  saveReb(dd);
                                },
                              ),
                            ),
                            if (dd.rebFunds != null && dd.rebFunds != 0)
                              GestureDetector(
                                onTap: () {
                                  setState(() => dd.rebFunds = null);
                                  saveReb(dd);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Text('清零', style: sans(10, color: l400)),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (bad) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF1F2),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFFECDD3)),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 1, right: 8),
                                child: Icon(Icons.warning_amber_rounded, size: 20, color: Color(0xFFE11D48)),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('目标占比合计异常：${totalPercent.toStringAsFixed(1)}%', style: sans(13.5, w: FontWeight.w700, color: const Color(0xFFE11D48))),
                                    const SizedBox(height: 2),
                                    Text('须严格等于100%才能获得精准调仓金额建议。', style: sans(11.5, color: const Color(0xCCE11D48))),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
            children: [
              if (dd.rebAssets.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: lBorder),
                  ),
                  child: Column(
                    children: [
                      Text('计算器内暂无资产', style: sans(14, w: FontWeight.w500, color: l400)),
                      const SizedBox(height: 8),
                      Text('请点击下方按钮一键导入或手动新增', style: sans(12, color: l400)),
                    ],
                  ),
                ),
              for (final a in dd.rebAssets) _rebCard(dd, a, totalTarget),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        final a = RebAsset(id: (DateTime.now().millisecondsSinceEpoch + dd.rebAssets.length).toDouble(), ticker: '');
                        setState(() => dd.rebAssets.add(a));
                        saveReb(dd);
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: lBorder)),
                        child: Text('＋ 手动新增标的', style: sans(13, w: FontWeight.w700, color: l600)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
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
                            dd.rebAssets.add(RebAsset(
                              id: (DateTime.now().millisecondsSinceEpoch + dd.rebAssets.length).toDouble(),
                              ticker: h.ticker,
                              isImported: true,
                              qty: h.pos.qty,
                            ));
                          }
                        }
                        _rc.clear();
                        saveReb(dd);
                        setState(() {});
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(color: lIndigo50, borderRadius: BorderRadius.circular(12), border: Border.all(color: lIndigo200)),
                        child: Text('同步台账持仓', style: sans(13, w: FontWeight.w700, color: lIndigo)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: const Color(0x80E2E8F0), borderRadius: BorderRadius.circular(12)),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () async {
                          await saveReb(dd);
                          _toast('配置已在本地安全缓存');
                        },
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(color: lInk, borderRadius: BorderRadius.circular(8)),
                          child: Text('💾 存为本地配置', style: sans(12, w: FontWeight.w700, color: Colors.white)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          dd.rebAssets.clear();
                          dd.rebFunds = null;
                        });
                        _rc.clear();
                        saveReb(dd);
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: lBorder)),
                        child: Text('清空缓存', style: sans(12, w: FontWeight.w700, color: l500)),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  final Map<String, TextEditingController> _rc = {};
  TextEditingController _rcFor(String k, String initial) {
    final c = _rc.putIfAbsent(k, () => TextEditingController(text: initial));
    return c;
  }

  Widget _rebCard(LedgerData dd, RebAsset a, double totalTarget) {
    final curVal = (a.qty ?? 0) * (a.currentPrice ?? 0);
    final targetVal = totalTarget * ((a.targetPercent ?? 0) / 100);
    final diff = targetVal - curVal;
    final id = a.id.toString();
    Widget lbl(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(t, style: sans(11, w: FontWeight.w700, color: l400)),
        );
    Widget field(String key, double? v, {required bool indigo, bool readonly = false, required ValueChanged<String> onC, String placeholder = '0'}) {
      final ctl = _rcFor('$id|$key', v == null ? '' : _trimNum(v));
      return TextFormField(
        controller: ctl,
        readOnly: readonly,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: sans(14, w: FontWeight.w700, color: indigo ? const Color(0xFF4338CA) : (readonly ? l500 : l700)),
        decoration: InputDecoration(
          isDense: true,
          hintText: placeholder,
          hintStyle: sans(13, color: l400),
          filled: true,
          fillColor: indigo ? lIndigo50 : (readonly ? const Color(0x80F1F5F9) : l50),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: indigo ? lIndigo200 : lBorder)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF818CF8), width: 1.5)),
        ),
        onChanged: onC,
      );
    }

    String diffLabel = diff > 0.01 ? '需加仓' : (diff < -0.01 ? '需减仓' : '调整建议');
    Color diffColor = diff > 0.01 ? const Color(0xFF4F46E5) : (diff < -0.01 ? lRoseLight : l400);

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: lBorder),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 2, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (a.isImported)
                Expanded(
                  child: Text(
                    a.ticker.toUpperCase(),
                    style: sans(18, w: FontWeight.w900, color: lInk),
                  ),
                )
              else
                SizedBox(
                  width: 128,
                  child: TextFormField(
                    controller: _rcFor('$id|ticker', a.ticker),
                    textCapitalization: TextCapitalization.characters,
                    style: sans(13.5, w: FontWeight.w700, color: l700),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: '资产名称/代码',
                      hintStyle: sans(12.5, color: l400),
                      filled: true,
                      fillColor: l50,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: lBorder)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF818CF8), width: 1.5)),
                    ),
                    onChanged: (v) {
                      a.ticker = v.trim().toUpperCase();
                      saveReb(dd);
                    },
                  ),
                ),
              const Spacer(),
              GestureDetector(
                onTap: () {
                  _rc.removeWhere((k, c) {
                    if (k.startsWith('$id|')) {
                      c.dispose();
                      return true;
                    }
                    return false;
                  });
                  setState(() => dd.rebAssets.remove(a));
                  saveReb(dd);
                },
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.close, size: 20, color: l300),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  lbl('当前数量/股'),
                  field('qty', a.qty, indigo: false, readonly: a.isImported, onC: (v) {
                    a.qty = double.tryParse(v.trim());
                    saveReb(dd);
                    setState(() {});
                  }),
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  lbl('今日股价 (USD)'),
                  field('price', a.currentPrice, indigo: true, placeholder: '必填', onC: (v) {
                    a.currentPrice = double.tryParse(v.trim());
                    saveReb(dd);
                    setState(() {});
                  }),
                ]),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  lbl('目标占比 (%)'),
                  field('pct', a.targetPercent, indigo: false, onC: (v) {
                    a.targetPercent = double.tryParse(v.trim());
                    saveReb(dd);
                    setState(() {});
                  }),
                ]),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: l50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: l100),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('当前市值', style: sans(10, w: FontWeight.w500, color: l500)),
                      Text(dd.fmtAmount(curVal), style: sans(13.5, w: FontWeight.w700, color: l700)),
                    ],
                  ),
                ),
                Container(
                  width: 1,
                  height: 30,
                  color: lBorder,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(diffLabel, style: sans(10, w: FontWeight.w500, color: l500)),
                      if (diff.abs() > 0.01)
                        Text(
                          '${diff > 0 ? '+' : '-'}${dd.fmtAmount(diff.abs())}',
                          style: sans(13.5, w: FontWeight.w900, color: diffColor),
                        )
                      else
                        Text('✅ 无需调整', style: sans(13.5, w: FontWeight.w900, color: l400)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 旧 App 风格输入框（slate-50 底 + slate-200 边 + 圆角 12）
  InputDecoration sDec(String hint) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: sans(12, color: l400),
        filled: true,
        fillColor: l50,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: lBorder)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: lInk, width: 1.5)),
      );

  /// 旧 App 风格按钮
  Widget sBtn(String text, {VoidCallback? onTap, Color color = Colors.white, Color bg = lInk}) => GestureDetector(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
          child: Text(text, style: sans(13, w: FontWeight.w700, color: color)),
        ),
      );

  String _qty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
  String _trimNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  String _buyStamp(String? v) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})').firstMatch(v ?? '');
    return m == null ? '未记录' : '${m.group(2)}/${m.group(3)} ${m.group(4)}:${m.group(5)}';
  }

  void _toast(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(s, style: sans(13, color: Colors.white)),
      backgroundColor: lInk,
      behavior: SnackBarBehavior.floating,
    ));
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
    final fp = m4(h.pos.feePool - lot.buyFee);
    h.pos.feePool = fp < 0 ? 0 : fp;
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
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
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(editing ? '修改批次' : (ticker.isEmpty ? '记录新买入批次' : '追加 $ticker 批次'), style: sans(20, w: FontWeight.w800, color: lInk))),
                      GestureDetector(
                        onTap: () => Navigator.pop(ctx),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: const BoxDecoration(color: l100, shape: BoxShape.circle),
                          child: const Icon(Icons.close, size: 18, color: l400),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  sField('股票代码', fTicker, hint: '例如：AAPL', enabled: !editing && ticker.isEmpty, upper: true, onChanged: (_) => setSheet(() {})),
                  const SizedBox(height: 14),
                  sField('买入时间（YYYY-MM-DDTHH:mm，可留空）', fDate),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: sField('买入单价 (USD)', fPrice, hint: '0.00', onChanged: (_) {
                        recalc();
                        setSheet(() {});
                      })),
                      const SizedBox(width: 12),
                      Expanded(child: sField('买入股数', fQty, hint: '0', onChanged: (_) {
                        recalc();
                        setSheet(() {});
                      })),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text('总计买入手续费', style: sans(13, w: FontWeight.w700, color: l600)),
                      const SizedBox(width: 6),
                      Text('(USD)', style: sans(10, color: l400)),
                      const Spacer(),
                      Text(breakdown != null ? '系统估算' : '手动干预数值', style: sans(12, color: breakdown != null ? lIndigo : lOrange)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text('点选下方费率预设自动算费，或直接手动填写', style: sans(11.5, w: FontWeight.w500, color: l400)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in dd.presets) _presetChip(p.name, presetId == p.id, () {
                        presetId = p.id;
                        manual = false;
                        recalc();
                        setSheet(() {});
                      }),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: fFee,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: sans(15, w: FontWeight.w700, color: const Color(0xFF4338CA)),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: lIndigo50,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lIndigo200)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lIndigo, width: 1.5)),
                    ),
                    onChanged: (_) {
                      final sys = calcBrokerFees('buy', double.tryParse(fPrice.text) ?? 0, double.tryParse(fQty.text) ?? 0, dd.feesOf(presetId)).total;
                      final cur = double.tryParse(fFee.text.trim()) ?? 0;
                      if ((cur - sys).abs() > 0.02) {
                        breakdown = null;
                        manual = true;
                        presetId = null;
                      }
                      setSheet(() {});
                    },
                  ),
                  if (breakdown != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 12, runSpacing: 4, children: [
                        Text('↳ 佣金: ${dnum(breakdown!['commission']).toStringAsFixed(2)}', style: sans(12, color: l500)),
                        Text('↳ 平台费: ${dnum(breakdown!['platform']).toStringAsFixed(2)}', style: sans(12, color: l500)),
                        Text('↳ 交收: ${dnum(breakdown!['settlement']).toStringAsFixed(2)}', style: sans(12, color: l500)),
                        Text('↳ 审计: ${dnum(breakdown!['audit']).toStringAsFixed(4)}', style: sans(12, color: l500)),
                      ]),
                    ),
                  if (manual && breakdown == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('★ 手动覆盖数值', style: sans(11.5, w: FontWeight.w600, color: lOrange)),
                    ),
                  const SizedBox(height: 18),
                  GestureDetector(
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
                          final p0 = Pos()
                            ..qty = lot.quantity
                            ..buyAmount = m4(lot.buyPrice * lot.quantity)
                            ..feePool = m4(lot.buyFee);
                          dd.holdings.insert(0, Holding(ticker: code, lots: [lot], pos: p0));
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
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      decoration: BoxDecoration(color: lInk, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 10, offset: Offset(0, 4))]),
                      child: Text('保存批次入账', style: sans(15, w: FontWeight.w700, color: Colors.white)),
                    ),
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${h.ticker} 测算目标卖出价', style: sans(20, w: FontWeight.w800, color: lInk)),
                const SizedBox(height: 12),
                sField('计划卖出的股数（成本按摊薄成本价核算）', fQty),
                const SizedBox(height: 12),
                Row(children: [
                  _presetChip('按收益率 %', byPercent, () => setSheet(() => byPercent = true)),
                  const SizedBox(width: 8),
                  _presetChip('按固定金额', !byPercent, () => setSheet(() => byPercent = false)),
                  if (!byPercent) ...[
                    const SizedBox(width: 8),
                    _presetChip(inHkd ? 'HKD' : 'USD', false, () => setSheet(() => inHkd = !inHkd)),
                  ],
                ]),
                const SizedBox(height: 12),
                sField(byPercent ? '目标收益率 (%)' : '目标净利（${inHkd ? 'HKD' : 'USD'}）', fTarget, hint: '0'),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final p in dd.presets) _presetChip(p.name, presetId == p.id, () => setSheet(() => presetId = p.id)),
                ]),
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: () {
                    final qty = double.tryParse(fQty.text.trim()) ?? 0;
                    final tv = double.tryParse(fTarget.text.trim()) ?? 0;
                    final r = calcTargetSellPrice(h, dd.feesOf(presetId), qty: qty, byPercent: byPercent, target: tv, exchangeRate: dd.exchangeRate, targetInHkd: inHkd);
                    setSheet(() => res = r);
                  },
                  child: sBtn('精准核算卖出挂单价', bg: lBlue),
                ),
                if (res != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: l50, borderRadius: BorderRadius.circular(12), border: Border.all(color: lBorder)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('为达成目标，限价单应挂：', style: sans(12, w: FontWeight.w600, color: l500)),
                        const SizedBox(height: 2),
                        Text('\$${res!.sellPrice.toStringAsFixed(2)} /股', style: sans(26, w: FontWeight.w800, color: lInk)),
                        const SizedBox(height: 8),
                        Text('摊薄成本总额: ${dd.fmtAmount(res!.baseCost)}   分摊买入手续费: ${dd.fmtAmount(res!.buyFee)}', style: sans(12, color: l500)),
                        Text('预估卖出费总计: ${dd.fmtAmount(res!.sellFee)}', style: sans(12, color: l500)),
                        Text('佣金 ${dnum(res!.sellBreakdown['commission']).toStringAsFixed(2)} · 平台 ${dnum(res!.sellBreakdown['platform']).toStringAsFixed(2)} · 证监会 ${dnum(res!.sellBreakdown['sec']).toStringAsFixed(2)} · 活动费 ${dnum(res!.sellBreakdown['taf']).toStringAsFixed(2)} · 交收 ${dnum(res!.sellBreakdown['settlement']).toStringAsFixed(2)} · 审计 ${dnum(res!.sellBreakdown['audit']).toStringAsFixed(4)}', style: sans(11, color: l400, h: 1.6)),
                        const SizedBox(height: 6),
                        Text('扣费后到手纯利: ${dd.fmtMoney(res!.actualNetProfit, plus: true)}', style: sans(15, w: FontWeight.w700, color: res!.actualNetProfit >= 0 ? lEmerald : lRose)),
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        void recalc() {
          final price = double.tryParse(fPrice.text.trim()) ?? 0;
          final qty = double.tryParse(fQty.text.trim()) ?? 0;
          pv = sellPreviewFor(h, dd.feesOf(presetId), price, qty, dd.exchangeRate);
        }

        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('真实卖出结算: ${h.ticker}', style: sans(20, w: FontWeight.w800, color: lInk)),
                const SizedBox(height: 4),
                Text('当前摊薄成本价 ${(h.costPrice ?? 0).toStringAsFixed(2)} · 当前可卖 ${_qty(h.pos.qty)} 股', style: sans(12, w: FontWeight.w500, color: l500)),
                const SizedBox(height: 12),
                sField('成交卖出单价', fPrice, hint: '0.00', onChanged: (_) => setSheet(recalc)),
                const SizedBox(height: 12),
                sField('本次卖出股数', fQty, onChanged: (_) => setSheet(recalc)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final p in dd.presets)
                    _presetChip(p.name, presetId == p.id, () => setSheet(() {
                          presetId = p.id;
                          recalc();
                        })),
                ]),
                if (pv != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: l50, borderRadius: BorderRadius.circular(12), border: Border.all(color: lBorder)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('卖出时摊薄成本价: ${pv!.costPrice.toStringAsFixed(2)} · 成本扣除总额: ${(pv!.buyCostBase + pv!.buyFeeAllocated).toStringAsFixed(2)}', style: sans(12, color: l500)),
                        const SizedBox(height: 4),
                        Text('佣金 ${dnum(pv!.sellBreakdown['commission']).toStringAsFixed(2)} · 平台 ${dnum(pv!.sellBreakdown['platform']).toStringAsFixed(2)} · 证监会 ${dnum(pv!.sellBreakdown['sec']).toStringAsFixed(2)} · 活动费(TAF) ${dnum(pv!.sellBreakdown['taf']).toStringAsFixed(2)} · 交收 ${dnum(pv!.sellBreakdown['settlement']).toStringAsFixed(2)} · 审计 ${dnum(pv!.sellBreakdown['audit']).toStringAsFixed(4)}', style: sans(11, color: l400, h: 1.6)),
                        const SizedBox(height: 4),
                        Text('最终净利预演: ${dd.fmtMoney(pv!.netProfit, plus: true)}', style: sans(15, w: FontWeight.w700, color: pv!.netProfit >= 0 ? lEmerald : lRose)),
                        Text('（HKD ${pv!.netProfitHkd.toStringAsFixed(2)}）', style: sans(11.5, color: l400)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: () {
                    if (pv == null) return;
                    final price = double.tryParse(fPrice.text.trim()) ?? 0;
                    final qty = double.tryParse(fQty.text.trim()) ?? 0;
                    final cost = h.costPrice ?? 0;
                    final buyFeeAllocated = h.pos.qty > 0 ? h.pos.feePool * (qty / h.pos.qty) : 0.0;
                    dd.history.insert(
                      0,
                      RealizedRecord(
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
                      ),
                    );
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
                  child: sBtn('确认卖出并记录统计', bg: lEmerald),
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
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('修正历史统计', style: sans(20, w: FontWeight.w800, color: lInk)),
              const SizedBox(height: 4),
              Text('仅修改此处统计面板的展示数据，不对台账持仓产生二次影响。', style: sans(12, color: l400)),
              const SizedBox(height: 12),
              sField('成本价(USD)', fBuy),
              const SizedBox(height: 12),
              sField('卖出单价(USD)', fSell),
              const SizedBox(height: 12),
              sField('真实最终净利(USD)', fNet),
              const SizedBox(height: 12),
              sField('买入时间（老记录可在此补填）', fDate),
              const SizedBox(height: 16),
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
                child: sBtn('保存修正数据', bg: lInk),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _deleteHistory(LedgerData dd, RealizedRecord r) async {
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

  Future<void> _openSettingsSheet(LedgerData dd) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _LedgerSettingsSheet(dd: dd, onChanged: () => setState(() {})),
    );
    if (mounted) setState(() {});
  }
}

// =====================================================================
// 设置 sheet：汇率 / 费率预设 / 数据导入导出
// =====================================================================
class _LedgerSettingsSheet extends StatefulWidget {
  final LedgerData dd;
  final VoidCallback onChanged;
  const _LedgerSettingsSheet({required this.dd, required this.onChanged});
  @override
  State<_LedgerSettingsSheet> createState() => _LedgerSettingsSheetState();
}

class _LedgerSettingsSheetState extends State<_LedgerSettingsSheet> {
  int tab = 0;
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
        rate = dnum(jsonDecode(r.body)['result']['records'][0]['usd']);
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(child: Text('系统配置中心', style: sans(20, w: FontWeight.w800, color: lInk))),
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(padding: const EdgeInsets.all(4), decoration: const BoxDecoration(color: l100, shape: BoxShape.circle), child: const Icon(Icons.close, size: 18, color: l400)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(children: [
                for (var i = 0; i < 3; i++)
                  Expanded(
                    child: GestureDetector(
                      onTap: () => setState(() => tab = i),
                      child: Container(
                        margin: EdgeInsets.only(right: i < 2 ? 8 : 0),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: tab == i ? lInk : l100, borderRadius: BorderRadius.circular(10)),
                        child: Text(['汇率设置', '费率预设', '导入导出'][i], style: sans(12.5, w: FontWeight.w700, color: tab == i ? Colors.white : l500)),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 16),
              if (tab == 0) ..._rateTab(),
              if (tab == 1) ..._feeTab(),
              if (tab == 2) const _ImportExportPanel(),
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
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Icon(rateSource == val ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 20, color: rateSource == val ? lInk : l300),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: sans(13.5, w: FontWeight.w500, color: l700))),
            ]),
          ),
        );
    return [
      Text('USD 兑 HKD 汇率', style: sans(12, w: FontWeight.w700, color: l500)),
      const SizedBox(height: 4),
      TextFormField(
        controller: fRate,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: sans(18, w: FontWeight.w800, color: lInk),
        decoration: sDecField,
      ),
      const SizedBox(height: 14),
      Text('自动更新数据源', style: sans(12, w: FontWeight.w700, color: l500)),
      const SizedBox(height: 8),
      radio('hkma', '香港金管局 (HKMA) - 官方发布'),
      radio('fawazahmed0', 'Fawazahmed0 (NPM 开源稳定版)'),
      radio('freecurrencyapi', 'FreeCurrencyAPI (需填 Key)'),
      if (rateSource == 'freecurrencyapi') ...[
        TextFormField(controller: fKey, style: sans(13.5, w: FontWeight.w600, color: lInk), decoration: sDecHint('FreeCurrencyAPI Key')),
        const SizedBox(height: 8),
      ],
      const SizedBox(height: 8),
      GestureDetector(
        onTap: fetchStatus == 'loading' ? null : _fetchRate,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFBFDBFE))),
          child: Text(fetchStatus == 'loading' ? '正在联机抓取...' : '智能更新当前实时汇率', style: sans(13.5, w: FontWeight.w700, color: lBlue)),
        ),
      ),
      if (fetchStatus == 'success') Padding(padding: const EdgeInsets.only(top: 8), child: Text('✅ 更新成功并校验通过', style: sans(12.5, w: FontWeight.w600, color: lEmerald))),
      if (fetchStatus == 'error') Padding(padding: const EdgeInsets.only(top: 8), child: Text('获取失败，请稍后重试', style: sans(12.5, w: FontWeight.w600, color: lRed))),
      const SizedBox(height: 14),
      GestureDetector(
        onTap: () async {
          dd.exchangeRate = double.tryParse(fRate.text.trim()) ?? dd.exchangeRate;
          dd.rateSource = rateSource;
          dd.freeCurrencyApiKey = fKey.text.trim();
          await saveConfig(dd);
          widget.onChanged();
          if (mounted) Navigator.pop(context);
        },
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(color: lInk, borderRadius: BorderRadius.circular(12)),
          child: Text('保存并应用修改', style: sans(14, w: FontWeight.w700, color: Colors.white)),
        ),
      ),
    ];
  }

  List<Widget> _feeTab() {
    final dd = widget.dd;
    return [
      Text('费率预设：买入/卖出时点选一套，按对应券商费率自动估算手续费。', style: sans(12, color: l400, h: 1.5)),
      const SizedBox(height: 10),
      for (final p in dd.presets)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: l50, borderRadius: BorderRadius.circular(12), border: Border.all(color: lBorder)),
          child: Row(children: [
            Expanded(child: Text(p.name, style: sans(14.5, w: FontWeight.w700, color: lInk))),
            if (p.builtIn) Text('内置', style: sans(11.5, w: FontWeight.w600, color: l400)),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () async {
                await showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.white,
                  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
                  builder: (ctx2) => _PresetEditorSheet(dd: dd, preset: p, onChanged: () => setState(() {})),
                );
                widget.onChanged();
                if (mounted) setState(() {});
              },
              child: Text('编辑 ›', style: sans(13, w: FontWeight.w700, color: lInk)),
            ),
          ]),
        ),
      const SizedBox(height: 6),
      GestureDetector(
        onTap: () async {
          final np = FeePreset(id: 'p${DateTime.now().millisecondsSinceEpoch}', name: '', fees: FeeSchedule());
          await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            backgroundColor: Colors.white,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
            builder: (ctx2) => _PresetEditorSheet(dd: dd, preset: np, isNew: true, onChanged: () => setState(() {})),
          );
          widget.onChanged();
          if (mounted) setState(() {});
        },
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: l100, borderRadius: BorderRadius.circular(12)),
          child: Text('＋ 添加预设', style: sans(13.5, w: FontWeight.w700, color: l600)),
        ),
      ),
    ];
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
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.isNew ? '新建预设' : '编辑预设', style: sans(20, w: FontWeight.w800, color: lInk)),
              const SizedBox(height: 12),
              Text('预设名称', style: sans(12, w: FontWeight.w700, color: l500)),
              const SizedBox(height: 4),
              TextFormField(controller: fName, style: sans(15, w: FontWeight.w700, color: lInk), decoration: sDecField),
              const SizedBox(height: 10),
              for (final f in fields) ...[
                Text(f[1], style: sans(12, w: FontWeight.w700, color: l500)),
                const SizedBox(height: 3),
                TextFormField(
                  controller: ctrls[f[0]],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: sans(14, w: FontWeight.w600, color: lInk),
                  decoration: sDecField,
                ),
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 10),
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
                    child: Container(
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      decoration: BoxDecoration(color: lInk, borderRadius: BorderRadius.circular(12)),
                      child: Text('保存预设', style: sans(14, w: FontWeight.w700, color: Colors.white)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(onTap: () => Navigator.pop(context), child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13), alignment: Alignment.center, decoration: BoxDecoration(color: l100, borderRadius: BorderRadius.circular(12)), child: Text('取消', style: sans(14, w: FontWeight.w700, color: l600)))),
                if (!widget.isNew && !widget.preset.builtIn) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () async {
                      final used = widget.dd.holdings.any((h) => h.lots.any((l) => l.presetId == widget.preset.id));
                      if (used) return;
                      widget.dd.presets.removeWhere((p) => p.id == widget.preset.id);
                      await savePresets(widget.dd.presets);
                      widget.onChanged();
                      if (mounted) Navigator.pop(context);
                    },
                    child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13), alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(12)), child: Text('删除', style: sans(14, w: FontWeight.w700, color: lRed))),
                  ),
                ],
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

// =====================================================================
// 数据导入导出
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
        Text('备份 / 迁移', style: sans(12, w: FontWeight.w700, color: l500)),
        const SizedBox(height: 6),
        GestureDetector(
          onTap: () async {
            final dd = await loadLedger();
            await Clipboard.setData(ClipboardData(text: exportLedgerJson(dd)));
            if (mounted) setState(() {
              msg = '已复制当前台账 JSON 到剪贴板';
              ok = true;
            });
          },
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(color: l100, borderRadius: BorderRadius.circular(12)),
            child: Text('复制导出 JSON', style: sans(13.5, w: FontWeight.w700, color: l600)),
          ),
        ),
        const SizedBox(height: 16),
        Text('导入（粘贴 JSON：{"appHoldingsV5.1": [...], "appRealizedHistoryV5.2": [...], ...}）', style: sans(12, color: l400, h: 1.5)),
        const SizedBox(height: 6),
        TextField(
          controller: ctrl,
          maxLines: 5,
          style: sans(11.5, color: l700),
          decoration: InputDecoration(
            isDense: true,
            hintText: '在这里粘贴 JSON…',
            hintStyle: sans(12, color: l400),
            filled: true,
            fillColor: l50,
            contentPadding: const EdgeInsets.all(12),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lBorder)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lInk)),
          ),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: GestureDetector(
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
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(color: l100, borderRadius: BorderRadius.circular(12)),
                child: Text('从剪贴板粘贴', style: sans(13, w: FontWeight.w700, color: l600)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: GestureDetector(
              onTap: () async {
                final dd = await loadLedger();
                final err = await importLedger(dd, ctrl.text);
                if (!mounted) return;
                setState(() {
                  msg = err ?? '导入成功';
                  ok = err == null;
                });
              },
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(color: lInk, borderRadius: BorderRadius.circular(12)),
                child: Text('导入台账数据', style: sans(13, w: FontWeight.w700, color: Colors.white)),
              ),
            ),
          ),
        ]),
        if (msg.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(msg, style: sans(12.5, w: FontWeight.w600, color: ok ? lEmerald : lRed)),
          ),
      ],
    );
  }
}

// =====================================================================
// 通用小部件
// =====================================================================
InputDecoration sDecHint(String hint) => InputDecoration(
  isDense: true,
  hintText: hint,
  hintStyle: sans(14, color: l400),
  filled: true,
  fillColor: l50,
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lBorder)),
  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lInk, width: 1.5)),
);

const InputDecoration sDecField = InputDecoration(
  isDense: true,
  filled: true,
  fillColor: l50,
  contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide(color: lBorder)),
  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide(color: lInk, width: 1.5)),
);

Widget sField(String label, TextEditingController c, {String? hint, bool enabled = true, bool upper = false, ValueChanged<String>? onChanged}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: sans(13, w: FontWeight.w700, color: l600)),
        const SizedBox(height: 6),
        TextFormField(
          controller: c,
          enabled: enabled,
          onChanged: onChanged,
          textCapitalization: upper ? TextCapitalization.characters : TextCapitalization.none,
          style: sans(15, w: FontWeight.w700, color: enabled ? lInk : l500),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: sans(14, color: l400),
            filled: true,
            fillColor: enabled ? l50 : l100,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lBorder)),
            disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lBorder)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: lInk, width: 1.5)),
          ),
        ),
      ],
    );

Widget _presetChip(String text, bool active, VoidCallback onTap) => GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? lInk : Colors.white,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? lInk : l300),
        ),
        child: Text(text, style: sans(12, w: FontWeight.w700, color: active ? Colors.white : l600)),
      ),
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
