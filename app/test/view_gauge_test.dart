import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/editorial.dart';
import 'package:us_dashboard/view_gauge.dart';

void main() {
  test('分数→区间名与位置', () {
    expect(viewScoreFraction(-5), 0.0);
    expect(viewScoreFraction(120), 1.0);
    expect(viewScoreFraction(50), 0.5);
    expect(viewZoneName(0), '极度适合买入');
    expect(viewZoneName(19), '极度适合买入');
    expect(viewZoneName(30), '偏买入');
    expect(viewZoneName(50), '观望');
    expect(viewZoneName(70), '偏卖出');
    expect(viewZoneName(90), '极度适合卖出');
  });

  testWidgets('刻度条渲染：区间名 + 原因，但绝不显示分数数字', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ViewGauge(score: 72, why: '股价靠近 52 周高位，估值偏贵，短期趋势走弱。'),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('偏卖出'), findsOneWidget);
    expect(find.text('适合买入'), findsOneWidget);
    expect(find.text('观望'), findsOneWidget);
    expect(find.text('适合卖出'), findsOneWidget);
    expect(find.textContaining('估值偏贵'), findsOneWidget);
    expect(find.textContaining('72'), findsNothing);
  });

  test('每日点评 prompt 里要求 score/why，并带上实时行情/台账上下文', () {
    final data = {
      'marketDate': '2026-12-29',
      'watchlist': [
        {'code': 'MU', 'name': '美光', 'price': 712.35, 'chgPct': -4.54}
      ],
    };
    final msgs = buildMessages(data, watchlist: data['watchlist'] as List<Map<String, dynamic>>, extraContext: '【实时行情】\n- MU: 712.35；盘前 715.65');
    expect(msgs.last['content'], contains('【实时行情 / 用户台账】'));
    expect(msgs.last['content'], contains('"score": 50'));
    expect(msgs.last['content'], contains('why'));
    expect(msgs.first['content'], contains('极度适合买入'));
    // 不带上下文也能用
    final msgs2 = buildMessages(data);
    expect(msgs2.last['content']!.contains('【实时行情 / 用户台账】'), isFalse);
  });

  test('checkNumbers：why 里引用实时价/成本价 → 传入 extraSources 后不误报，不传仍报', () {
    final data = {
      'marketDate': '2026-12-29',
      'watchlist': [
        {'code': 'MU', 'name': '美光', 'price': 712.35, 'chgPct': -4.54}
      ],
    };
    final ed = {
      'stocks': {'MU': {'why': '你的成本价 1051.00 美元，盘前已到 715.65 美元。', 'score': 40}}
    };
    final ctx = '【用户投资台账】\n- MU: 持股 1 股，成本价 1051.00 USD\n【实时行情】\n- MU ... 现价 715.65';
    expect(checkNumbers(ed, data, extraSources: [ctx]), isEmpty);
    expect(checkNumbers(ed, data), isNotEmpty);
  });
}
