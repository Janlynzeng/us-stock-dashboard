import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/editorial.dart';

Map<String, dynamic> _data() => {
      'marketDate': '2026-12-28',
      'indices': [
        {'id': 'INX', 'name': '标普500', 'value': 7418.97, 'prev': 7430.93, 'chg': -11.96, 'chgPct': -0.16, 'high': 7422.55, 'low': 7379.1},
      ],
      'vix': {'value': 15.85, 'chgPct': 2.72},
      'cryptoFng': {'value': 12, 'label': '极度恐惧', 'prev': 14},
      'metrics': {},
      'sectors': [],
      'hot': [],
      'watchlist': [],
      'calendar': [],
      'news': [],
    };

void main() {
  test('0–100 量程不算问题', () {
    final ed = {'fngNote': {'mech': '这是0到100的情绪温度计，越低越恐慌'}};
    expect(checkNumbers(ed, _data()), isEmpty);
  });

  test('四舍五入写法放行：7418.97 → 约7420点', () {
    final ed = {'pulse': {'one': '标普500收在约7420点'}};
    expect(checkNumbers(ed, _data()), isEmpty);
  });

  test('0.5% 以内近似放行，超出就报', () {
    expect(checkNumbers({'a': '指数7430点'}, _data()), isEmpty); // 7430 vs 7418.97 = 0.15%
    expect(checkNumbers({'a': '指数7800点'}, _data()), ['7800']);
  });

  test('快照外字段已补齐：high/low/prev 可用', () {
    final ed = {'a': '盘中最高7422.55，最低7379.1，昨收7430.93'};
    expect(checkNumbers(ed, _data()), isEmpty);
  });

  test('真瞎编的数字仍会报', () {
    final ed = {'a': '某公司蒸发3000亿市值'};
    expect(checkNumbers(ed, _data()), ['3000']);
  });
}
