import 'package:flutter_test/flutter_test.dart';
import 'package:us_dashboard/store.dart';

void main() {
  test('fetchModels against local gateway', () async {
    final res = await fetchModels('http://127.0.0.1:3425/v1', 'magpie');
    // ignore: avoid_print
    print('error=${res.error} count=${res.models.length} first=${res.models.take(3).toList()}');
    expect(res.error, isNull);
    expect(res.models, isNotEmpty);
  });

  test('fetchModels without key -> error message', () async {
    final res = await fetchModels('https://cf.api.fan/v1', '');
    expect(res.models, isEmpty);
    expect(res.error, isNotNull);
  });

  test('fetchModels bad base -> error', () async {
    final res = await fetchModels('https://cf.api.fan/v1', 'sk-invalid-key-xyz');
    expect(res.error, isNotNull);
    // ignore: avoid_print
    print(res.error);
  }, timeout: const Timeout(Duration(seconds: 40)));
}
