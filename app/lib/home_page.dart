import 'dart:async';
import 'dart:convert';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'ask_sheet.dart';
import 'chat_page.dart';
import 'editorial.dart';
import 'ledger_page.dart';
import 'store.dart';
import 'watchlist.dart';
import 'theme.dart';
import 'update_info.dart';

/// 会随行情变化的字段拼成指纹（FNV-1a 32bit）：数据一刷新，旧的 AI 点评缓存就失效
String dataFingerprint(Map<String, dynamic>? d) {
  if (d == null) return '0';
  final m = (d['metrics'] as Map?) ?? {};
  final s = [
    (d['indices'] as List? ?? []).map((e) => '${e['value']}/${e['chgPct']}').join(','),
    '${d['vix']?['value']}/${d['vix']?['chgPct']}',
    '${d['cryptoFng']?['value']}',
    '${m['us10y']?['value']}',
    '${m['us2y']?['value']}',
    '${m['dxy']?['value']}',
    '${m['wti']?['value']}',
    '${m['gold']?['value']}',
    '${m['btc']?['value']}',
    (d['sectors'] as List? ?? []).map((e) => '${e['chgPct']}').join(','),
    (d['calendar'] as List? ?? []).map((e) => '${e['date']}').join(','),
  ].join('|');
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h ^= c;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

class HomePage extends StatefulWidget {
  final VoidCallback onOpenSettings;
  const HomePage({super.key, required this.onOpenSettings});

  @override
  State<HomePage> createState() => HomePageState();
}

class HomePageState extends State<HomePage> {
  Map<String, dynamic>? data;
  Map<String, dynamic>? ed;
  Map<String, dynamic>? cloudStatus;
  Timer? _statusTimer;
  bool _showLedger = false;
  List<String> numberIssues = [];
  AppSettings? settings;
  bool loading = true;
  bool offline = false;
  bool edBusy = false;
  bool edIsSample = false;
  String? edError;
  double _edProgress = 0;
  bool _edThinking = false;
  final Set<String> _expanded = {};
  List<String>? wlOverride;
  Map<String, dynamic> extras = {};
  String? wlMsg;
  bool wlBusy = false;

  final ScrollController _scroll = ScrollController();
  final Map<String, GlobalKey> _keys = {
    for (final k in ['m1', 'm2', 'm3', 'm4', 'm5', 'm6']) k: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    settings = await Store.load();
    wlOverride = await Store.loadWatchlistOverride();
    extras = await Store.loadExtras();
    final fb = await loadFallbackData();
    if (mounted) {
      setState(() {
        data = fb;
        loading = false;
      });
    }
    await refreshRemote();
    await loadCloudStatus();
    _startStatusTimer();
    await loadEditorial();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  /// 拉云端 status.json（每天采集/部署到哪一步），并顺手处理「数据比本地新」
  Future<void> loadCloudStatus() async {
    final s = settings;
    if (s == null) return;
    final url = statusUrlOf(s.dataUrl);
    if (url.isEmpty) return;
    final st = await fetchStatus(url);
    if (!mounted) return;
    if (st != null) setState(() => cloudStatus = st);
    if (st != null && (st['state'] ?? '') == 'done') {
      final smd = (st['marketDate'] ?? '').toString();
      final dmd = (data?['marketDate'] ?? '').toString();
      if (smd.isNotEmpty && smd.compareTo(dmd) > 0) {
        await refreshRemote();
        await loadEditorial();
      }
    }
  }

  /// 只在美东收盘后的香港清晨窗口（05:30–12:30）里轮询 status.json
  bool _inStatusWindow(DateTime now) {
    final m = now.hour * 60 + now.minute;
    return m >= 330 && m <= 750;
  }

  void _startStatusTimer() {
    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_inStatusWindow(DateTime.now())) loadCloudStatus();
    });
  }

  Future<void> refreshRemote() async {
    final s = settings;
    if (s == null) return;
    final r = await fetchRemoteData(s.dataUrl);
    if (!mounted) return;
    setState(() {
      if (r != null) {
        data = r;
        offline = false;
      } else {
        offline = true;
      }
    });
    await _ensureExtras();
  }

  /// 自选股 = 服务器快照里的默认 5 只，除非用户改过（wlOverride）
  List<Map<String, dynamic>> get effectiveWatchlist {
    final server = (data?['watchlist'] as List? ?? []).cast<Map<String, dynamic>>();
    final codes = wlOverride ?? server.map((e) => e['code'].toString()).toList();
    return codes.map((c) {
      for (final s in server) {
        if (s['code'] == c) return s;
      }
      final ex = extras[c];
      if (ex is Map) return Map<String, dynamic>.from(ex);
      return <String, dynamic>{'code': c, 'name': c, 'pending': true};
    }).toList();
  }

  Future<void> _ensureExtras({bool force = false}) async {
    final codes = wlOverride;
    final d = data;
    if (codes == null || d == null) return;
    final serverCodes = (d['watchlist'] as List? ?? []).map((e) => e['code'].toString()).toSet();
    final need = codes.where((c) => !serverCodes.contains(c) && (force || !extras.containsKey(c))).toList();
    if (need.isEmpty) return;
    final got = await Future.wait(need.map((c) => fetchStock(c)));
    var changed = false;
    for (var i = 0; i < need.length; i++) {
      if (got[i] != null) {
        extras[need[i]] = got[i]!;
        changed = true;
      }
    }
    if (changed) {
      await Store.saveExtras(extras);
      if (mounted) setState(() {});
    }
  }

  Future<void> addStock(String raw) async {
    final code = raw.trim().toUpperCase();
    if (code.isEmpty || wlBusy) return;
    final cur = effectiveWatchlist.map((e) => e['code'].toString()).toList();
    if (cur.contains(code)) {
      setState(() => wlMsg = '$code 已经在自选里了');
      return;
    }
    setState(() {
      wlBusy = true;
      wlMsg = '正在获取 $code 的行情…';
    });
    final q = await fetchStock(code);
    if (!mounted) return;
    if (q == null) {
      setState(() {
        wlBusy = false;
        wlMsg = '拿不到 $code 的行情：检查代码拼写（如 AAPL、MSFT、BRK.B）';
      });
      return;
    }
    extras[code] = q;
    wlOverride = [...cur, code];
    await Store.saveExtras(extras);
    await Store.saveWatchlistOverride(wlOverride);
    if (!mounted) return;
    setState(() {
      wlBusy = false;
      wlMsg = '已添加 $code（${q['name']}）';
    });
  }

  Future<void> removeStock(String code) async {
    final cur = effectiveWatchlist.map((e) => e['code'].toString()).toList()..remove(code);
    wlOverride = cur;
    await Store.saveWatchlistOverride(cur);
    if (mounted) setState(() => wlMsg = null);
  }

  Future<void> resetWatchlist() async {
    wlOverride = null;
    await Store.saveWatchlistOverride(null);
    if (mounted) setState(() => wlMsg = '已恢复默认自选（AAPL / TSLA / NVDA / MSFT / AMZN）');
  }

  String get dateKey {
    final md = (data?['marketDate'] ?? 'unknown').toString();
    final cal = (data?['calendar'] as List? ?? []);
    final sig = cal.isEmpty ? '0' : '${cal.length}@${cal.first['date']}';
    // 数据指纹：行情一刷新（同一天内重跑采集），旧的 AI 点评缓存就失效
    return '${md}_${sig}_${dataFingerprint(data)}';
  }

  Future<void> loadEditorial() async {
    final cached = await Store.cachedEditorial(dateKey);
    if (cached != null) {
      try {
        final j = jsonDecodeOrNull(cached);
        if (j != null) {
          if (mounted) setState(() => ed = j);
          return;
        }
      } catch (_) {}
    }
    if ((settings?.apiKey ?? '').trim().isNotEmpty) {
      await generate();
      return;
    }
    // 没填 Key 也先给一份内置样例（同一份快照生成的），只是标明是样例
    try {
      final s = await rootBundle.loadString('assets/sample_editorial.json');
      final j = jsonDecodeOrNull(s);
      if (j != null && mounted) {
        setState(() {
          ed = j;
          edIsSample = true;
        });
      }
    } catch (_) {}
  }

  Future<void> generate({String extra = ''}) async {
    final s = settings;
    final d = data;
    if (s == null || d == null || edBusy) return;
    if (s.apiKey.trim().isEmpty) {
      setState(() => edError = '还没有填 API Key（右上角 ⚙ 设置里填）');
      return;
    }
    setState(() {
      edBusy = true;
      edError = null;
      _edProgress = 0;
      _edThinking = false;
    });
    final res = await generateEditorial(
      d,
      s,
      extra: extra,
      watchlist: effectiveWatchlist,
      onPhase: (t) {
        if (mounted && t != _edThinking) setState(() => _edThinking = t);
      },
      onProgress: (chars) {
        if (!mounted) return;
        // 按 schema 实测约 5500 字符（含 JSON 键；gen_sample + 流式实测 5525）估百分比，封顶 99%
        final p = (chars / 5500).clamp(0.0, 0.99);
        if (p - _edProgress >= 0.01) {
          setState(() => _edProgress = p);
        }
      },
    );
    if (!mounted) return;
    setState(() {
      if (res.data != null) _edProgress = 1;
      edBusy = false;
    });
    if (res.data == null) {
      setState(() => edError = res.error);
      return;
    }
    setState(() {
      ed = res.data;
      edIsSample = false;
      numberIssues = res.numberIssues;
    });
    await Store.setCachedEditorial(dateKey, jsonEncode(res.data));
    if (res.numberIssues.isNotEmpty && mounted) {
      await _showNumberIssueDialog(res.numberIssues);
    }
  }

  /// 点评里有「快照里没有的数字」→ 顶部弹窗提醒，可一键重新生成
  Future<void> _showNumberIssueDialog(List<String> issues) async {
    if (!mounted) return;
    final again = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
        contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 8),
        title: Text('点评里有 ${issues.length} 个数字对不上', style: serif(17, w: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('这些数字没在今天的快照里出现，可能是 AI 写错了或者编的：', style: sans(13, color: C.inkSec, h: 1.6)),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(8)),
              child: Text(issues.take(12).join('、'), style: mono(12.5, w: FontWeight.w600, color: C.accent, h: 1.5)),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('知道了', style: sans(13, color: C.inkSec))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('重新生成', style: sans(13, w: FontWeight.w600, color: C.accent))),
        ],
      ),
    );
    if (again == true && mounted) {
      await generate();
    }
  }

  bool _menuOpen = false;

  /// 选句问答：当前选区（正文里选中一段文字后，右下角 AI 按钮变成「?」）
  final ValueNotifier<QuoteSel?> _sel = ValueNotifier(null);

  /// 已打开的半屏问答窗的引用
  AskQuote? _ask;
  int _selTick = 0; // 重建各板块的 SelectionArea（= 取消屏幕上已选中的文字）
  void _onBlockSelection(String scope, String text) {
    final t = text.trim();
    if (t.isEmpty) {
      final cur = _sel.value;
      if (cur != null && cur.scope == scope) {
        // 等一帧：若新的选区已经落在别的板块，就不要把它清掉
        Future.microtask(() {
          if (identical(_sel.value, cur)) _sel.value = null;
        });
      }
      return;
    }
    _sel.value = QuoteSel(scope, t);
  }

  Future<void> _openAsk(QuoteSel sel) async {
    final s = settings;
    final d = data;
    if (s == null || d == null) return;
    if (s.apiKey.trim().isEmpty) {
      await _openChat(); // 复用「先填 API Key」的提示
      return;
    }
    _sel.value = null;
    setState(() {
      _menuOpen = false;
      _selTick++; // 取消选中高亮
      _ask = AskQuote(sel.scope, sel.text);
    });
  }

  Future<void> _openChat() async {
    final s = settings;
    final d = data;
    if (s == null || d == null) return;
    if (s.apiKey.trim().isEmpty) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: C.card,
          title: Text('先填 API Key', style: serif(17, w: FontWeight.w700)),
          content: Text('AI 问答要调用你自己的模型：点右上角 ⚙，填 Base URL / API Key / 模型，保存后就能提问。', style: sans(13, color: C.inkSec, h: 1.6)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('取消', style: sans(13, color: C.inkSec))),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('去设置', style: sans(13, w: FontWeight.w600, color: C.accent))),
          ],
        ),
      );
      if (go == true) widget.onOpenSettings();
      return;
    }
    if (!mounted) return;
    // 在当前 FAB 本体上展开 / 收起（同一个按钮，点一下开、再点一下关）
    setState(() => _menuOpen = !_menuOpen);
  }

  void _pickScope(String scope) {
    final s = settings;
    final d = data;
    if (s == null || d == null) return;
    setState(() => _menuOpen = false);
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ChatPage(data: d, ed: ed, settings: s, watchlist: effectiveWatchlist, scope: scope)),
    );
  }

  void _toggle(String key) {
    setState(() {
      if (_expanded.contains(key)) {
        _expanded.remove(key);
      } else {
        _expanded.add(key);
      }
    });
  }

  /// 收起时标题栏下面那一行关键数字摘要
  String _summaryFor(String key) {
    final d = data;
    if (d == null) return '';
    try {
      switch (key) {
        case 'm1':
          final idx = (d['indices'] as List? ?? []).cast<Map>();
          Map? find(String id) {
            for (final i in idx) {
              if (i['id'] == id) return i;
            }
            return null;
          }

          final sp = find('INX');
          final nq = find('IXIC');
          final vix = d['vix'] as Map?;
          final parts = <String>[];
          if (sp != null) parts.add('标普 ${fmtPct(sp['chgPct'] as num?)}');
          if (nq != null) parts.add('纳指 ${fmtPct(nq['chgPct'] as num?)}');
          if (vix?['value'] != null) parts.add('VIX ${(vix!['value'] as num).toStringAsFixed(2)}');
          return parts.join(' · ');
        case 'm2':
          final ev = ed?['events'] as List?;
          if (ev == null || ev.isEmpty) return '点评待生成';
          return '${ev.length} 件大事';
        case 'm3':
          final sectors = (d['sectors'] as List? ?? []).cast<Map>();
          final hot = (d['hot'] as List? ?? []).cast<Map>();
          final parts = <String>[];
          if (sectors.isNotEmpty) parts.add('领涨 ${sectors.first['name']} ${fmtPct(sectors.first['chgPct'] as num?)}');
          if (hot.isNotEmpty) parts.add('热度 #1 ${hot.first['code']}');
          return parts.join(' · ');
        case 'm4':
          final wl = effectiveWatchlist;
          if (wl.isEmpty) return '空';
          final first = wl.first;
          return '${wl.length} 只 · ${first['code']} ${fmtPct(first['chgPct'] as num?)}';
        case 'm5':
          final cal = futureCalendar(d['calendar'] as List? ?? []);
          if (cal.isEmpty) return '接下来暂无日程';
          final c = cal.first;
          return '${c['md']} ${c['weekday']} ${c['title']}';
        case 'm6':
          final m = (d['metrics'] as Map?) ?? {};
          final parts = <String>[];
          final t10 = m['us10y'] as Map?;
          if (t10 != null) parts.add('10Y ${(t10['value'] as num).toStringAsFixed(2)}%');
          final g = m['gold'] as Map?;
          if (g?['value'] != null) parts.add('金 \$${fmtNum(g!['value'] as num?, d: 0)}');
          final b = m['btc'] as Map?;
          if (b?['value'] != null) parts.add('币 \$${fmtNum(b!['value'] as num?, d: 0)}');
          return parts.join(' · ');
      }
    } catch (_) {}
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    return Material(
      color: C.bg,
      child: Stack(
        children: [
          SafeArea(
            child: Stack(
              children: [
            if (_showLedger)
              const LedgerPage()
            else
              Column(
          children: [
            _Header(
              data: d,
              offline: offline,
              status: cloudStatus,
              onSettings: widget.onOpenSettings,
            ),
            if (edBusy) _GenProgressRow(progress: _edProgress, thinking: _edThinking),
            Expanded(
              child: loading || d == null
                  ? const Center(child: CircularProgressIndicator(color: C.accent))
                  : RefreshIndicator(
                      color: C.accent,
                      onRefresh: () async {
                        await refreshRemote();
                        await loadCloudStatus();
                      },
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 104),
                        children: [
                          _ModuleCard(
                            key: _keys['m1'],
                            expanded: _expanded.contains('m1'),
                            onToggle: () => _toggle('m1'),
                            summary: _summaryFor('m1'),
                            num: '01',
                            en: 'Market Pulse',
                            title: '昨夜市场怎么样？',
                            child: _SelectableBlock(scope: 'm1', resetTick: _selTick, onSelect: _onBlockSelection, child: _Module1(data: d, ed: ed)),
                          ),
                          _ModuleCard(
                            key: _keys['m2'],
                            expanded: _expanded.contains('m2'),
                            onToggle: () => _toggle('m2'),
                            summary: _summaryFor('m2'),
                            num: '02',
                            en: 'What Moved the Market',
                            title: '发生了什么大事？',
                            child: _SelectableBlock(scope: 'm2', resetTick: _selTick, onSelect: _onBlockSelection, child: _Module2(ed: ed, onGenerate: () => generate(), edBusy: edBusy)),
                          ),
                          _ModuleCard(
                            key: _keys['m3'],
                            expanded: _expanded.contains('m3'),
                            onToggle: () => _toggle('m3'),
                            summary: _summaryFor('m3'),
                            num: '03',
                            en: 'Market Theme',
                            title: '大家在交易和关注什么？',
                            child: _SelectableBlock(scope: 'm3', resetTick: _selTick, onSelect: _onBlockSelection, child: _Module3(data: d, ed: ed)),
                          ),
                          _ModuleCard(
                            key: _keys['m4'],
                            expanded: _expanded.contains('m4'),
                            onToggle: () => _toggle('m4'),
                            summary: _summaryFor('m4'),
                            num: '04',
                            en: 'Watchlist',
                            title: '我的自选股怎么样了？',
                            child: _SelectableBlock(
                              scope: 'm4',
                              resetTick: _selTick,
                              onSelect: _onBlockSelection,
                              child: _Module4(
                                watchlist: effectiveWatchlist,
                                ed: ed,
                                onAdd: addStock,
                                onRemove: removeStock,
                                onReset: resetWatchlist,
                                msg: wlMsg,
                                busy: wlBusy,
                                isCustom: wlOverride != null,
                              ),
                            ),
                          ),
                          _ModuleCard(
                            key: _keys['m5'],
                            expanded: _expanded.contains('m5'),
                            onToggle: () => _toggle('m5'),
                            summary: _summaryFor('m5'),
                            num: '05',
                            en: 'Coming Up',
                            title: '接下来要注意什么？',
                            child: _SelectableBlock(scope: 'm5', resetTick: _selTick, onSelect: _onBlockSelection, child: _Module5(data: d, ed: ed)),
                          ),
                          _ModuleCard(
                            key: _keys['m6'],
                            expanded: _expanded.contains('m6'),
                            onToggle: () => _toggle('m6'),
                            summary: _summaryFor('m6'),
                            num: '06',
                            en: 'Dashboard',
                            title: '核心指标仪表盘',
                            child: _SelectableBlock(scope: 'm6', resetTick: _selTick, onSelect: _onBlockSelection, child: _Module6(data: d, ed: ed)),
                          ),
                          _EditorialStatus(edError: edError, edBusy: edBusy, isSample: edIsSample),
                          _Footer(data: d),
                        ],
                      ),
                    ),
            ),
          ],
        ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_menuOpen,
                child: AnimatedOpacity(
                  opacity: _menuOpen ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(() => _menuOpen = false),
                    child: const ColoredBox(color: Color(0x6B1A1A2E)),
                  ),
                ),
              ),
            ),
            if (!_showLedger)
            Positioned(
              right: 16,
              bottom: 84,
              child: IgnorePointer(
                ignoring: !_menuOpen,
                child: _ChatMenu(open: _menuOpen, onPick: _pickScope),
              ),
            ),
            if (!_showLedger)
            Positioned(
              right: 16,
              bottom: 16,
              child: ValueListenableBuilder<QuoteSel?>(
                valueListenable: _sel,
                builder: (_, sel, __) => ChatFab(
                  onTap: sel == null ? _openChat : () => _openAsk(sel),
                  open: _menuOpen,
                  asking: sel != null,
                ),
              ),
            ),
            // 底部悬浮胶囊：报告 ↔ 台账（选句问答窗打开时隐藏）
            if (_ask == null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 14,
              child: Center(
                child: _BottomSwitch(
                  showLedger: _showLedger,
                  onChanged: (v) {
                    if (v == _showLedger) return;
                    _sel.value = null;
                    setState(() {
                      _showLedger = v;
                      _menuOpen = false;
                    });
                  },
                ),
              ),
            ),
              ],
            ),
          ),
          // 选句问答：半屏悬浮窗（在 SafeArea 之外，拉满时可盖住状态栏 = 真全屏）
          if (_ask != null && !_showLedger)
            Positioned.fill(
              child: AskSheet(
                key: ValueKey(_ask!.scope + _ask!.text),
                data: data!,
                ed: ed,
                settings: settings!,
                watchlist: effectiveWatchlist,
                scope: _ask!.scope,
                quote: _ask!.text,
                onClosed: () {
                  if (mounted) setState(() => _ask = null);
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// 底部悬浮胶囊：报告 ↔ 台账
class _BottomSwitch extends StatelessWidget {
  final bool showLedger;
  final ValueChanged<bool> onChanged;
  const _BottomSwitch({required this.showLedger, required this.onChanged});

  Widget _item(String label, bool active, VoidCallback onTap) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
          decoration: BoxDecoration(
            color: active ? C.ink : Colors.transparent,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Text(label, style: sans(14.5, w: FontWeight.w700, color: active ? Colors.white : C.inkSec)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: C.card,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: C.border),
        boxShadow: const [BoxShadow(color: Color(0x241A1A2E), blurRadius: 16, offset: Offset(0, 5))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _item('报告', !showLedger, () => onChanged(false)),
          _item('台账', showLedger, () => onChanged(true)),
        ],
      ),
    );
  }
}

/// 只保留今天及以后的日历项（App 端兜底，防止 data.json 里混进过期日程）
List<Map<String, dynamic>> futureCalendar(List raw) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final out = <Map<String, dynamic>>[];
  for (final c in raw) {
    if (c is! Map) continue;
    final dt = DateTime.tryParse(c['date'].toString());
    if (dt == null || dt.isBefore(today)) continue;
    out.add(Map<String, dynamic>.from(c));
  }
  return out;
}

Map<String, dynamic>? jsonDecodeOrNull(String s) {
  try {
    final d = jsonDecode(s);
    return d is Map<String, dynamic> ? d : null;
  } catch (_) {
    return null;
  }
}

// ---------- 头部 ----------
class _Header extends StatelessWidget {
  final Map<String, dynamic>? data;
  final bool offline;
  final Map<String, dynamic>? status;
  final VoidCallback onSettings;
  const _Header({required this.data, required this.offline, this.status, required this.onSettings});

  @override
  Widget build(BuildContext context) {
    final md = data?['marketDate'] as String?;
    String mdValue = '—';
    if (md != null) {
      final dt = DateTime.tryParse(md);
      if (dt != null) {
        const wd = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
        mdValue = '${dt.year}年${dt.month}月${dt.day}日 / ${wd[dt.weekday - 1]}';
      }
    }
    final gen = (data?['generatedAt'] as String?) ?? '';
    final mdRaw = md ?? '';
    final cutoff = mdRaw.length >= 10 ? '${mdRaw.substring(5, 7)}-${mdRaw.substring(8, 10)}' : '';
    String upd = '更新于 —';
    if (gen.length >= 16) {
      upd = '更新于 ${gen.substring(0, 10)} ${gen.substring(11, 16)}';
    }
    final st = updateStatus(data: data, status: status, nowHkt: DateTime.now());
    final foot = '$upd · 数据截至 $cutoff 收盘${offline ? ' · 当前离线（用缓存）' : ''}';

    return Container(
      decoration: const BoxDecoration(
        color: C.bg,
        border: Border(bottom: BorderSide(color: C.borderDark)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 2, color: C.ink),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 6),
                    Text('最近交易日', style: sans(10, w: FontWeight.w600, color: C.inkLight, ls: 1.3)),
                    const SizedBox(height: 1),
                    Text(mdValue, style: serif(21, w: FontWeight.w700, h: 1.3)),
                  ],
                ),
              ),
              IconButton(
                tooltip: '设置',
                onPressed: onSettings,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.settings_outlined, color: C.inkSec, size: 22),
              ),
            ],
          ),
          if (st.value.isNotEmpty) ...[
            Container(
              margin: const EdgeInsets.only(top: 4),
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: C.border),
                  bottom: BorderSide(color: C.border),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(st.tag, style: sans(12, w: FontWeight.w700, color: C.accent, h: 1.2, ls: 0.5)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(st.value, style: sans(13, w: FontWeight.w700, color: C.accent, h: 1.2))),
                ],
              ),
            ),
          ],
          const SizedBox(height: 5),
          Text(foot, style: sans(10.5, color: C.inkSec, h: 1.5)),
          if (st.detail.isNotEmpty) Text(st.detail, style: sans(10.5, color: C.inkSec, h: 1.5)),
        ],
      ),
    );
  }
}

/// 右下角展开的问答入口菜单（V1：整份报告酒红实心，最下面）
/// 发牌/收牌动画：离按钮最近的先出（整份报告 → 06 → … → 01），收起时反过来（01 → … → 整份报告）
class _ChatMenu extends StatefulWidget {
  final void Function(String scope) onPick;
  final bool open;
  const _ChatMenu({required this.onPick, required this.open});

  @override
  State<_ChatMenu> createState() => _ChatMenuState();
}

class _ChatMenuState extends State<_ChatMenu> with SingleTickerProviderStateMixin {
  static const int _n = 7;
  static const double _step = 0.10; // 每张错开 45ms / 总 450ms
  static const double _span = 0.40; // 单张 180ms

  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
      value: widget.open ? 1 : 0,
    );
  }

  @override
  void didUpdateWidget(covariant _ChatMenu old) {
    super.didUpdateWidget(old);
    if (widget.open != old.open) {
      if (widget.open) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// 第 delayIdx 张卡在全局 0..1 进度下的局部进度（带曲线）
  double _local(double t, int delayIdx, Curve curve) {
    final start = delayIdx * _step;
    final end = (start + _span).clamp(0.0, 1.0);
    if (end <= start) return 1;
    return curve.transform(((t - start) / (end - start)).clamp(0.0, 1.0));
  }

  Widget _animatedCard(Widget card, int delayIdx, double total) {
    final scale = 0.5 + 0.5 * _local(total, delayIdx, Curves.easeOutBack);
    final fade = _local(total, delayIdx, Curves.easeOut).clamp(0.0, 1.0);
    final slide = _local(total, delayIdx, Curves.easeOutCubic);
    return Opacity(
      opacity: fade,
      child: Transform.translate(
        offset: Offset(14 * (1 - slide), 18 * (1 - slide)),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.bottomRight,
          child: card,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[];
    for (var i = 0; i < 6; i++) {
      final sc = ChatScope.modules[i];
      final num = '0${i + 1}';
      final title = sc.label.startsWith(num) ? sc.label.substring(2).trim() : sc.label;
      cards.add(GestureDetector(
        onTap: () => widget.onPick(sc.id),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: C.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: C.border),
            boxShadow: const [BoxShadow(color: Color(0x291A1A2E), blurRadius: 16, offset: Offset(0, 6))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: 22, child: Text(num, style: mono(11, w: FontWeight.w600, color: C.inkLight))),
              Text(title, style: sans(14, w: FontWeight.w600, color: C.ink)),
            ],
          ),
        ),
      ));
    }
    cards.add(GestureDetector(
      onTap: () => widget.onPick('all'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: C.ink,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x401A1A2E), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 22, child: Text('✦', style: sans(13, color: Colors.white70))),
            Text('整份报告', style: sans(14, w: FontWeight.w700, color: Colors.white)),
          ],
        ),
      ),
    ));

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        final t = _ctrl.value;
        // 延时序号：整份报告（最后一张，离按钮最近）delayIdx=0；01 最远 delayIdx=6
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: List.generate(_n, (idx) {
            final delayIdx = (idx == _n - 1) ? 0 : (_n - 1 - idx); // idx 0..5 = 01..06
            return _animatedCard(cards[idx], delayIdx, t);
          }),
        );
      },
    );
  }
}

class ChatFab extends StatelessWidget {
  final VoidCallback onTap;
  final bool open;
  final bool asking; // 有选区时变成「?」
  const ChatFab({super.key, required this.onTap, this.open = false, this.asking = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          color: C.ink,
          shape: BoxShape.circle,
          boxShadow: const [BoxShadow(color: Color(0x331A1A2E), blurRadius: 14, offset: Offset(0, 5))],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) => RotationTransition(
            turns: Tween<double>(begin: 0.85, end: 1).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: asking
              ? const Icon(Icons.question_mark, key: ValueKey('ask'), color: Colors.white, size: 26)
              : Icon(
                  open ? Icons.close : Icons.chat_bubble_outline,
                  key: ValueKey<bool>(open),
                  color: Colors.white,
                  size: 24,
                ),
        ),
      ),
    );
  }
}

class _GenProgressRow extends StatelessWidget {
  final double progress;
  final bool thinking;
  const _GenProgressRow({required this.progress, this.thinking = false});

  @override
  Widget build(BuildContext context) {
    final pct = (progress.clamp(0.0, 1.0) * 100).round();
    return Container(
      color: C.bg,
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(thinking ? 'AI 正在思考…' : 'AI 点评生成中', style: sans(11, w: FontWeight.w600, color: C.accent)),
              const Spacer(),
              Text(thinking ? '思考中' : '$pct%', style: mono(11, w: FontWeight.w600, color: C.accent)),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: (thinking || progress <= 0) ? null : progress.clamp(0.0, 1.0),
              minHeight: 3,
              backgroundColor: C.border,
              color: C.accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModuleCard extends StatefulWidget {
  final String num;
  final String en;
  final String title;
  final String? summary;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;
  const _ModuleCard({
    super.key, required this.num, required this.en, required this.title, required this.child,
    required this.expanded, required this.onToggle, this.summary,
  });

  @override
  State<_ModuleCard> createState() => _ModuleCardState();
}

class _ModuleCardState extends State<_ModuleCard> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _size;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.expanded ? 1 : 0,
    );
    _size = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    _fade = CurvedAnimation(parent: _ctrl, curve: const Interval(0.15, 1.0, curve: Curves.easeOut), reverseCurve: const Interval(0.0, 0.85, curve: Curves.easeIn));
  }

  @override
  void didUpdateWidget(covariant _ModuleCard old) {
    super.didUpdateWidget(old);
    if (widget.expanded != old.expanded) {
      if (widget.expanded) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expanded = widget.expanded;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: C.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: C.border),
        boxShadow: const [BoxShadow(color: Color(0x0F1A1A2E), blurRadius: 12, offset: Offset(0, 2))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onToggle,
              splashColor: C.accent.withValues(alpha: 0.06),
              highlightColor: C.bgSec.withValues(alpha: 0.5),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: expanded ? C.border : Colors.transparent)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(color: C.ink, shape: BoxShape.circle),
                      child: Text(widget.num, style: serif(18, w: FontWeight.w900, color: Colors.white)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.en.toUpperCase(), style: sans(10, w: FontWeight.w600, color: C.inkLight, ls: 1.4)),
                          Text(widget.title, style: serif(19, w: FontWeight.w700, h: 1.3)),
                          if ((widget.summary ?? '').isNotEmpty)
                            AnimatedBuilder(
                              animation: _size,
                              builder: (_, __) {
                                final s = (1 - _size.value).clamp(0.0, 1.0);
                                if (s <= 0.001) return const SizedBox.shrink();
                                return ClipRect(
                                  child: Align(
                                    alignment: Alignment.topLeft,
                                    heightFactor: s,
                                    child: Opacity(
                                      opacity: s,
                                      child: Padding(
                                        padding: const EdgeInsets.only(top: 4),
                                        child: Text(widget.summary!, style: mono(11.5, w: FontWeight.w500, color: C.inkSec, h: 1.5)),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: AnimatedBuilder(
                        animation: _ctrl,
                        builder: (_, __) => Transform.rotate(
                          angle: _ctrl.value * 3.141592653589793,
                          child: const Icon(Icons.keyboard_arrow_down, size: 22, color: C.inkLight),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ClipRect(
            child: SizeTransition(
              sizeFactor: _size,
              axisAlignment: -1.0,
              child: FadeTransition(
                opacity: _fade,
                child: IgnorePointer(
                  ignoring: !expanded,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
                    child: widget.child,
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

// ---------- 通用小组件 ----------
class _SubTitle extends StatelessWidget {
  final String text;
  const _SubTitle(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 4),
        child: Text(text.toUpperCase(), style: sans(12, w: FontWeight.w600, color: C.inkLight, ls: 1.0)),
      );
}

class _GenerateHint extends StatelessWidget {
  final VoidCallback? onTap;
  final String text;
  const _GenerateHint({this.onTap, this.text = '设置 API Key 生成点评'});
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: C.bgSec,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: C.border),
        ),
        child: Text(text, style: sans(12, w: FontWeight.w500, color: C.accent)),
      ),
    );
  }
}

// ---------- 模块 1 ----------
class _Module1 extends StatelessWidget {
  final Map<String, dynamic> data;
  final Map<String, dynamic>? ed;
  const _Module1({required this.data, required this.ed});

  @override
  Widget build(BuildContext context) {
    final indices = (data['indices'] as List? ?? []).cast<Map<String, dynamic>>();
    final pulse = ed?['pulse'] as Map?;
    final notes = (ed?['indexNotes'] as Map?) ?? {};
    final vix = data['vix'] as Map? ?? {};
    final fng = data['cryptoFng'] as Map?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(2, 12, 2, 14),
          decoration: const BoxDecoration(
            border: Border(
              top: BorderSide(color: C.ink, width: 2),
              bottom: BorderSide(color: C.border),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('一句话 · TL;DR', style: sans(10.5, w: FontWeight.w700, color: C.accent, ls: 1.4)),
              const SizedBox(height: 7),
              Text.rich(
                TextSpan(
                  style: serif(17, w: FontWeight.w700, h: 1.65, color: C.ink),
                  children: [
                    TextSpan(
                      text: pulse?['one']?.toString() ??
                          '还没有今日点评 —— 填好 API Key 后点右上角 ⚙ →「重新生成今日点评」，AI 会把今天的行情翻译成小白能看懂的人话。',
                    ),
                    if (pulse?['source'] != null)
                      TextSpan(text: '（来源：${pulse!['source']}）', style: sans(12, color: C.inkLight)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const _SubTitle('三大指数'),
        ...indices.map((ix) {
          final c = chgColor(ix['chgPct'] as num?);
          final chg = ix['chg'] as num?;
          final chgTxt = chg == null ? '' : '${chg >= 0 ? '+' : ''}${chg.toStringAsFixed(2)}';
          final pctTxt = fmtPct(ix['chgPct'] as num?);
          final chgAll = [chgTxt, pctTxt == '—' ? '' : pctTxt].where((s) => s.isNotEmpty).join('  ');
          final note = notes[ix['id']];
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
            decoration: BoxDecoration(
              color: C.card,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: C.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(ix['name'] ?? '', style: sans(13, w: FontWeight.w600)),
                    const SizedBox(width: 6),
                    Text(ix['en'] ?? '', style: sans(11, color: C.inkLight)),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      fmtNum(ix['value'] as num?),
                      style: sans(27, w: FontWeight.w700, h: 1.15, ls: -0.5)
                          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      chgAll,
                      style: sans(13.5, w: FontWeight.w600, color: c)
                          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
                if (_hasNote(note)) ...[
                  const SizedBox(height: 11),
                  _NoteBlock(note: note, label: '怎么看'),
                ],
              ],
            ),
          );
        }),
        const SizedBox(height: 10),
        const _SubTitle('市场情绪'),
        _SentimentCard(
          label: 'VIX 恐慌指数',
          hint: '（低＝平静，高＝恐慌）',
          value: vix['value'] == null ? '—' : (vix['value'] as num).toStringAsFixed(2),
          valueColor: vix['value'] == null
              ? C.inkLight
              : ((vix['value'] as num) < 20
                  ? C.down
                  : ((vix['value'] as num) < 25 ? const Color(0xFFE8A33D) : C.up)),
          change: fmtPct(vix['chgPct'] as num?),
          changeColor: chgColor(vix['chgPct'] as num?),
          pointer: (((vix['value'] as num? ?? 15) - 10) / 20).clamp(0.0, 1.0).toDouble(),
          ticks: const ['10', '20', '30'],
          labels: const ['平静', '中性', '恐慌'],
          explain: ed?['vixNote'],
        ),
        const SizedBox(height: 12),
        if (fng != null)
          _SentimentCard(
            label: '加密恐惧贪婪',
            hint: '（0＝极度恐惧，100＝极度贪婪）',
            value: '${fng['value']}',
            valueColor: C.accent,
            change: fng['prev'] != null ? '前值 ${fng['prev']}' : '',
            changeColor: C.inkLight,
            pointer: ((fng['value'] as num) / 100).clamp(0.0, 1.0).toDouble(),
            ticks: const ['0', '50', '100'],
            labels: const ['极度恐惧', '中性', '极度贪婪'],
            explain: ed?['fngNote'],
          ),
        if (ed?['sentimentSummary'] != null) ...[
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.fromLTRB(2, 11, 2, 12),
            decoration: const BoxDecoration(
              border: Border(
                top: BorderSide(color: C.ink, width: 2),
                bottom: BorderSide(color: C.border),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('情绪总结', style: sans(10.5, w: FontWeight.w700, color: C.accent, ls: 1.4)),
                const SizedBox(height: 6),
                Text(ed!['sentimentSummary'].toString(), style: serif(15, w: FontWeight.w500, h: 1.8)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SentimentCard extends StatelessWidget {
  final String label;
  final String hint;
  final String value;
  final Color valueColor;
  final String change;
  final Color changeColor;
  final double pointer;
  final List<String> ticks;
  final List<String> labels;
  final dynamic explain;
  const _SentimentCard({
    required this.label, required this.hint, required this.value, required this.valueColor,
    required this.change, required this.changeColor, required this.pointer,
    required this.ticks, required this.labels, required this.explain,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: sans(13, w: FontWeight.w600))),
              Text(
                value,
                style: sans(24, w: FontWeight.w700, ls: -0.4, color: valueColor)
                    .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
          Text(hint, style: sans(11, color: C.inkLight)),
          if (change.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(change, style: mono(12, w: FontWeight.w600, color: changeColor)),
          ],
          const SizedBox(height: 12),
          LayoutBuilder(builder: (ctx, cst) {
            final w = cst.maxWidth;
            return SizedBox(
              height: 16,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      // 左低右高：绿（平静/恐惧）→ 黄（中性）→ 红（恐慌/贪婪）
                      gradient: const LinearGradient(colors: [C.down, Color(0xFFE8A33D), C.up]),
                    ),
                  ),
                  Positioned(
                    left: (w * pointer - 1.5).clamp(0.0, w - 3),
                    child: Container(width: 3, height: 16, decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(2))),
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: ticks.map((t) => Text(t, style: mono(9.5, w: FontWeight.w600, color: C.inkLight))).toList(),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: labels.map((t) => Text(t, style: sans(10.5, color: C.inkLight))).toList(),
          ),
          if (_hasNote(explain)) ...[
            const SizedBox(height: 11),
            _NoteBlock(note: explain, label: '怎么读'),
          ],
        ],
      ),
    );
  }
}

/// 点评可能是新结构 {lead,concl,mech,watch} 或旧的一整段文字；判断有没有内容
bool _hasNote(dynamic n) {
  if (n == null) return false;
  if (n is Map) return n.values.any((e) => '${e ?? ''}'.trim().isNotEmpty);
  return n.toString().trim().isNotEmpty;
}

/// C 方案：米色解读块 —— 小标（「怎么看」/「怎么读」）+ lead 一行 + 结论 / 机制 / 看什么 三行（拆不出来就整段显示）
class _NoteBlock extends StatelessWidget {
  final dynamic note;
  final String label;
  const _NoteBlock({required this.note, required this.label});

  @override
  Widget build(BuildContext context) {
    final (lead, rows) = parseNote(note);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(8)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: sans(10.5, w: FontWeight.w700, color: C.accent, ls: 1.0)),
          const SizedBox(height: 4),
          if (lead.isNotEmpty) ...[
            Text(lead, style: sans(12.5, w: FontWeight.w500, h: 1.7)),
            if (rows.isNotEmpty) const SizedBox(height: 6),
          ],
          ...rows.map((r) => Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text.rich(
                  TextSpan(
                    style: sans(12.5, h: 1.7),
                    children: [
                      TextSpan(text: r.key, style: sans(11, w: FontWeight.w700, color: C.accent)),
                      const WidgetSpan(child: SizedBox(width: 5)),
                      TextSpan(text: r.value),
                    ],
                  ),
                ),
              )),
        ],
      ),
    );
  }
}

// ---------- 模块 2 ----------
class _Module2 extends StatelessWidget {
  final Map<String, dynamic>? ed;
  final VoidCallback onGenerate;
  final bool edBusy;
  const _Module2({required this.ed, required this.onGenerate, required this.edBusy});

  @override
  Widget build(BuildContext context) {
    final events = (ed?['events'] as List? ?? []).cast<Map>();
    if (events.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('今天的大事还没生成。', style: sans(13.5, color: C.inkSec)),
          const SizedBox(height: 10),
          _GenerateHint(onTap: edBusy ? null : onGenerate, text: edBusy ? 'AI 正在写…' : '用 AI 生成今日点评'),
        ],
      );
    }
    return Column(
      children: List.generate(events.length, (i) {
        final e = events[i];
        return Container(
          margin: EdgeInsets.only(bottom: i == events.length - 1 ? 0 : 14),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          decoration: BoxDecoration(
            color: C.card,
            borderRadius: BorderRadius.circular(8),
            border: const Border(left: BorderSide(color: C.accent, width: 4)),
            boxShadow: const [BoxShadow(color: Color(0x0A1A1A2E), blurRadius: 4)],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${i + 1}. ${e['title'] ?? ''}', style: serif(17, w: FontWeight.w700, h: 1.4)),
              const SizedBox(height: 10),
              _evRow('发生了什么：', e['what']?.toString() ?? '', e['source']?.toString()),
              const SizedBox(height: 8),
              _evRow('所以呢：', e['soWhat']?.toString() ?? '', null),
            ],
          ),
        );
      }),
    );
  }

  Widget _evRow(String label, String text, String? src) {
    return Text.rich(
      TextSpan(
        style: sans(14, h: 1.7, color: C.ink),
        children: [
          TextSpan(text: label, style: sans(14, w: FontWeight.w700, color: C.accent)),
          TextSpan(text: text),
          if (src != null && src.isNotEmpty) TextSpan(text: '（来源：$src）', style: sans(12, color: C.inkLight)),
        ],
      ),
    );
  }
}

// ---------- 模块 3 ----------
class _Module3 extends StatelessWidget {
  final Map<String, dynamic> data;
  final Map<String, dynamic>? ed;
  const _Module3({required this.data, required this.ed});

  @override
  Widget build(BuildContext context) {
    final sectors = (data['sectors'] as List? ?? []).cast<Map<String, dynamic>>();
    final gain = sectors.take(2).toList();
    final loss = sectors.reversed.take(2).toList().reversed.toList();
    final hot = (data['hot'] as List? ?? []).cast<Map<String, dynamic>>();
    final hotWhy = <String, String>{};
    if (ed?['hotWhy'] is List) {
      for (final x in (ed!['hotWhy'] as List)) {
        if (x is Map && x['code'] != null && x['why'] != null) hotWhy[x['code'].toString()] = x['why'].toString();
      }
    }
    final theme = ed?['theme'] as Map?;
    final tips = (ed?['tips'] as List? ?? []).map((e) => e.toString()).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
          child: Text.rich(
            TextSpan(
              style: sans(14, h: 1.75),
              children: [
                TextSpan(text: '主线：', style: sans(14, w: FontWeight.w700, color: C.accent)),
                TextSpan(text: theme?['main']?.toString() ?? '今日主线待 AI 生成（填好 API Key 后自动出现）。'),
                if (theme?['source'] != null) TextSpan(text: '（来源：${theme!['source']}）', style: sans(12, color: C.inkLight)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _sectorCol('领涨', gain, true)),
            const SizedBox(width: 12),
            Expanded(child: _sectorCol('下跌', loss, false)),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('🔥 今日热度最高的 5 只个股', style: sans(13, w: FontWeight.w700, color: C.inkSec)),
            const SizedBox(width: 6),
            Expanded(child: Text('数据源：富途综合热度榜', style: sans(10.5, color: C.inkLight))),
          ],
        ),
        const SizedBox(height: 8),
        ...hot.map((h) {
          final i = (h['rank'] as num? ?? 1).toInt();
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26, height: 26, alignment: Alignment.center,
                  decoration: BoxDecoration(color: i == 1 ? C.accent : C.ink, shape: BoxShape.circle),
                  child: Text('$i', style: mono(12, w: FontWeight.w700, color: Colors.white)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(h['code'].toString(), style: mono(13.5, w: FontWeight.w700)),
                          const SizedBox(width: 6),
                          Expanded(child: Text(h['name'].toString(), style: sans(12, color: C.inkSec), overflow: TextOverflow.ellipsis)),
                          Text('\$${fmtNum(h['price'] as num?)}', style: mono(13, w: FontWeight.w600)),
                          const SizedBox(width: 6),
                          Text(fmtPct(h['chgPct'] as num?), style: mono(12.5, w: FontWeight.w700, color: chgColor(h['chgPct'] as num?))),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text('热度 ${h['heat']}', style: mono(10.5, color: C.inkLight)),
                        ],
                      ),
                      if (hotWhy[h['code']] != null || h['newsTitle'] != null) ...[
                        const SizedBox(height: 4),
                        Text(hotWhy[h['code']] ?? h['newsTitle'].toString(), style: sans(12.5, color: C.inkSec, h: 1.5), maxLines: 3, overflow: TextOverflow.ellipsis),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
        if (tips.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(color: C.tipBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.tipBorder)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('两个提醒', style: serif(16, w: FontWeight.w700, color: C.tipInk)),
                const SizedBox(height: 8),
                ...tips.map((t) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('⚠ ', style: sans(13, w: FontWeight.w700, color: C.gold)),
                          Expanded(child: Text(t, style: sans(13, color: C.ink, h: 1.65))),
                        ],
                      ),
                    )),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _sectorCol(String title, List<Map<String, dynamic>> items, bool up) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: sans(12, w: FontWeight.w700, color: C.inkLight, ls: 1.0)),
        const SizedBox(height: 8),
        ...items.map((s) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                color: C.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border(
                  left: BorderSide(color: up ? C.up : C.down, width: 3),
                  top: const BorderSide(color: C.border),
                  right: const BorderSide(color: C.border),
                  bottom: const BorderSide(color: C.border),
                ),
              ),
              child: Row(
                children: [
                  Expanded(child: Text(s['name'].toString(), style: sans(13, w: FontWeight.w600), overflow: TextOverflow.ellipsis)),
                  Text(fmtPct(s['chgPct'] as num?), style: mono(12.5, w: FontWeight.w700, color: up ? C.up : C.down)),
                ],
              ),
            )),
      ],
    );
  }
}

// ---------- 模块 4 ----------
class _Module4 extends StatefulWidget {
  final List<Map<String, dynamic>> watchlist;
  final Map<String, dynamic>? ed;
  final Future<void> Function(String code) onAdd;
  final Future<void> Function(String code) onRemove;
  final Future<void> Function() onReset;
  final String? msg;
  final bool busy;
  final bool isCustom;
  const _Module4({
    required this.watchlist, required this.ed, required this.onAdd, required this.onRemove,
    required this.onReset, required this.msg, required this.busy, required this.isCustom,
  });

  @override
  State<_Module4> createState() => _Module4State();
}

class _Module4State extends State<_Module4> {
  final _ctrl = TextEditingController();
  final Map<String, GlobalKey> _stockKeys = {};
  final Set<String> _openStocks = {};
  bool _editing = false;

  void _setEditing(bool v) {
    FocusScope.of(context).unfocus();
    setState(() {
      _editing = v;
      if (v) _openStocks.clear();
    });
  }

  Widget _pillBtn(String text, {VoidCallback? onTap, bool filled = false}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: filled ? C.accent : C.bgSec,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(text, style: sans(13, w: FontWeight.w700, color: filled ? Colors.white : C.inkSec)),
      ),
    );
  }

  Widget _inputRow() {
    return Row(
      key: const ValueKey('inputRow'),
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            textCapitalization: TextCapitalization.characters,
            onSubmitted: (_) => _add(),
            style: sans(14),
            decoration: InputDecoration(
              isDense: true,
              hintText: '加一只美股：输入代码，如 GOOG',
              hintStyle: sans(13, color: C.inkLight),
              contentPadding: const EdgeInsets.only(bottom: 7),
              enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: C.border)),
              focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: C.accent, width: 1.5)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _pillBtn('添加', onTap: widget.busy ? null : _add, filled: true),
        const SizedBox(width: 6),
        _pillBtn('编辑', onTap: () => _setEditing(true)),
      ],
    );
  }

  Widget _doneRow() {
    return Row(
      key: const ValueKey('doneRow'),
      children: [
        const Spacer(),
        _pillBtn('完成', onTap: () => _setEditing(false), filled: true),
      ],
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _toggleStock(String code) {
    final opening = !_openStocks.contains(code);
    setState(() {
      if (opening) {
        _openStocks.add(code);
      } else {
        _openStocks.remove(code);
      }
    });
    if (opening) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _stockKeys[code]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic, alignment: 0.02);
        }
      });
    }
  }

  Future<void> _add() async {
    final code = _ctrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    _ctrl.clear();
    FocusScope.of(context).unfocus();
    await widget.onAdd(code);
  }

  @override
  Widget build(BuildContext context) {
    final stocks = (widget.ed?['stocks'] as Map?) ?? {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.centerLeft,
            children: [...previous, if (current != null) current],
          ),
          child: _editing ? _doneRow() : _inputRow(),
        ),
        if (widget.msg != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            child: Text(widget.msg!, style: sans(12.5, color: C.accent)),
          ),
        const SizedBox(height: 14),
        ...widget.watchlist.map((w) {
          final code = w['code'].toString();
          final note = stocks[code] as Map?;
          final pending = w['pending'] == true;
          return _StockCard(
            key: _stockKeys.putIfAbsent(code, () => GlobalKey()),
            code: code,
            name: w['name'].toString(),
            isLocal: w['local'] == true,
            pending: pending,
            price: w['price'] as num?,
            chg: w['chg'] as num?,
            chgPct: w['chgPct'] as num?,
            editing: _editing,
            expanded: _openStocks.contains(code),
            onToggle: () => _toggleStock(code),
            onRemove: () => widget.onRemove(code),
            body: pending
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(height: 1, color: C.border, margin: const EdgeInsets.only(bottom: 10)),
                      const _TableSection('AI 点评', accent: true),
                      if (note != null) ...[
                        _tableRow('最新动态', note['latest']?.toString() ?? '', strong: true),
                        _tableRow('基本面', note['fundamental']?.toString() ?? '', strong: true),
                        _tableRow('估值', note['peNote']?.toString() ?? '', strong: true),
                        _tableRow('结论', note['verdict']?.toString() ?? '', strong: true),
                      ] else
                        _tableRow('最新动态', '填好 API Key 后点「保存并生成今日点评」，AI 会为每只自选股（含新加的）写「最新动态 / 基本面 / 估值 / 结论」。', strong: true),
                      const SizedBox(height: 12),
                      const _TableSection('盘面数据'),
                      _tableRow('技术面', _tech(w)),
                      _tableRow('资金面', _funds(w)),
                      _tableRow('52周位置', _pos(w) + (w['pe'] != null ? '；PE（滚动）约 ${(w['pe'] as num).toStringAsFixed(1)} 倍。' : '')),
                    ],
                  ),
          );
        }),
      ],
    );
  }

  Widget _tableRow(String label, String text, {bool strong = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF0EAE1)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 56,
            child: Text(label, style: sans(11.5, w: strong ? FontWeight.w700 : FontWeight.w600, color: strong ? C.ink : C.inkSec, h: 1.5)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: sans(13, h: 1.7))),
        ],
      ),
    );
  }

  String _tech(Map<String, dynamic> w) {
    final price = w['price'] as num?;
    final ma5 = w['ma5'] as num?, ma20 = w['ma20'] as num?, ma60 = w['ma60'] as num?;
    if (price == null || ma5 == null || ma20 == null) return '均线数据不足。';
    int above = 0;
    for (final m in [ma5, ma20, ma60]) {
      if (m != null && price >= m) above++;
    }
    final mas = '5日线 \$${ma5.toStringAsFixed(1)}、20日线 \$${ma20.toStringAsFixed(1)}${ma60 != null ? '、60日线 \$${ma60.toStringAsFixed(1)}' : ''}';
    if (above == 3) return '股价运行在 5/20/60 日所有均线上方（$mas），短中期趋势偏强。';
    if (above == 0) return '股价跌破 5/20/60 日所有均线（$mas），短中期趋势偏弱。';
    return '股价站上 $above/3 条均线（$mas），方向还没定。';
  }

  String _funds(Map<String, dynamic> w) {
    final vol = w['vol'] as num?;
    final avg = w['volAvg5'] as num?;
    if (vol == null || avg == null || avg == 0) return '成交量数据不足。';
    final r = vol / avg;
    final v = vol >= 1e8 ? '${(vol / 1e8).toStringAsFixed(2)} 亿股' : '${(vol / 1e6).toStringAsFixed(0)} 百万股';
    if (r >= 1.3) return '成交量 $v，是前 5 日均量的 ${r.toStringAsFixed(1)} 倍，明显放量。';
    if (r <= 0.7) return '成交量 $v，只有前 5 日均量的 ${r.toStringAsFixed(1)} 倍，缩量。';
    return '成交量 $v，约为前 5 日均量的 ${r.toStringAsFixed(1)} 倍，量能平稳。';
  }

  String _pos(Map<String, dynamic> w) {
    final pos = w['pos52'] as num?;
    final hi = w['hi52'] as num?, lo = w['lo52'] as num?;
    if (pos == null) return '52 周区间数据不足。';
    String where;
    if (pos >= 85) {
      where = '靠近 52 周高位';
    } else if (pos >= 60) {
      where = '偏高位';
    } else if (pos >= 40) {
      where = '区间中段';
    } else if (pos >= 15) {
      where = '偏低位';
    } else {
      where = '贴近 52 周底';
    }
    return '$where（${pos.toStringAsFixed(0)}%，区间 \$${fmtNum(lo)} – \$${fmtNum(hi)}）。';
  }
}

class _TableSection extends StatelessWidget {
  final String text;
  final bool accent;
  const _TableSection(this.text, {this.accent = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text, style: sans(10.5, w: FontWeight.w700, color: accent ? C.accent : C.inkLight, ls: 1.2)),
      );
}

class _StockCard extends StatefulWidget {
  final String code;
  final String name;
  final bool isLocal;
  final bool pending;
  final bool expanded;
  final num? price;
  final num? chg;
  final num? chgPct;
  final bool editing;
  final VoidCallback onToggle;
  final VoidCallback onRemove;
  final Widget? body;
  const _StockCard({
    super.key, required this.code, required this.name, required this.isLocal, required this.pending,
    required this.expanded, required this.price, this.chg, this.chgPct, this.editing = false,
    required this.onToggle, required this.onRemove, this.body,
  });

  @override
  State<_StockCard> createState() => _StockCardState();
}

class _StockCardState extends State<_StockCard> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _size;
  late final Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: widget.expanded ? 1 : 0,
    );
    _size = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    _fade = CurvedAnimation(parent: _ctrl, curve: const Interval(0.15, 1.0, curve: Curves.easeOut), reverseCurve: const Interval(0.0, 0.85, curve: Curves.easeIn));
  }

  @override
  void didUpdateWidget(covariant _StockCard old) {
    super.didUpdateWidget(old);
    if (widget.expanded != old.expanded) {
      if (widget.expanded) {
        _ctrl.forward();
      } else {
        _ctrl.reverse();
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final expanded = widget.expanded;
    final pct = widget.chgPct;
    final col = chgColor(pct);
    final chipBg = (pct == null || pct == 0) ? C.inkLight : (pct > 0 ? C.up : C.down);
    final chg = widget.chg;
    final chgTxt = chg == null ? '' : '${chg > 0 ? '+' : ''}${chg.toStringAsFixed(2)}';
    final tnum = const [FontFeature.tabularFigures()];

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: C.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: C.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            // 必须是透明：不透明的 Material 会把外层 Container 圆角边框的弧线盖掉（看起来像角被裁了）
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.editing ? null : widget.onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 表头一行：左 名字（衬线大字）｜右 价格 + 涨跌额 + 涨跌幅色块 + 箭头
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(widget.name, style: serif(16.5, w: FontWeight.w700, h: 1.25), maxLines: 1),
                          ),
                        ),
                        const SizedBox(width: 5),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.centerRight,
                            children: [...previous, if (current != null) current],
                          ),
                          transitionBuilder: (child, anim) => FadeTransition(
                            opacity: anim,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.85, end: 1).animate(anim),
                              child: child,
                            ),
                          ),
                          child: widget.editing
                              ? GestureDetector(
                                  key: const ValueKey('editX'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onRemove,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    alignment: Alignment.center,
                                    decoration: const BoxDecoration(color: Color(0xFFFAEEF1), shape: BoxShape.circle),
                                    child: const Icon(Icons.close, size: 16, color: C.accent),
                                  ),
                                )
                              : Row(
                                  key: const ValueKey('priceRow'),
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    if (widget.pending)
                                      Text('加载中…', style: sans(12, color: C.inkLight))
                                    else ...[
                                      Text(
                                        '\$${fmtNum(widget.price)}',
                                        style: sans(13.5, w: FontWeight.w700, h: 1.15).copyWith(fontFeatures: tnum),
                                      ),
                                      if (chgTxt.isNotEmpty) ...[
                                        const SizedBox(width: 4),
                                        Text(chgTxt, style: sans(13.5, w: FontWeight.w600, color: col, h: 1.15).copyWith(fontFeatures: tnum)),
                                      ],
                                      const SizedBox(width: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                        decoration: BoxDecoration(color: chipBg, borderRadius: BorderRadius.circular(5)),
                                        child: Text(
                                          fmtPct(pct),
                                          style: sans(13.5, w: FontWeight.w700, color: Colors.white, h: 1.15).copyWith(fontFeatures: tnum),
                                        ),
                                      ),
                                    ],
                                    AnimatedBuilder(
                                      animation: _ctrl,
                                      builder: (_, __) => Transform.rotate(
                                        angle: _ctrl.value * 3.141592653589793,
                                        child: const Icon(Icons.keyboard_arrow_down, size: 16, color: C.inkLight),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 1),
                    Text(widget.code, style: mono(14, w: FontWeight.w600, color: C.inkSec, h: 1.2)),
                  ],
                ),
              ),
            ),
          ),
          if (widget.body != null)
            ClipRect(
              child: SizeTransition(
                sizeFactor: _size,
                axisAlignment: -1.0,
                child: FadeTransition(
                  opacity: _fade,
                  child: IgnorePointer(
                    ignoring: !expanded,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                      child: widget.body,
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

// ---------- 模块 5 ----------
class _Module5 extends StatelessWidget {
  final Map<String, dynamic> data;
  final Map<String, dynamic>? ed;
  const _Module5({required this.data, required this.ed});

  @override
  Widget build(BuildContext context) {
    final cal = futureCalendar(data['calendar'] as List? ?? []);
    final rawImpacts = (ed?['calendarImpacts'] as List? ?? []).map((e) => e.toString()).toList();
    // 点评里的日历解读是按顺序对应的；条数对不上就不用（数据换了但点评是旧的）
    final impacts = rawImpacts.length == cal.length ? rawImpacts : const <String>[];
    if (cal.isEmpty) return Text('接下来暂无已登记的日程。', style: sans(13, color: C.inkSec));
    return Column(
      children: List.generate(cal.length, (i) {
        final c = cal[i];
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(border: Border(bottom: i == cal.length - 1 ? BorderSide.none : const BorderSide(color: C.border))),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 62,
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(8)),
                child: Column(
                  children: [
                    Text(c['md'].toString(), style: mono(14, w: FontWeight.w700, color: Colors.white)),
                    Text(c['weekday'].toString(), style: sans(10.5, color: Colors.white70)),
                    Text(c['tz']?.toString() ?? '美东', style: sans(9, color: Colors.white54)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c['title'].toString(), style: sans(15, w: FontWeight.w700)),
                    if ((c['usChip'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.border)),
                            child: Text(c['usChip'].toString(), style: sans(11, w: FontWeight.w600, color: C.inkSec)),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: C.accent, borderRadius: BorderRadius.circular(20)),
                            child: Text(c['hkChip'].toString(), style: sans(11, w: FontWeight.w600, color: Colors.white)),
                          ),
                        ],
                      ),
                    ] else if ((c['us'] ?? '').toString().isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text('${c['us']} → ${c['hk']}', style: sans(11.5, w: FontWeight.w500, color: C.accent, h: 1.55)),
                    ],
                    const SizedBox(height: 4),
                    Text(c['desc'].toString(), style: sans(12.5, color: C.inkSec, h: 1.6)),
                    if (i < impacts.length && impacts[i].isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text.rich(
                        TextSpan(
                          style: sans(12.5, h: 1.6),
                          children: [
                            TextSpan(text: '所以呢：', style: sans(12.5, w: FontWeight.w700, color: C.accent)),
                            TextSpan(text: impacts[i]),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}

// ---------- 模块 6 ----------
Color _invColor(Map? m, String k) {
  final v = m?[k];
  if (v is num) return chgColor(-v);
  return C.inkLight;
}

class _Module6 extends StatelessWidget {
  final Map<String, dynamic> data;
  final Map<String, dynamic>? ed;
  const _Module6({required this.data, required this.ed});

  @override
  Widget build(BuildContext context) {
    final m = (data['metrics'] as Map?) ?? {};
    final n = (ed?['metrics'] as Map?) ?? {};
    final tr = m['us10y'] as Map?;
    final t2 = m['us2y'] as Map?;
    final sp = m['spread'] as Map?;
    final dxy = m['dxy'] as Map? ?? {};
    final wti = m['wti'] as Map? ?? {};
    final gold = m['gold'] as Map? ?? {};
    final btc = m['btc'] as Map? ?? {};
    final fed = m['fedFunds'] as Map?;
    final pce = m['corePce'] as Map?;

    String bp(num? pp) => pp == null ? '—' : '${pp >= 0 ? '+' : ''}${(pp * 100).toStringAsFixed(1)}bp';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _groupTitle('第一组：资金成本与美元（股票贵不贵）'),
        _MetricCard(
          name: '10 年期美债收益率', hint: '（全球资产的基准利率）',
          value: tr == null ? '—' : '${(tr['value'] as num).toStringAsFixed(2)}%',
          change: tr == null ? '—' : bp(tr['chgPp'] as num?),
          changeColor: _invColor(tr, 'chgPp'),
          macro: true,
          explain: n['us10y']?.toString() ?? '',
          source: tr == null ? '' : '美国财政部 CMT（${tr['date']}）',
        ),
        _MetricCard(
          name: '2 年期美债收益率', hint: '（短端的决心）',
          value: t2 == null ? '—' : '${(t2['value'] as num).toStringAsFixed(2)}%',
          change: t2 == null ? '—' : bp(t2['chgPp'] as num?),
          changeColor: _invColor(t2, 'chgPp'),
          macro: true,
          explain: n['us2y']?.toString() ?? '',
          source: t2 == null ? '' : '美国财政部 CMT（${t2['date']}）',
        ),
        _MetricCard(
          name: '美元指数 DXY', hint: '（美元强弱）',
          value: dxy['value'] == null ? '—' : (dxy['value'] as num).toStringAsFixed(3),
          change: fmtPct(dxy['chgPct'] as num?),
          changeColor: _invColor(dxy, 'chgPct'),
          explain: n['dxy']?.toString() ?? '',
          source: 'ICE 美元指数（CNBC）',
        ),
        const SizedBox(height: 6),
        _groupTitle('第二组：经济周期与政策预期（会不会再加息）'),
        _MetricCard(
          name: '核心 PCE 同比', hint: '（通胀底色）',
          value: pce == null ? '—' : '${pce['yoy']}%',
          change: pce == null ? '' : '${pce['month']} 数据',
          changeColor: C.inkLight,
          macro: true,
          explain: n['corePce']?.toString() ?? '',
          source: '美国 BEA${m['corePceSource'] != null ? '（${m['corePceSource']}）' : ''}',
        ),
        _MetricCard(
          name: '联邦基金利率', hint: '（政策利率）',
          value: fed == null ? '—' : fed['range'].toString(),
          change: '',
          changeColor: C.inkLight,
          macro: true,
          explain: n['fedFunds']?.toString() ?? '',
          source: '美联储 FOMC 声明${fed?['note'] != null ? '（${fed!['note']}）' : ''}',
        ),
        _MetricCard(
          name: '2Y-10Y 美债利差', hint: '（衰退预警灯）',
          value: sp == null ? '—' : '${(sp['value'] as num) >= 0 ? '+' : ''}${(sp['value'] as num).toStringAsFixed(2)}%',
          change: sp == null ? '' : '10Y − 2Y',
          changeColor: C.inkLight,
          macro: true,
          explain: n['spread']?.toString() ?? '',
          source: '10Y − 2Y（美国财政部 CMT）',
        ),
        const SizedBox(height: 6),
        _groupTitle('第三组：通胀、地缘与风险偏好（有没有黑天鹅）'),
        _MetricCard(
          name: 'WTI 原油', hint: '（通胀与地缘供给）',
          value: wti['value'] == null ? '—' : '\$${(wti['value'] as num).toStringAsFixed(2)}',
          change: fmtPct(wti['chgPct'] as num?),
          changeColor: chgColor(wti['chgPct'] as num?),
          explain: n['wti']?.toString() ?? '',
          source: 'NYMEX WTI（CNBC）',
        ),
        _MetricCard(
          name: '黄金', hint: '（避险/抗通胀）',
          value: gold['value'] == null ? '—' : '\$${fmtNum(gold['value'] as num?)}',
          change: fmtPct(gold['chgPct'] as num?),
          changeColor: chgColor(gold['chgPct'] as num?),
          explain: n['gold']?.toString() ?? '',
          source: 'COMEX 黄金（CNBC）',
        ),
        _MetricCard(
          name: '比特币 BTC', hint: '（风险偏好/流动性）',
          value: btc['value'] == null ? '—' : '\$${fmtNum(btc['value'] as num?, d: 0)}',
          change: fmtPct(btc['chgPct'] as num?),
          changeColor: chgColor(btc['chgPct'] as num?),
          explain: n['btc']?.toString() ?? '',
          source: 'CoinGecko / CNBC',
        ),
        const SizedBox(height: 18),
        Text('三句话串起来看', style: sans(11, w: FontWeight.w700, color: C.inkLight, ls: 1.2)),
        const SizedBox(height: 10),
        if (n['sum1'] == null)
          Text('填好 API Key 后，AI 会把这三组指标串成三句话。', style: sans(13.5, color: C.inkSec, h: 1.7))
        else ...[
          _numberedPara('1', '第一组', n['sum1'].toString()),
          if (n['sum2'] != null) _numberedPara('2', '第二组', n['sum2'].toString()),
          if (n['sum3'] != null) _numberedPara('3', '第三组', n['sum3'].toString()),
          if (n['chain'] != null)
            Container(
              margin: const EdgeInsets.only(top: 2),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(8)),
              child: Text.rich(
                TextSpan(
                  style: sans(13.5, h: 1.7),
                  children: [
                    TextSpan(text: '记一条链：', style: sans(13.5, w: FontWeight.w700, color: C.accent)),
                    TextSpan(text: n['chain'].toString()),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _numberedPara(String num, String head, String body) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(top: 2, right: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.accent, width: 1.5)),
            child: Text(num, style: sans(12, w: FontWeight.w700, color: C.accent)),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: sans(14, h: 1.8),
                children: [
                  TextSpan(text: '$head：', style: sans(14, w: FontWeight.w700)),
                  TextSpan(text: body),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupTitle(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 10, top: 6),
        child: Text(t, style: sans(12, w: FontWeight.w700, color: C.inkLight, ls: 0.6)),
      );
}

class _MetricCard extends StatelessWidget {
  final String name;
  final String hint;
  final String value;
  final String change;
  final Color changeColor;
  final String explain;
  final String source;
  final bool macro;
  const _MetricCard({
    required this.name, required this.hint, required this.value, required this.change,
    required this.changeColor, required this.explain, required this.source, this.macro = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: macro ? C.macroBg : C.bg,
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: macro ? const BorderSide(color: C.gold, width: 3) : const BorderSide(color: C.border),
          top: const BorderSide(color: C.border),
          right: const BorderSide(color: C.border),
          bottom: const BorderSide(color: C.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: name, style: sans(12, w: FontWeight.w600, color: C.inkSec)),
            TextSpan(text: ' $hint', style: sans(11, color: C.inkLight)),
          ])),
          const SizedBox(height: 5),
          Text(value, style: mono(23, w: FontWeight.w700, h: 1.1)),
          if (change.isNotEmpty) Text(change, style: mono(12.5, w: FontWeight.w700, color: changeColor)),
          if (explain.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(explain, style: sans(12.5, color: C.inkSec, h: 1.55)),
          ],
          if (source.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('来源：$source', style: sans(11, color: C.inkLight)),
          ],
        ],
      ),
    );
  }
}

// ---------- 其他 ----------
class _EditorialStatus extends StatelessWidget {
  final String? edError;
  final bool edBusy;
  final bool isSample;
  const _EditorialStatus({required this.edError, required this.edBusy, this.isSample = false});
  @override
  Widget build(BuildContext context) {
    if (edError != null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
        child: Text('点评生成失败：$edError', style: sans(12.5, color: C.accent, h: 1.6)),
      );
    }
    if (isSample) {
      return Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.bgSec, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.border)),
        child: Text('以上点评是内置样例（和当天的数据快照一起生成）。填好 API Key 后，右上角 ⚙ →「保存并生成今日点评」，就会换成你自己的模型写的版本。',
            style: sans(12.5, color: C.inkSec, h: 1.6)),
      );
    }
    return const SizedBox.shrink();
  }
}

class _Footer extends StatelessWidget {
  final Map<String, dynamic> data;
  const _Footer({required this.data});

  @override
  Widget build(BuildContext context) {
    final sources = (data['sources'] as List? ?? []).map((e) => e.toString()).toList();
    final gen = (data['generatedAt'] as String?) ?? '';
    String upd = '';
    if (gen.length >= 16) {
      upd = '数据生成于 ${gen.substring(0, 10)} ${gen.substring(11, 16)}';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('数据来源', style: sans(11, w: FontWeight.w600, color: C.inkLight, ls: 1.0)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: sources
              .map((s) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: C.bgSec,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: C.border),
                    ),
                    child: Text(s, style: sans(11.5, color: C.inkSec)),
                  ))
              .toList(),
        ),
        if (upd.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(upd, style: sans(11.5, color: C.inkLight)),
        ],
      ],
    );
  }
}


/// 一个板块的正文选区
class QuoteSel {
  final String scope;
  final String text;
  const QuoteSel(this.scope, this.text);
}

class AskQuote {
  final String scope;
  final String text;
  const AskQuote(this.scope, this.text);
}

/// 给一个板块正文包上「可长按选中」
class _SelectableBlock extends StatelessWidget {
  final String scope;
  final int resetTick; // 变化 = 重建 SelectionArea，丢掉当前选区
  final void Function(String scope, String text) onSelect;
  final Widget child;
  const _SelectableBlock({required this.scope, required this.resetTick, required this.onSelect, required this.child});

  @override
  Widget build(BuildContext context) {
    return SelectionArea(
      key: ValueKey('$scope#$resetTick'),
      // 不要系统自带的「复制/全选」导航条：选中后只留右下角问号
      contextMenuBuilder: (context, state) => const SizedBox.shrink(),
      onSelectionChanged: (c) => onSelect(scope, c?.plainText ?? ''),
      child: child,
    );
  }
}
