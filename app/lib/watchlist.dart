import 'dart:convert';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:http/http.dart' as http;

const _ua = 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/131 Mobile Safari/537.36';

double? _num(String? v) {
  if (v == null || v.isEmpty) return null;
  return double.tryParse(v.replaceAll(',', '').replaceAll('%', '').replaceAll('+', ''));
}

double? _ma(List<double> a, int n) {
  if (a.length < n) return null;
  final s = a.sublist(a.length - n).reduce((x, y) => x + y);
  return double.parse((s / n).toStringAsFixed(2));
}

/// 直接调用腾讯行情，给「用户自己加的股票」拿数据（和 pipeline/collect.py 同一套口径）
Future<Map<String, dynamic>?> fetchStock(String code) async {
  final c = code.toUpperCase().trim();
  if (!RegExp(r'^[A-Z][A-Z0-9.]{0,6}$').hasMatch(c)) return null;
  Map<String, dynamic>? base;
  try {
    final r = await http.get(Uri.parse('https://qt.gtimg.cn/q=us$c'), headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return null;
    final txt = gbk.decode(r.bodyBytes);
    final i = txt.indexOf('="');
    if (i < 0) return null;
    final f = txt.substring(i + 2).split('"')[0].split('~');
    if (f.length < 50) return null;
    final price = _num(f[3]);
    if (price == null || price <= 0) return null;
    base = {
      'code': c,
      'name': f[1],
      'enName': f[46],
      'fullCode': f[2],
      'price': price,
      'prev': _num(f[4]),
      'chg': _num(f[31]),
      'chgPct': _num(f[32]),
      'hi52': _num(f[48]),
      'lo52': _num(f[49]),
      'pe': _num(f[41]),
      'mktCap': _num(f[45]),
      'vol': _num(f[36]),
      'local': true,
    };
  } catch (_) {
    return null;
  }

  // 日线 → 均线 / 量能 / 52 周位置
  try {
    final full = base['fullCode'] as String;
    final url = 'https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=${Uri.encodeQueryComponent('us$full,day,,,70,qfq')}';
    final r = await http.get(Uri.parse(url), headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 10));
    if (r.statusCode == 200) {
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final d = (j['data'] as Map?)?['us$full'] as Map?;
      final rows = (d?['qfqday'] ?? d?['day']) as List?;
      if (rows != null && rows.isNotEmpty) {
        final closes = <double>[];
        final vols = <double>[];
        for (final row in rows) {
          final cl = _num((row as List)[2].toString());
          final vo = _num(row[5].toString());
          if (cl != null) closes.add(cl);
          if (vo != null) vols.add(vo);
        }
        base['ma5'] = _ma(closes, 5);
        base['ma20'] = _ma(closes, 20);
        base['ma60'] = _ma(closes, 60);
        base['bars'] = closes.length;
        if (vols.length >= 6) {
          final prev5 = vols.sublist(vols.length - 6, vols.length - 1);
          base['volAvg5'] = (prev5.reduce((a, b) => a + b) / 5).round();
        }
      }
    }
  } catch (_) {}

  final price = base['price'] as double;
  final hi = base['hi52'] as double?;
  final lo = base['lo52'] as double?;
  if (hi != null && lo != null && hi > lo) {
    base['pos52'] = double.parse(((price - lo) / (hi - lo) * 100).toStringAsFixed(1));
  }
  return base;
}
