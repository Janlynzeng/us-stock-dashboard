import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/chat_page.dart';
import 'package:us_dashboard/store.dart';

void main() {
  test('chat sees user watchlist (MU) not defaults', () async {
    final data = jsonDecode(File('../data/latest.json').readAsStringSync()) as Map<String, dynamic>;
    final ed = jsonDecode(File('assets/sample_editorial.json').readAsStringSync()) as Map<String, dynamic>;
    final s = AppSettings(dataUrl: '', baseUrl: 'http://127.0.0.1:3425/v1', model: 'packy/deepseek-flash', apiKey: 'magpie');
    final wl = [
      {'code': 'MU', 'name': '美光科技', 'price': 760.19, 'chgPct': -1.41, 'hi52': 900.0, 'lo52': 500.0, 'pos52': 65.0, 'pe': 20.1, 'ma5': 750.0, 'ma20': 740.0, 'ma60': 700.0, 'vol': 30000000, 'volAvg5': 28000000}
    ];
    final answer = await streamChat(
      s: s, data: data, ed: ed, watchlist: wl,
      history: [{'role': 'user', 'content': '我的自选股有哪些？只列代码。'}],
      onDelta: (_) {},
    );
    // ignore: avoid_print
    print('ANSWER: $answer');
    expect(answer.toUpperCase().contains('MU'), isTrue, reason: 'chat should see MU from user watchlist');
    expect(answer.contains('AAPL'), isFalse, reason: 'should not list default watchlist stocks');
  }, timeout: const Timeout(Duration(minutes: 4)));
}
