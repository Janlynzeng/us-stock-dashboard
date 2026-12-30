import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/chat_page.dart';
import 'package:us_dashboard/store.dart';

void main() {
  final data = jsonDecode(File('../data/latest.json').readAsStringSync()) as Map<String, dynamic>;
  final ed = jsonDecode(File('assets/sample_editorial.json').readAsStringSync()) as Map<String, dynamic>;
  final s = AppSettings(dataUrl: '', baseUrl: 'http://127.0.0.1:3425/v1', model: 'packy/deepseek-flash', apiKey: 'magpie');
  final wl = [
    {'code': 'MU', 'name': '美光科技', 'price': 760.19, 'chgPct': -1.41, 'hi52': 900.0, 'lo52': 500.0, 'pos52': 65.0, 'pe': 20.1, 'ma5': 750.0, 'ma20': 740.0, 'ma60': 700.0, 'vol': 30000000, 'volAvg5': 28000000}
  ];

  test('scope m6 sees metrics (10Y 用当天快照值)', () async {
    final y = ((data['metrics'] as Map)['us10y'] as Map)['value'] as num;
    final a = await streamChat(s: s, data: data, ed: ed, watchlist: wl, scope: 'm6',
        history: [{'role': 'user', 'content': '10 年期美债收益率是多少？只给数字'}], onDelta: (_) {});
    // ignore: avoid_print
    print('m6: \$a');
    expect(a.contains(y.toStringAsFixed(2)), isTrue);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('scope m4 sees user watchlist (MU) only', () async {
    final a = await streamChat(s: s, data: data, ed: ed, watchlist: wl, scope: 'm4',
        history: [{'role': 'user', 'content': '我的自选股有哪些？只列代码'}], onDelta: (_) {});
    // ignore: avoid_print
    print('m4: \$a');
    expect(a.toUpperCase().contains('MU'), isTrue);
    expect(a.contains('AAPL'), isFalse);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
