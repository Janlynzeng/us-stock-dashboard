import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/editorial.dart';

void main() {
  test('splitNote 按 结论/机制/看什么 拆', () {
    const s = '标普500涨0.71%收7430.93。结论：这是全面普涨。机制：钱流到房地产。看什么：看涨势能不能扩散。';
    final (lead, rows) = splitNote(s);
    expect(lead, '标普500涨0.71%收7430.93。');
    expect(rows.map((e) => e.key).toList(), ['结论', '机制', '看什么']);
    expect(rows.first.value, '这是全面普涨。');
    expect(rows.last.value, '看涨势能不能扩散。');
  });

  test('没有标签就整段当正文', () {
    const s = 'VIX是市场对未来波动的「报价」，读法很直接。';
    final (lead, rows) = splitNote(s);
    expect(lead, s);
    expect(rows, isEmpty);
  });

  test('半角冒号也认', () {
    final (lead, rows) = splitNote('纳指涨0.63%。结论:跟涨。看什么:能否领跑。');
    expect(lead, '纳指涨0.63%。');
    expect(rows.map((e) => e.key).toList(), ['结论', '看什么']);
  });
}
