import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/watchlist.dart';

void main() {
  test('fetchStock GOOG (live tencent)', () async {
    final q = await fetchStock('GOOG');
    // ignore: avoid_print
    print(q);
    expect(q, isNotNull);
    expect(q!['name'], isNotEmpty);
    expect(q['price'], isNotNull);
    expect(q['ma20'], isNotNull);
    expect(q['pos52'], isNotNull);
  });

  test('fetchStock invalid code returns null', () async {
    final q = await fetchStock('ZZZZZ9');
    expect(q, isNull);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
