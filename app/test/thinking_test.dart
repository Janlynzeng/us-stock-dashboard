import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:us_dashboard/editorial.dart';
import 'package:us_dashboard/store.dart';

void main() {
  test('thinking=true: tries formats, streams reasoning phase, returns json', () async {
    SharedPreferences.setMockInitialValues({});
    final raw = File('../data/latest.json').readAsStringSync();
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final s = AppSettings(
      dataUrl: '',
      baseUrl: 'http://127.0.0.1:3425/v1',
      model: 'packy/deepseek-flash',
      apiKey: 'magpie',
      thinking: true,
    );
    final phases = <bool>[];
    final progress = <int>[];
    final res = await generateEditorial(data, s, onPhase: phases.add, onProgress: progress.add);
    // ignore: avoid_print
    print('error=${res.error} phases=${phases.toSet()} progress=${progress.length} savedFmt=${await Store.thinkingFormat()}');
    expect(res.error, isNull);
    expect(res.data, isNotNull);
    expect(progress, isNotEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
