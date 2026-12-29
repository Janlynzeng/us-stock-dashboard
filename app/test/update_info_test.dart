import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/store.dart';
import 'package:us_dashboard/update_info.dart';

// 香港时间是 UTC+8
DateTime hk(int y, int m, int d, int h, [int min = 0]) => DateTime(y, m, d, h, min);

void main() {
  test('交易日历：周末 & 2026 圣诞/2027 元旦', () {
    expect(isTradingDay(DateTime(2026, 12, 25)), isFalse); // 圣诞
    expect(isTradingDay(DateTime(2026, 12, 26)), isFalse); // 周六
    expect(isTradingDay(DateTime(2026, 12, 28)), isTrue); // 周一
    expect(nextTradingDay(DateTime(2026, 12, 24)), DateTime(2026, 12, 28));
    expect(nextTradingDay(DateTime(2026, 12, 31)), DateTime(2027, 1, 4)); // 元旦 + 周末
    expect(prevTradingDay(DateTime(2026, 12, 28)), DateTime(2026, 12, 24));
  });

  test('最近已收盘交易日：按美东 16:00 判', () {
    // 香港 12-29 09:00 = 美东 12-28 20:00 → 12-28 已收盘
    expect(ymd(lastClosedSession(hk(2026, 12, 29, 9))), '2026-12-28');
    // 香港 12-29 04:00 = 美东 12-28 15:00 → 还没收盘，最近是 12-24
    expect(ymd(lastClosedSession(hk(2026, 12, 29, 4))), '2026-12-24');
    // 香港 12-29 05:30 = 美东 12-28 16:30 → 已收盘
    expect(ymd(lastClosedSession(hk(2026, 12, 29, 5, 30))), '2026-12-28');
  });

  test('顶栏文案：已最新 → 下一期', () {
    final data = {'marketDate': '2026-12-28'};
    final line = updateStatusLine(data: data, status: {'state': 'done'}, nowHkt: hk(2026, 12, 29, 10));
    expect(line, contains('下一期 12-30 06:30–10:30'));
    expect(line, contains('美东 12-29 16:00 收盘'));
    expect(line, contains('香港 12-30 05:00')); // 冬令时
  });

  test('顶栏文案：云端采集中 / 失败', () {
    final data = {'marketDate': '2026-12-28'};
    final c = updateStatusLine(
      data: data,
      status: {'state': 'collecting', 'startedAt': '2026-12-29T06:32:00+08:00'},
      nowHkt: hk(2026, 12, 29, 6, 36),
    );
    expect(c, contains('云端采集中'));
    expect(c, contains('06:32'));
    expect(c, contains('4 分钟'));
    final e = updateStatusLine(data: data, status: {'state': 'error'}, nowHkt: hk(2026, 12, 29, 7));
    expect(e, contains('采集失败'));
    expect(e, contains('12-28'));
  });

  test('顶栏文案：美股交易中 / 今日休市 / 等今日更新', () {
    // 香港 12-29 23:00 = 美东 12-29 10:00 → 交易中
    final trading = updateStatusLine(data: {'marketDate': '2026-12-28'}, status: {'state': 'done'}, nowHkt: hk(2026, 12, 29, 23));
    expect(trading, startsWith('美股交易中 · 下一期'));
    // 香港 12-26 12:00 = 美东 12-25 23:00（圣诞休市），数据 12-24 已最新
    final holiday = updateStatusLine(data: {'marketDate': '2026-12-24'}, status: {'state': 'done'}, nowHkt: hk(2026, 12, 26, 12));
    expect(holiday, startsWith('今日休市 · 下一期 12-29 06:30–10:30'));
    // 香港 12-29 05:20 = 美东 12-28 16:20（今天已收盘）但数据还是 12-24 → 等今日更新
    final waiting = updateStatusLine(data: {'marketDate': '2026-12-24'}, status: {'state': 'done'}, nowHkt: hk(2026, 12, 29, 5, 20));
    expect(waiting, startsWith('等今日更新：12-29 06:30–10:30'));
  });

  test('statusUrlOf 派生同目录 status.json', () {
    expect(statusUrlOf('https://janlynzeng.github.io/us-stock-dashboard/data.json'), 'https://janlynzeng.github.io/us-stock-dashboard/status.json');
    expect(statusUrlOf('http://x/data.json'), 'http://x/status.json');
    expect(statusUrlOf(''), '');
  });
}
