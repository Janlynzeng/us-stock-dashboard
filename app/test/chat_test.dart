import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/chat_page.dart';
import 'package:us_dashboard/store.dart';

void main() {
  test('streamChat against local gateway (real streaming)', () async {
    final data = jsonDecode(File('../data/latest.json').readAsStringSync()) as Map<String, dynamic>;
    final ed = jsonDecode(File('assets/sample_editorial.json').readAsStringSync()) as Map<String, dynamic>;
    final s = AppSettings(
      dataUrl: '',
      baseUrl: 'http://127.0.0.1:3425/v1',
      model: 'packy/deepseek-flash',
      apiKey: 'magpie',
    );
    var deltas = 0;
    final answer = await streamChat(
      s: s,
      data: data,
      ed: ed,
      history: [
        {'role': 'user', 'content': '贴现率是什么？一句话说。'}
      ],
      onDelta: (_) => deltas++,
    );
    // ignore: avoid_print
    print('deltas=$deltas len=${answer.length} head=${answer.substring(0, answer.length > 60 ? 60 : answer.length)}');
    expect(deltas, greaterThan(3));
    expect(answer.length, greaterThan(20));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
