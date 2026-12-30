import 'dart:convert';
import 'package:http/http.dart' as http;
import 'store.dart';

class EditorialResult {
  final Map<String, dynamic>? data;
  final List<String> numberIssues;
  final String? error;
  EditorialResult(this.data, this.numberIssues, this.error);
}

const String _systemPrompt = '''你是「美股新手看板」的编辑。每天美东收盘后，你要把当天美股的变化翻译成完全不懂金融的人也能看懂的投资线索。

硬性规则：
1. 只能使用【快照】里出现的数字。快照里没有的数字（点位、涨跌、百分比、日期、指标值）一律不许写，新闻标题里出现的数字也不要引用。不确定就换一种说法，不带数字。
2. 不推荐具体买卖、不给目标价、不预测点位。唯一例外是 stocks 里的「买卖区间分数」score/why（见规则 7），它只是用 0–100 表示这只股票当天在「适合买入↔观望↔适合卖出」刻度上的位置，不是操作指令。
3. 每一段解释都按同一个套路：先说结论 → 再说机制（为什么）→ 最后说「看什么 / 验证什么」。
4. 短句、白话。专业名词第一次出现时，用一句人话解释（例：「贴现率，也就是把未来钱折回今天的尺子」）。
5. 只输出一个 JSON 对象，不要 markdown 代码块、不要注释、不要多余文字。
6. indexNotes 里每一只指数、以及 vixNote、fngNote 都必须是对象，且四个字段齐全、各自独立成一句：
   lead = 事实开头（点位/涨跌等），concl = 结论，mech = 机制（为什么），watch = 看什么/验证什么。
   四个字段都不许为空，也不要把它们合成一大段文字。
7. stocks[代码] 除了四段点评，还要给两个字段：
   - score：0–100 的整数（0=极度适合买入，50=观望，100=极度适合卖出），按这只股票在「买入↔观望↔卖出」刻度上的位置自行判断，不要求与他人一致；
   - why：≤170 字，普通话讲清「为什么落在这个区间」，必须点出最关键的 1–2 个依据（估值贵不贵 / 52 周位置 / 均线趋势 / 资金面 / 当天大盘与板块环境），引用到的数字必须来自【快照】或【实时行情】【用户台账】。
   打分参考：便宜（PE 偏低、靠近 52 周低位）、趋势转强、资金流入、大盘情绪转暖 → 分数低（偏买）；贵（接近 52 周高位、PE 偏高）、趋势转弱、利好出尽 → 分数高（偏卖）；两头都不明显就给 50 左右的观望分。
   若给了【用户台账】里这只股票的成本价与持仓：深度浮盈且股价在高位 → 偏卖；明显浮亏但公司基本面未变坏、股价在低位 → 偏买；若给了【实时行情】的盘前盘后价，引用现价时用实时价并说明是盘前/盘后。
   why 里不要写出 score 的数字本身，也不要写「评分」「分数」这类字眼，就像在跟新手解释这只股票现在的处境。''';

String _schema() => '''{
 "pulse": {"one": "一句话总结今天（≤150字）", "source": "来源标签，如：新华社、东方财富"},
 "indexNotes": {
   "INX": {"lead": "事实开头（≤28字，如：标普500涨0.71%到某点位）", "concl": "结论（≤30字）", "mech": "机制/为什么（≤35字）", "watch": "看什么（≤25字）"},
   "IXIC": {"lead": "", "concl": "", "mech": "", "watch": ""},
   "DJI": {"lead": "", "concl": "", "mech": "", "watch": ""}
 },
 "vixNote": {"lead": "当前位置/读数（≤30字）", "concl": "结论（≤25字）", "mech": "机制/读法（≤30字，含阈值）", "watch": "看什么（≤25字）"},
 "fngNote": {"lead": "当前位置/读数（≤30字）", "concl": "结论（≤25字）", "mech": "机制/读法（≤30字）", "watch": "看什么（≤25字）"},
 "sentimentSummary": "两个情绪指标合起来说明什么（≤110字）",
 "events": [ {"title": "事件标题（≤22字）", "what": "发生了什么（≤140字）", "soWhat": "所以呢（≤180字）", "source": "来源"},
             {"title": "", "what": "", "soWhat": "", "source": ""},
             {"title": "", "what": "", "soWhat": "", "source": ""} ],
 "theme": {"main": "主线（≤160字，用快照里的板块涨跌与热度榜变化说话）", "source": "来源"},
 "hotWhy": [ {"code": "对应快照热度榜的代码", "why": "为什么热（≤55字）"} ],
 "tips": ["提醒一（≤75字）", "提醒二（≤75字）"],
 "stocks": {"代码": {"latest": "最新动态（≤110字）", "fundamental": "生意与关键变量（≤130字）", "peNote": "估值贵不贵（≤65字）", "verdict": "结论先行：位置+对什么敏感+往后看什么（≤170字）", "score": 50, "why": "为什么在买卖区间刻度的这个位置（≤170字，不露分数、不写评分字样）"}},
 "calendarImpacts": ["与快照 calendar 同顺序的「所以呢」（≤140字）"],
 "metrics": {"us10y": "10年期解读（≤110字）", "us2y": "2年期解读", "dxy": "美元指数解读", "corePce": "核心PCE解读",
             "fedFunds": "联邦基金利率解读", "spread": "2Y-10Y利差解读", "wti": "WTI解读", "gold": "黄金解读", "btc": "比特币解读",
             "sum1": "第一组三句话（≤120字）", "sum2": "第二组三句话（≤120字）", "sum3": "第三组三句话（≤120字）",
             "chain": "记一条链就够了（≤120字）"}
}''';

Map<String, dynamic> buildSnapshot(Map<String, dynamic> d, {List<Map<String, dynamic>>? watchlist}) {
  final m = (d['metrics'] as Map?)?.cast<String, dynamic>() ?? {};
  return {
    'marketDate': d['marketDate'],
    'indices': (d['indices'] as List? ?? []).map((e) => {
          'id': e['id'], 'name': e['name'], 'value': e['value'], 'prev': e['prev'], 'chg': e['chg'], 'chgPct': e['chgPct'],
          'high': e['high'], 'low': e['low'],
        }).toList(),
    'vix': {'value': d['vix']?['value'], 'chgPct': d['vix']?['chgPct']},
    'cryptoFng': d['cryptoFng'] == null ? null : {'value': d['cryptoFng']['value'], 'label': d['cryptoFng']['label'], 'prev': d['cryptoFng']['prev']},
    'metrics': {
      'us10y': m['us10y'] == null ? null : {'value': m['us10y']['value'], 'chgPp': m['us10y']['chgPp']},
      'us2y': m['us2y'] == null ? null : {'value': m['us2y']['value'], 'chgPp': m['us2y']['chgPp']},
      'spread': m['spread'] == null ? null : m['spread']['value'],
      'dxy': m['dxy']?['value'], 'wti': m['wti']?['value'], 'wtiChgPct': m['wti']?['chgPct'],
      'gold': m['gold']?['value'], 'goldChgPct': m['gold']?['chgPct'],
      'btc': m['btc']?['value'], 'btcChgPct': m['btc']?['chgPct'],
      'fedFunds': m['fedFunds'], 'corePce': m['corePce'],
    },
    'sectors': d['sectors'],
    'hot': (d['hot'] as List? ?? []).map((e) => {'rank': e['rank'], 'code': e['code'], 'name': e['name'], 'price': e['price'], 'chgPct': e['chgPct'], 'heat': e['heat']}).toList(),
    'watchlist': (watchlist ?? (d['watchlist'] as List? ?? []).cast<Map<String, dynamic>>()).map((e) => {
          'code': e['code'], 'name': e['name'], 'price': e['price'], 'chgPct': e['chgPct'], 'hi52': e['hi52'], 'lo52': e['lo52'],
          'pos52': e['pos52'], 'pe': e['pe'], 'ma5': e['ma5'], 'ma20': e['ma20'], 'ma60': e['ma60'],
          'vol': e['vol'], 'volAvg5': e['volAvg5'],
        }).toList(),
    'calendar': (d['calendar'] as List? ?? []).map((e) => {'date': e['date'], 'title': e['title'], 'desc': e['desc']}).toList(),
  };
}

List<Map<String, String>> buildMessages(Map<String, dynamic> data, {List<Map<String, dynamic>>? watchlist, String extraContext = ''}) {
  final snap = jsonEncode(buildSnapshot(data, watchlist: watchlist));
  final news = (data['news'] as List? ?? []).take(24).map((e) => '- [${e['source']}] ${e['title']}').join('\n');
  final extraTxt = extraContext.trim().isEmpty ? '' : '\n\n【实时行情 / 用户台账】（给 stocks 的 score 与 why 打分用，也是允许引用的数字来源）\n${extraContext.trim()}';
  final user = '''【快照】（唯一允许使用的数字来源）
$snap

【今日新闻标题】（用来判断"发生了什么"，标题里没有的事不要编）
$news$extraTxt

请按下面的 JSON 结构输出今天的内容（键名必须一致；stocks 的键必须是快照 watchlist 里每一只股票的代码；hotWhy 的 code 必须是热度榜里的代码；calendarImpacts 顺序与 calendar 一致）：
${_schema()}''';
  return [
    {'role': 'system', 'content': _systemPrompt},
    {'role': 'user', 'content': user},
  ];
}

/// 从返回文本里抠出 JSON 对象
Map<String, dynamic>? extractJson(String text) {
  var t = text.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(t);
  if (fence != null) t = fence.group(1)!.trim();
  final start = t.indexOf('{');
  final end = t.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  try {
    final j = jsonDecode(t.substring(start, end + 1));
    if (j is Map<String, dynamic>) return j;
  } catch (_) {}
  return null;
}

Set<String> _collectNumbers(dynamic v, Set<String> out) {
  if (v is num) {
    out.add(_norm(v.toString()));
    out.add(_norm(v.toStringAsFixed(2)));
    out.add(_norm(v.toStringAsFixed(1)));
    out.add(_norm(v.toStringAsFixed(0)));
  } else if (v is String) {
    for (final m in RegExp(r'-?\d[\d,]*(?:\.\d+)?').allMatches(v)) {
      out.add(_norm(m.group(0)!));
    }
  } else if (v is List) {
    for (final e in v) {
      _collectNumbers(e, out);
    }
  } else if (v is Map) {
    for (final e in v.values) {
      _collectNumbers(e, out);
    }
  }
  return out;
}

String _norm(String s) {
  var t = s.replaceAll(',', '').replaceAll('+', '').replaceAll('%', '');
  if (t.startsWith('-')) t = t.substring(1);
  if (t.contains('.')) {
    t = t.replaceFirst(RegExp(r'0+$'), '');
    t = t.replaceFirst(RegExp(r'\.$'), '');
  }
  return t;
}

/// 文字里出现的「大数字」（带小数或 ≥100）必须能在快照里找到
/// 放行三类误报：0–100 的量程/刻度（如「0 到 100 的情绪温度计」）、
/// 快照数值的四舍五入写法（7418.97 → 7420）、与快照值相差 ≤0.5% 的近似写法。
List<String> checkNumbers(Map<String, dynamic> editorial, Map<String, dynamic> data,
    {List<Map<String, dynamic>>? watchlist, List<String> extraSources = const []}) {
  final snap = buildSnapshot(data, watchlist: watchlist);
  final allowed = <String>{};
  _collectNumbers(snap, allowed);
  for (final t in extraSources) {
    _collectNumbers(t, allowed);
  }
  final allowedVals = <double>[];
  void collectVals(dynamic v) {
    if (v is num) {
      allowedVals.add(v.toDouble());
    } else if (v is String) {
      for (final m in RegExp(r'-?\d[\d,]*(?:\.\d+)?').allMatches(v)) {
        final d = double.tryParse(m.group(0)!.replaceAll(',', ''));
        if (d != null) allowedVals.add(d);
      }
    } else if (v is List) {
      for (final e in v) {
        collectVals(e);
      }
    } else if (v is Map) {
      for (final e in v.values) {
        collectVals(e);
      }
    }
  }

  collectVals(snap);
  for (final t in extraSources) {
    collectVals(t);
  }
  // 允许 0–100 的小整数（含情绪温度计的 0–100 量程写法）& 年份
  for (var i = 0; i <= 100; i++) {
    allowed.add('$i');
  }
  for (var y = 2020; y <= 2032; y++) {
    allowed.add('$y');
  }
  bool roundedFrom(double x) {
    for (final a in allowedVals) {
      if ((x - a).abs() <= a.abs() * 0.005) return true; // ±0.5% 近似/四舍五入
      for (final step in [10.0, 100.0, 1000.0]) {
        if ((a / step).roundToDouble() * step == x) return true; // 取整到十/百/千位
      }
    }
    return false;
  }

  final issues = <String>{};
  void scan(dynamic v) {
    if (v is String) {
      for (final m in RegExp(r'\d[\d,]*(?:\.\d+)?').allMatches(v)) {
        final raw = _norm(m.group(0)!);
        final x = double.tryParse(raw);
        final isBig = raw.contains('.') || (x ?? 0) >= 100;
        if (!isBig) continue;
        if (allowed.contains(raw)) continue;
        if (x != null && roundedFrom(x)) continue;
        issues.add(m.group(0)!);
      }
    } else if (v is List) {
      for (final e in v) {
        scan(e);
      }
    } else if (v is Map) {
      for (final e in v.values) {
        scan(e);
      }
    }
  }

  scan(editorial);
  return issues.toList();
}

/// 「开启思考」时要往请求体里塞的参数，按常见程度排序；不支持的格式接口一般回 400/422，就试下一种
const List<Map<String, String>> _thinkFormats = [
  {'name': 'reasoning_effort', 'payload': ''}, // 特殊标记，实际 payload 见 _thinkPayload
  {'name': 'thinking', 'payload': ''},
  {'name': 'enable_thinking', 'payload': ''},
  {'name': 'chat_template_kwargs', 'payload': ''},
];

Map<String, dynamic> _thinkPayload(String name) {
  switch (name) {
    case 'reasoning_effort':
      return {'reasoning_effort': 'medium'};
    case 'thinking':
      return {
        'thinking': {'type': 'enabled'}
      };
    case 'enable_thinking':
      return {'enable_thinking': true};
    case 'chat_template_kwargs':
      return {
        'chat_template_kwargs': {'thinking': true}
      };
  }
  return {};
}

Future<EditorialResult> generateEditorial(
  Map<String, dynamic> data,
  AppSettings s, {
  String extra = '',
  String extraContext = '',
  List<Map<String, dynamic>>? watchlist,
  void Function(int chars)? onProgress,
  void Function(bool thinking)? onPhase,
}) async {
  if (s.apiKey.trim().isEmpty) {
    return EditorialResult(null, [], '还没有填 API Key');
  }
  final base = s.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  final uri = Uri.parse('$base/chat/completions');
  final client = http.Client();
  try {
    final messages = buildMessages(data, watchlist: watchlist, extraContext: extraContext);
    if (extra.isNotEmpty) {
      messages.last['content'] = (messages.last['content'] ?? '') + '\n\n【额外要求】' + extra;
    }
    final baseBody = <String, dynamic>{
      'model': s.model.trim(),
      'messages': messages,
      'temperature': 0.4,
      'stream': true,
    };

    // 组装尝试列表：关思考 → 只有一次（不带任何思考参数）；开思考 → 依次试 4 种参数格式
    final attempts = <String>[];
    if (!s.thinking) {
      attempts.add('');
    } else {
      final saved = await Store.thinkingFormat();
      final names = _thinkFormats.map((e) => e['name']!).toList();
      if (saved != null && names.contains(saved)) {
        names.remove(saved);
        names.insert(0, saved);
      }
      attempts.addAll(names);
    }

    http.StreamedResponse? resp;
    var usedFmt = '';
    for (var i = 0; i < attempts.length; i++) {
      final fmt = attempts[i];
      final req = http.Request('POST', uri);
      req.headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${s.apiKey.trim()}',
        'Accept': 'text/event-stream',
      });
      req.body = jsonEncode({...baseBody, ...(fmt.isEmpty ? <String, dynamic>{} : _thinkPayload(fmt))});
      final r = await client.send(req).timeout(const Duration(seconds: 60));
      if (r.statusCode == 200) {
        resp = r;
        usedFmt = fmt;
        break;
      }
      final body = await r.stream.bytesToString();
      if ((r.statusCode == 400 || r.statusCode == 422) && i < attempts.length - 1) {
        continue; // 该参数格式不被支持，换下一种
      }
      final short = body.length > 160 ? body.substring(0, 160) : body;
      return EditorialResult(null, [], '接口返回 ${r.statusCode}：$short');
    }
    if (resp == null) return EditorialResult(null, [], '思考参数都不被支持，可以试着关掉「开启思考」');
    if (s.thinking && usedFmt.isNotEmpty) {
      await Store.setThinkingFormat(usedFmt);
    }

    String content = '';
    final reasoning = StringBuffer();
    final ctype = resp.headers['content-type'] ?? '';
    if (ctype.contains('event-stream')) {
      // SSE 流式：思考内容（reasoning_content）与正文分开计数，驱动顶栏进度条
      final buf = StringBuffer();
      await for (final line in resp.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 180))) {
        final t = line.trim();
        if (!t.startsWith('data:')) continue;
        final payload = t.substring(5).trim();
        if (payload == '[DONE]') break;
        try {
          final j = jsonDecode(payload);
          final choices = j['choices'];
          if (choices is List && choices.isNotEmpty) {
            final d = (choices.first as Map)['delta'];
            if (d is Map) {
              final rc = d['reasoning_content'] ?? d['reasoning'];
              if (rc is String && rc.isNotEmpty) {
                reasoning.write(rc);
                onPhase?.call(true);
              }
              if (d['content'] is String && (d['content'] as String).isNotEmpty) {
                if (reasoning.isNotEmpty) onPhase?.call(false);
                buf.write(d['content']);
                onProgress?.call(buf.length);
              }
            }
          }
        } catch (_) {}
      }
      content = buf.toString();
    } else {
      // 有些中转不认 stream，返回普通 JSON
      final body = await resp.stream.bytesToString();
      final j = jsonDecode(body) as Map<String, dynamic>;
      final msg = ((j['choices'] as List).first as Map)['message'] as Map;
      content = msg['content'] as String? ?? '';
    }
    if (content.trim().isEmpty) {
      return EditorialResult(null, [], reasoning.isEmpty ? '接口没有返回内容' : '接口只返回了思考内容，没有正文（可以关掉「开启思考」再试）');
    }
    final ed = extractJson(content);
    if (ed == null) return EditorialResult(null, [], '模型输出不是合法 JSON');
    final issues = checkNumbers(ed, data, watchlist: watchlist, extraSources: [if (extraContext.trim().isNotEmpty) extraContext]);
    return EditorialResult(ed, issues, null);
  } catch (e) {
    return EditorialResult(null, [], '请求失败：$e');
  } finally {
    client.close();
  }
}


/// 探测：当前模型在「开启/关闭思考」下是否真的思考（1 秒级小请求）
/// 返回 true=会思考 / false=不思考 / null=探测失败
const List<Map<String, dynamic>> _thinkOnParams = [
  {'reasoning_effort': 'medium'},
  {
    'thinking': {'type': 'enabled'}
  },
  {'enable_thinking': true},
  {
    'chat_template_kwargs': {'thinking': true}
  },
];
const List<Map<String, dynamic>> _thinkOffParams = [
  {'reasoning_effort': 'none'},
  {
    'thinking': {'type': 'disabled'}
  },
  {'enable_thinking': false},
  {
    'chat_template_kwargs': {'thinking': false}
  },
];

Future<bool?> probeThinking(String baseUrl, String apiKey, String model, bool thinking) async {
  if (apiKey.trim().isEmpty || model.trim().isEmpty) return null;
  final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  final uri = Uri.parse('$base/chat/completions');
  final client = http.Client();
  try {
    final variants = <Map<String, dynamic>>[...(thinking ? _thinkOnParams : _thinkOffParams), <String, dynamic>{}];
    for (var i = 0; i < variants.length; i++) {
      final req = http.Request('POST', uri);
      req.headers.addAll({'Content-Type': 'application/json', 'Authorization': 'Bearer ${apiKey.trim()}'});
      req.body = jsonEncode({
        'model': model.trim(),
        'messages': [
          {'role': 'user', 'content': '1+1=? 只回答数字'}
        ],
        'max_tokens': 24,
        'stream': false,
        ...variants[i],
      });
      final r = await client.send(req).timeout(const Duration(seconds: 30));
      final body = await r.stream.bytesToString();
      if (r.statusCode == 200) {
        final j = jsonDecode(body);
        final msg = ((j['choices'] as List).first as Map)['message'] as Map;
        final rc = msg['reasoning_content'] ?? msg['reasoning'];
        return rc is String && rc.trim().isNotEmpty;
      }
      if ((r.statusCode == 400 || r.statusCode == 422) && i < variants.length - 1) continue;
      return null;
    }
  } catch (_) {
  } finally {
    client.close();
  }
  return null;
}

/// 把 AI 点评的一段话拆成「开头事实 + 结论/机制/看什么」三段。
/// 例：「标普500涨0.71%收7430.93。结论：…机制：…看什么：…」
/// 返回 (lead, rows)；认不出标签时 rows 为空、lead 为整段。
(String, List<MapEntry<String, String>>) splitNote(String text) {
  final re = RegExp('(结论|机制|看什么)[：:]');
  final ms = re.allMatches(text).toList();
  if (ms.isEmpty) return (text.trim(), const <MapEntry<String, String>>[]);
  final lead = text.substring(0, ms.first.start).trim();
  final rows = <MapEntry<String, String>>[];
  for (var i = 0; i < ms.length; i++) {
    final m = ms[i];
    final end = i + 1 < ms.length ? ms[i + 1].start : text.length;
    final body = text.substring(m.end, end).trim();
    if (body.isNotEmpty) rows.add(MapEntry(m.group(1)!, body));
  }
  return (lead, rows);
}

/// 兼容两种点评结构：
/// - 新：{lead, concl, mech, watch} 对象（提示词强制结构化）
/// - 旧：一整段文字（按「结论：/机制：/看什么：」拆）
(String, List<MapEntry<String, String>>) parseNote(dynamic note) {
  if (note is Map) {
    final lead = (note['lead'] ?? '').toString().trim();
    final rows = <MapEntry<String, String>>[];
    const m = [
      ['结论', 'concl'],
      ['机制', 'mech'],
      ['看什么', 'watch'],
    ];
    for (final p in m) {
      final v = (note[p[1]] ?? '').toString().trim();
      if (v.isNotEmpty) rows.add(MapEntry(p[0], v));
    }
    if (lead.isEmpty && rows.isEmpty) {
      // 模型用了别的字段名：把所有值拼成一段，至少不丢内容
      final all = note.values
          .map((e) => '${e ?? ''}'.trim())
          .where((e) => e.isNotEmpty)
          .join(' ');
      return (all, const <MapEntry<String, String>>[]);
    }
    return (lead, rows);
  }
  return splitNote(note?.toString() ?? '');
}
