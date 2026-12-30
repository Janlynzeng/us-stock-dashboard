import 'dart:convert';

import 'package:http/http.dart' as http;

import 'ledger_store.dart';

const _ua = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/131 Mobile Safari/537.36';

double? _num(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  final s = v.toString().replaceAll(',', '').replaceAll('%', '').replaceAll('+', '').trim();
  if (s.isEmpty) return null;
  return double.tryParse(s);
}

/// 一条实时行情
class RtQuote {
  final String symbol; // CNBC 符号：MU / .SPX / .VIX
  final String name;
  final double? last; // 最新价（交易时段外=上一收盘）
  final double? change;
  final double? chgPct;
  final double? prev;
  final String lastTime; // 如 2026-12-29 / 2026-12-30T04:27:39.944-0500
  final String status; // PRE_MKT / POST_MKT / REG_MKT / CLOSED ...
  final String? extType; // 盘前/盘后类型
  final double? extLast;
  final double? extChgPct;
  final String? extTime; // 如 4:27 AM EST

  RtQuote({
    required this.symbol,
    required this.name,
    this.last,
    this.change,
    this.chgPct,
    this.prev,
    this.lastTime = '',
    this.status = '',
    this.extType,
    this.extLast,
    this.extChgPct,
    this.extTime,
  });
}

/// 一次拉取的整包行情
class RealtimeSnapshot {
  final DateTime fetchedAt;
  final Map<String, RtQuote> quotes;
  final String source;
  final List<String> watchSyms; // 这次拉取时带上的自选股
  final List<String> holdSyms; // 这次拉取时带上的台账持仓

  RealtimeSnapshot({
    required this.fetchedAt,
    required this.quotes,
    this.source = 'CNBC',
    this.watchSyms = const [],
    this.holdSyms = const [],
  });
}

/// 实时行情：只在前台、只在用户手动刷新 / 打开问答 / 提问时拉，不做定时轮询。
class RealtimeHub {
  static RealtimeSnapshot? latest;

  static const List<String> indexSyms = ['.SPX', '.IXIC', '.DJI', '.VIX'];

  // 指数的腾讯备选代码
  static const _txIndex = {'.SPX': 'usINX', '.IXIC': 'usIXIC', '.DJI': 'usDJI'};

  static String cnbcSym(String code) {
    final c = code.trim().toUpperCase();
    if (c.startsWith('.')) return c;
    return c;
  }

  /// 最新快照；超过 [maxAge] 就重新拉（拉失败退回旧快照）
  static Future<RealtimeSnapshot?> ensureFresh({List<String> watchCodes = const [], Duration maxAge = const Duration(seconds: 20)}) async {
    final cur = latest;
    if (cur != null && DateTime.now().difference(cur.fetchedAt) < maxAge) return cur;
    try {
      return await fetchFresh(watchCodes: watchCodes);
    } catch (_) {
      return latest;
    }
  }

  /// 从 CNBC 拉一次：3 大指数 + VIX + 自选股 + 台账持仓；失败则退回腾讯。
  static Future<RealtimeSnapshot> fetchFresh({List<String> watchCodes = const []}) async {
    final watch = watchCodes.map((c) => cnbcSym(c)).where((c) => c.isNotEmpty).toSet();
    final holds = <String>{};
    try {
      final l = await loadLedger();
      holds.addAll(l.visibleHoldings.map((h) => cnbcSym(h.ticker)));
    } catch (_) {}
    final syms = <String>{...indexSyms, ...watch, ...holds}.toList();

    final quotes = <String, RtQuote>{};
    String source = 'CNBC';
    try {
      for (var i = 0; i < syms.length; i += 25) {
        quotes.addAll(await _fetchCnbc(syms.sublist(i, i + 25 > syms.length ? syms.length : i + 25)));
      }
    } catch (_) {
      quotes.clear();
    }
    if (quotes.isEmpty) {
      source = '腾讯行情';
      quotes.addAll(await _fetchTencent(syms));
    }
    if (quotes.isEmpty) throw Exception('实时行情拿不到');
    final snap = RealtimeSnapshot(
      fetchedAt: DateTime.now(),
      quotes: quotes,
      source: source,
      watchSyms: watch.toList(),
      holdSyms: holds.toList(),
    );
    latest = snap;
    return snap;
  }

  static Future<Map<String, RtQuote>> _fetchCnbc(List<String> syms) async {
    final s = syms.map(Uri.encodeComponent).join('%7C');
    final url = 'https://quote.cnbc.com/quote-html-webservice/restQuote/symbolType/symbol'
        '?symbols=$s&requestMethod=itv&noform=1&partnerId=2&fund=1&exthrs=1&output=json&events=1';
    final r = await http.get(Uri.parse(url), headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 12));
    if (r.statusCode != 200) throw Exception('CNBC ${r.statusCode}');
    return parseCnbcQuotes(utf8.decode(r.bodyBytes, allowMalformed: true));
  }

  /// 腾讯备选：个股 usMU、指数 usINX，VIX 腾讯是旧值不用
  static Future<Map<String, RtQuote>> _fetchTencent(List<String> syms) async {
    final out = <String, RtQuote>{};
    final map = <String, String>{}; // tx code -> cnbc symbol
    for (final s in syms) {
      if (s == '.VIX') continue;
      final tx = _txIndex[s] ?? 'us$s';
      map[tx] = s;
    }
    final keys = map.keys.toList();
    for (var i = 0; i < keys.length; i += 25) {
      final chunk = keys.sublist(i, i + 25 > keys.length ? keys.length : i + 25);
      final r = await http.get(Uri.parse('https://qt.gtimg.cn/q=${chunk.join(',')}'),
          headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) continue;
      final txt = utf8.decode(r.bodyBytes, allowMalformed: true);
      for (final line in txt.split(';')) {
        final t = line.trim();
        if (!t.startsWith('v_')) continue;
        final eq = t.indexOf('=');
        if (eq < 0) continue;
        final key = t.substring(2, eq).trim();
        final f = t.substring(eq + 1).trim().replaceAll('"', '').split('~');
        if (f.length < 40) continue;
        final sym = map[key];
        if (sym == null) continue;
        out[sym] = RtQuote(
          symbol: sym,
          name: f[1],
          last: _num(f[3]),
          prev: _num(f[4]),
          change: _num(f[31]),
          chgPct: _num(f[32]),
          lastTime: f[30],
          status: '',
        );
      }
    }
    return out;
  }
}

String _fmtPct(double? v) => v == null ? '' : ' (${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}%)';

String _fmtPrice(double? v) => v == null ? '—' : v.toStringAsFixed(2);

/// 拼给模型的「实时行情」文本块（无快照返回空串）。watched / held 为小写对照用的符号集。
String buildRealtimePromptBlock(RealtimeSnapshot? rt) {
  if (rt == null || rt.quotes.isEmpty) return '';
  final watch = rt.watchSyms.map((e) => RealtimeHub.cnbcSym(e)).toSet();
  final hold = rt.holdSyms.map((e) => RealtimeHub.cnbcSym(e)).toSet();
  final stamp = '${rt.fetchedAt.year}-${rt.fetchedAt.month.toString().padLeft(2, '0')}-${rt.fetchedAt.day.toString().padLeft(2, '0')} '
      '${rt.fetchedAt.hour.toString().padLeft(2, '0')}:${rt.fetchedAt.minute.toString().padLeft(2, '0')}（手机本地时间）';
  final sb = StringBuffer();
  sb.writeln('【实时行情】（由 App 于 $stamp 从 ${rt.source} 拉取；标 PRE_MKT/POST_MKT 的是盘前/盘后价，交易时段外 last 是上一收盘价）');
  final idx = <String, RtQuote>{};
  for (final s in RealtimeHub.indexSyms) {
    final q = rt.quotes[s];
    if (q != null) idx[s] = q;
  }
  final names = {'.SPX': '标普500', '.IXIC': '纳斯达克综合', '.DJI': '道琼斯工业', '.VIX': '恐慌指数 VIX'};
  for (final e in idx.entries) {
    sb.writeln('- ${names[e.key] ?? e.value.name} (${e.key}): ${_fmtPrice(e.value.last)}${_fmtPct(e.value.chgPct)} [${e.value.lastTime}]');
  }
  void listStocks(String title, Set<String> set) {
    if (set.isEmpty) return;
    final lines = <String>[];
    for (final s in set) {
      final q = rt.quotes[s];
      if (q == null) continue;
      var line = '- $s ${q.name}: ${_fmtPrice(q.last)}${_fmtPct(q.chgPct)} [${q.lastTime}]';
      if (q.extType != null && q.extLast != null && (q.extType == 'PRE_MKT' || q.extType == 'POST_MKT')) {
        final tag = q.extType == 'PRE_MKT' ? '盘前' : '盘后';
        line += '；$tag ${_fmtPrice(q.extLast)}${_fmtPct(q.extChgPct)}' + (q.extTime != null && q.extTime!.isNotEmpty ? ' @${q.extTime}' : '');
      }
      lines.add(line);
    }
    if (lines.isEmpty) return;
    sb.writeln('$title');
    for (final l in lines) {
      sb.writeln(l);
    }
  }
  listStocks('自选股：', watch);
  listStocks('台账持仓：', hold.difference(watch));
  if (idx.isEmpty && watch.isEmpty && hold.isEmpty) return '';
  sb.writeln('使用规则：用户问「现在 / 实时 / 刚刚 / 盘前盘后」的报价或想要交易建议时，以本节实时行情为准（它比快照里的当日收盘更新），并说明数据的时间与来源口径（可能含盘前盘后）；涉及买卖判断仍然必须带「这不是投资建议」。');
  return sb.toString();
}


/// 解析 CNBC FormattedQuote 返回（纯函数，方便单测）
Map<String, RtQuote> parseCnbcQuotes(String body) {
  final j = jsonDecode(body) as Map<String, dynamic>;
  final raw = (j['FormattedQuoteResult'] as Map)['FormattedQuote'];
  final list = raw is List ? raw : (raw is Map ? [raw] : const []);
  final out = <String, RtQuote>{};
  for (final q in list) {
    final m = Map<String, dynamic>.from(q as Map);
    final sym = (m['symbol'] ?? '').toString();
    if (sym.isEmpty) continue;
    final ext = m['ExtendedMktQuote'] is Map ? Map<String, dynamic>.from(m['ExtendedMktQuote'] as Map) : null;
    out[sym] = RtQuote(
      symbol: sym,
      name: (m['name'] ?? m['shortName'] ?? m['altName'] ?? sym).toString(),
      last: _num(m['last']),
      change: _num(m['change']),
      chgPct: _num(m['change_pct']),
      prev: _num(m['previous_day_closing']),
      lastTime: (m['last_time'] ?? '').toString(),
      status: (m['curmktstatus'] ?? '').toString(),
      extType: ext?['type']?.toString(),
      extLast: _num(ext?['last']),
      extChgPct: _num(ext?['change_pct']),
      extTime: ext?['last_timedate']?.toString() ?? ext?['last_time']?.toString(),
    );
  }
  return out;
}
