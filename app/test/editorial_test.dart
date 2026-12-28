import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/editorial.dart';
import 'package:us_dashboard/store.dart';

void main() {
  test('generateEditorial against local gateway (real call)', () async {
    final raw = File('../data/latest.json').readAsStringSync();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final s = AppSettings(
      dataUrl: '',
      baseUrl: 'http://127.0.0.1:3425/v1',
      model: 'packy/deepseek-flash',
      apiKey: 'magpie',
    );
    final progress = <int>[];
    final res = await generateEditorial(data, s, onProgress: (c) => progress.add(c));
    // ignore: avoid_print
    print('error=${res.error} issues=${res.numberIssues} progressPoints=${progress.length} lastChars=${progress.isEmpty ? 0 : progress.last}');
    expect(progress, isNotEmpty, reason: 'streaming should report progress');
    expect(progress.last, greaterThan(1000));
    expect(res.error, isNull);
    expect(res.data, isNotNull);
    expect(res.data!['pulse'], isNotNull);
    expect(res.data!['stocks'], isNotNull);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
