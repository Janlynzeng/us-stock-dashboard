import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/realtime.dart';

const _cnbc = r'{"FormattedQuoteResult":{"FormattedQuote":[{"symbol":".SPX","name":"S&P 500","last":"7,393.40","change":"-25.57","change_pct":"-0.34%","previous_day_closing":"7418.97","last_time":"2026-12-29","curmktstatus":"CLOSED"},{"symbol":".VIX","name":"CBOE Volatility Index","last":"15.72","change_pct":"+1.09%","last_time":"2026-12-30T04:21:01.000-0500","curmktstatus":"REG_MKT"},{"symbol":"MU","name":"Micron Technology, Inc","last":"712.35","change":"-33.91","change_pct":"-4.54%","previous_day_closing":"746.26","last_time":"2026-12-29","ExtendedMktQuote":{"last":"715.65","change_pct":"+0.46%","type":"PRE_MKT","last_timedate":"4:27 AM EST"}}]}}';

RealtimeSnapshot _snap() {
  final q = parseCnbcQuotes(_cnbc);
  return RealtimeSnapshot(
    fetchedAt: DateTime(2026, 12, 30, 17, 42),
    quotes: q,
    watchSyms: ['MU'],
    holdSyms: ['MU'],
  );
}

void main() {
  test('解析 CNBC：指数/VIX/个股+盘前', () {
    final q = parseCnbcQuotes(_cnbc);
    expect(q.length, 3);
    expect(q['.SPX']!.last, 7393.40);
    expect(q['.SPX']!.chgPct, -0.34);
    expect(q['.VIX']!.last, 15.72);
    final mu = q['MU']!;
    expect(mu.last, 712.35);
    expect(mu.chgPct, -4.54);
    expect(mu.extType, 'PRE_MKT');
    expect(mu.extLast, 715.65);
    expect(mu.extTime, '4:27 AM EST');
  });

  test('实时行情 prompt 块：含指数、VIX、自选盘前、时间与使用规则', () {
    final b = buildRealtimePromptBlock(_snap());
    expect(b, contains('【实时行情】'));
    expect(b, contains('标普500 (.SPX): 7393.40 (-0.34%)'));
    expect(b, contains('恐慌指数 VIX (.VIX): 15.72 (+1.09%)'));
    expect(b, contains('MU Micron Technology, Inc: 712.35 (-4.54%)'));
    expect(b, contains('盘前 715.65 (+0.46%) @4:27 AM EST'));
    expect(b, contains('2026-12-30 17:42'));
    expect(b, contains('这不是投资建议'));
    expect('台账持仓'.allMatches(b).length, 0);
  });

  test('没有实时快照时不插入任何内容', () {
    expect(buildRealtimePromptBlock(null), '');
    expect(buildRealtimePromptBlock(RealtimeSnapshot(fetchedAt: DateTime.now(), quotes: {})), '');
  });
}
