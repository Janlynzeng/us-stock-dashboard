import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/editorial.dart';
import 'package:us_dashboard/home_page.dart';

void main() {
  test('parseNote 读新结构 {lead,concl,mech,watch}', () {
    final (lead, rows) = parseNote({
      'lead': '标普500涨0.71%到7430.93',
      'concl': '全面普涨',
      'mech': '钱流到房地产和金融',
      'watch': '看扩散能不能延续',
    });
    expect(lead, '标普500涨0.71%到7430.93');
    expect(rows.map((e) => e.key).toList(), ['结论', '机制', '看什么']);
    expect(rows[0].value, '全面普涨');
    expect(rows[2].value, '看扩散能不能延续');
  });

  test('parseNote 兼容旧文字，缺字段不报错', () {
    final (lead, rows) = parseNote('纳指涨0.63%。结论：跟涨。看什么：能否领跑。');
    expect(lead, '纳指涨0.63%。');
    expect(rows.map((e) => e.key).toList(), ['结论', '看什么']);
    final (l2, r2) = parseNote({'lead': '只有开头'});
    expect(l2, '只有开头');
    expect(r2, isEmpty);
    final (l3, r3) = parseNote({'foo': '模型乱起字段名'});
    expect(l3, '模型乱起字段名');
    expect(r3, isEmpty);
  });

  test('dataFingerprint 稳定，行情一变就变', () {
    final d = jsonDecode(File('../data/latest.json').readAsStringSync()) as Map<String, dynamic>;
    final a = dataFingerprint(d);
    final b = dataFingerprint(jsonDecode(jsonEncode(d)) as Map<String, dynamic>);
    expect(a, b);
    expect(a.length, 8);
    final d2 = jsonDecode(jsonEncode(d)) as Map<String, dynamic>;
    (d2['vix'] as Map<String, dynamic>)['value'] = 99.9;
    expect(dataFingerprint(d2), isNot(a));
  });
}
