import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/editorial.dart';

void main() {
  test('probeThinking: deepseek-flash always thinks', () async {
    final on = await probeThinking('http://127.0.0.1:3425/v1', 'magpie', 'packy/deepseek-flash', true);
    final off = await probeThinking('http://127.0.0.1:3425/v1', 'magpie', 'packy/deepseek-flash', false);
    // ignore: avoid_print
    print('deepseek-flash on=$on off=$off');
    expect(on, isTrue);
    expect(off, isTrue); // 关不掉 —— 界面会显示 ⚠ 提示
  }, timeout: const Timeout(Duration(seconds: 90)));

  test('probeThinking: gpt-6-sol does not think', () async {
    final on = await probeThinking('http://127.0.0.1:3425/v1', 'magpie', 'packy/gpt-6-sol', true);
    final off = await probeThinking('http://127.0.0.1:3425/v1', 'magpie', 'packy/gpt-6-sol', false);
    // ignore: avoid_print
    print('gpt-6-sol on=$on off=$off');
    expect(off, isFalse);
    expect(on, isFalse);
  }, timeout: const Timeout(Duration(seconds: 90)));
}
