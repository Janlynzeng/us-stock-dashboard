import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/ask_sheet.dart';
import 'package:us_dashboard/fab.dart';
import 'package:us_dashboard/ledger_model.dart';
import 'package:us_dashboard/ledger_store.dart';
import 'package:us_dashboard/realtime.dart';
import 'package:us_dashboard/chat_page.dart';
import 'package:us_dashboard/home_page.dart';

void main() {
  final data = {
    'marketDate': '2026-12-28',
    'indices': [
      {'id': 'INX', 'name': '标普500', 'value': 7418.97, 'prev': 7430.93, 'chg': -11.96, 'chgPct': -0.16, 'high': 7422.55, 'low': 7379.1},
    ],
    'vix': {'value': 15.85, 'chgPct': 2.72},
    'sectors': [
      {'name': '能源', 'chgPct': 0.35}
    ],
    'metrics': {
      'us10y': {'value': 5.04, 'chgPp': 0.0}
    },
    'news': [],
    'calendar': [],
    'hot': [],
    'watchlist': [],
  };
  final ed = {
    'pulse': {'one': '三大指数小幅收低'},
    'theme': {'main': '主线是防守'},
    'metrics': {'us10y': '10年期5.04%'},
  };

  test('问句 prompt：带选中句 + 板块快照 + 板块点评，且不带别的板块', () {
    final sys = buildChatSystemPrompt(data: data, ed: ed, watchlist: [], scope: 'm1', quoted: '标普500跌0.16%');
    expect(sys.contains('【用户在板块里选中的句子】'), true);
    expect(sys.contains('标普500跌0.16%'), true);
    expect(sys.contains('7418.97'), true); // m1 快照
    expect(sys.contains('三大指数小幅收低'), true); // m1 点评
    expect(sys.contains('主线是防守'), false); // 别的板块点评不应出现
    expect(sys.contains('5.04'), false); // 别的板块快照不应出现
  });

  test('messages 顺序：system 在最前，多轮历史原样接在后面', () {
    final m = buildChatMessages(system: 'SYS', history: [
      {'role': 'user', 'content': 'q1'},
      {'role': 'assistant', 'content': 'a1'},
      {'role': 'user', 'content': 'q2'},
    ]);
    expect(m.length, 4);
    expect(m[0]['role'], 'system');
    expect(m[0]['content'], 'SYS');
    expect(m[1]['content'], 'q1');
    expect(m[2]['role'], 'assistant');
    expect(m[3]['content'], 'q2');
  });

  testWidgets('ChatFab：有选区显示「?」，没选区显示聊天气泡', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ChatFab(onTap: () {}, asking: true))));
    expect(find.byIcon(Icons.question_mark), findsOneWidget);
    expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ChatFab(onTap: () {}, asking: false))));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.chat_bubble_outline), findsOneWidget);
    expect(find.byIcon(Icons.question_mark), findsNothing);
  });

  test('松手吸附：快速上拉/大幅上拉 → 全屏；快速下拉 → 关掉；慢速就近吸附', () {
    const avail = 800.0;
    // 快速上拉（-1400px/s → up 1400）
    expect(nextAskSheetFrac(frac: 0.58, velocityUp: 1400, dragUpPx: 40, avail: avail), 1.0);
    // 幅度大但速度慢（拉了 250px = 31%）且方向向上
    expect(nextAskSheetFrac(frac: 0.6, velocityUp: 120, dragUpPx: 250, avail: avail), 1.0);
    // 慢速松手 → 停在放手的高度（无级）
    expect(nextAskSheetFrac(frac: 0.7, velocityUp: 50, dragUpPx: 30, avail: avail), 0.7);
    expect(nextAskSheetFrac(frac: 0.47, velocityUp: 0, dragUpPx: 60, avail: avail), 0.47);
    // 已拉到最高 → 保持全屏
    expect(nextAskSheetFrac(frac: 1.0, velocityUp: 0, dragUpPx: 0, avail: avail), 1.0);
    // 快速下拉 → 关掉
    expect(nextAskSheetFrac(frac: 0.75, velocityUp: -1500, dragUpPx: -100, avail: avail), isNull);
    // 已是最矮还继续往下拽 → 关掉
    expect(nextAskSheetFrac(frac: 0.34, velocityUp: -200, dragUpPx: -120, avail: avail), isNull);
  });

  test('chat system prompt 带上实时行情块（无快照则没有）', () {
    final q = parseCnbcQuotes(r'{"FormattedQuoteResult":{"FormattedQuote":[{"symbol":"MU","name":"Micron","last":"712.35","change_pct":"-4.54%","last_time":"2026-12-29","ExtendedMktQuote":{"last":"715.65","change_pct":"+0.46%","type":"PRE_MKT","last_timedate":"4:27 AM EST"}}]}}');
    final rt = RealtimeSnapshot(fetchedAt: DateTime(2026, 12, 30, 17, 42), quotes: q, watchSyms: ['MU'], holdSyms: const []);
    final sys = buildChatSystemPrompt(data: data, ed: null, watchlist: null, rt: rt);
    expect(sys, contains('【实时行情】'));
    expect(sys, contains('盘前 715.65 (+0.46%)'));
    final sys0 = buildChatSystemPrompt(data: data, ed: null, watchlist: null);
    expect(sys0.contains('【实时行情】'), isFalse);
  });

  test('ledger 范围：标签「投资台账」，prompt 同时带整份报告+实时行情+台账，并让 AI 自行判断用哪些', () {
    expect(ChatScope.byId('ledger').label, '投资台账');
    final rt = RealtimeSnapshot(fetchedAt: DateTime(2026, 12, 30, 17, 42), quotes: parseCnbcQuotes(
        r'{"FormattedQuoteResult":{"FormattedQuote":[{"symbol":"MU","name":"Micron","last":"712.35","change_pct":"-4.54%","last_time":"2026-12-29"}]}}'));
    final ld = LedgerData(holdings: [
      Holding(ticker: 'MU', lots: [Lot(id: 1, buyPrice: 700, quantity: 1, buyFee: 1.0)], pos: Pos()..qty = 1 ..buyAmount = 700),
    ]);
    final sys = buildChatSystemPrompt(data: data, ed: null, watchlist: null, scope: 'ledger', rt: rt, ledger: ld);
    expect(sys, contains('「投资台账」页面点进来的'));
    expect(sys, contains('请自己判断该引用哪些数据'));
    expect(sys, contains('【实时行情】'));
    expect(sys, contains('【用户投资台账】'));
    expect(sys, contains('持股 1 股，成本价 700.00 USD'));
    expect(sys, contains('【今日快照】')); // ledger 范围仍看到整份报告
    // 普通板块仍带着旧的「不在本板块里」规则
    final m1 = buildChatSystemPrompt(data: data, ed: null, watchlist: null, scope: 'm1');
    expect(m1, contains('这不在本板块里'));
  });
}
