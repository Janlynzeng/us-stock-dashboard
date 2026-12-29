import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/update_info.dart';

void main() {
  test('美股收盘换算香港时间：冬令时 05:00，夏令时 04:00', () {
    expect(usIsDst(DateTime(2026, 12, 28)), isFalse);
    expect(usCloseHourHk(DateTime(2026, 12, 28)), '05:00');
    expect(usIsDst(DateTime(2026, 7, 1)), isTrue);
    expect(usCloseHourHk(DateTime(2026, 7, 1)), '04:00');
  });

  test('夏令时切换日：2026-03-08 开始、2026-11-01 结束', () {
    expect(usIsDst(DateTime(2026, 3, 7)), isFalse);
    expect(usIsDst(DateTime(2026, 3, 8)), isTrue);
    expect(usIsDst(DateTime(2026, 11, 1)), isFalse);
    expect(usIsDst(DateTime(2026, 10, 31)), isTrue);
  });
}
