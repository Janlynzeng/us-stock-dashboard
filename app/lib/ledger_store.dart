/// 投资台账本地存储（SharedPreferences，键名沿用旧 App 的 localStorage 键，方便导入导出）
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'ledger_model.dart';

const kKeyConfig = 'appConfigV5.1';
const kKeyHoldings = 'appHoldingsV5.1';
const kKeyHistory = 'appRealizedHistoryV5.2';
const kKeyPresets = 'appFeePresetsV5';
const kKeyReb = 'appRebProfileV5';
const kKeyAmortized = 'appAmortizedV6';

class LedgerData {
  List<Holding> holdings;
  List<RealizedRecord> history;
  List<FeePreset> presets;
  double exchangeRate;
  String rateSource;
  String freeCurrencyApiKey;
  List<RebAsset> rebAssets;
  double? rebFunds;
  String currency;

  LedgerData({
    List<Holding>? holdings,
    List<RealizedRecord>? history,
    List<FeePreset>? presets,
    this.exchangeRate = 7.82,
    this.rateSource = 'hkma',
    this.freeCurrencyApiKey = '',
    List<RebAsset>? rebAssets,
    this.rebFunds,
    this.currency = 'USD',
  })  : holdings = holdings ?? [],
        history = history ?? [],
        presets = (presets == null || presets.isEmpty) ? defaultFeePresets() : presets,
        rebAssets = rebAssets ?? [];

  List<Holding> get visibleHoldings => holdings.where((h) => h.pos.qty > kQtyEps).toList();

  double get historyTotalPnlUsd => history.fold(0.0, (s, r) => s + r.netProfit);
  double get historyTotalPnl => currency == 'USD' ? historyTotalPnlUsd : historyTotalPnlUsd * exchangeRate;

  FeeSchedule feesOf(String? presetId) {
    for (final p in presets) {
      if (p.id == presetId) return p.fees;
    }
    return presets.isNotEmpty ? presets.first.fees : FeeSchedule.futu();
  }

  String fmtMoney(double usd, {bool plus = false}) {
    final v = currency == 'USD' ? usd : usd * exchangeRate;
    final abs = v.abs().toStringAsFixed(2);
    final s = _withComma(abs);
    final sign = v < 0 ? '-' : (plus && v > 0 ? '+' : '');
    return '$sign$currency $s';
  }

  String fmtAmount(double usd, {bool signed = false}) {
    final v = currency == 'USD' ? usd : usd * exchangeRate;
    final sign = signed && v < 0 ? '-' : '';
    return '$sign${_withComma(v.abs().toStringAsFixed(2))}';
  }

  static String _withComma(String s) {
    final parts = s.split('.');
    final ip = parts[0];
    final buf = StringBuffer();
    for (var i = 0; i < ip.length; i++) {
      if (i > 0 && (ip.length - i) % 3 == 0) buf.write(',');
      buf.write(ip[i]);
    }
    return buf.toString() + (parts.length > 1 ? '.${parts[1]}' : '');
  }
}

Future<LedgerData> loadLedger() async {
  final p = await SharedPreferences.getInstance();
  final d = LedgerData();

  // config
  final rawCfg = p.getString(kKeyConfig);
  if (rawCfg != null) {
    try {
      final m = jsonDecode(rawCfg) as Map;
      d.exchangeRate = dnum(m['exchangeRate']) == 0 ? 7.82 : dnum(m['exchangeRate']);
      d.rateSource = (m['rateSource'] ?? 'hkma').toString();
      d.freeCurrencyApiKey = (m['freeCurrencyApiKey'] ?? '').toString();
      final fees = m['fees'];
      if (fees is Map && fees.isNotEmpty) {
        // 兼容旧版单套费率：写进 futu 预设
        d.presets = [FeePreset(id: 'futu', name: '富途', builtIn: true, fees: FeeSchedule.from(fees)), FeePreset(id: 'webull', name: '微牛', builtIn: true, fees: FeeSchedule.webull())];
      }
    } catch (_) {}
  }

  // presets
  final rawP = p.getString(kKeyPresets);
  if (rawP != null) {
    try {
      final list = (jsonDecode(rawP) as List).map((e) => FeePreset.fromJson(e as Map)).toList();
      if (list.isNotEmpty) d.presets = list;
    } catch (_) {}
  }
  if (d.presets.isEmpty) d.presets = defaultFeePresets();

  // holdings
  final rawH = p.getString(kKeyHoldings);
  if (rawH != null) {
    try {
      d.holdings = (jsonDecode(rawH) as List).map((e) => Holding.fromJson(e as Map)).toList();
    } catch (_) {}
  }
  for (final h in d.holdings) {
    if (h.pos.qty > 0 && h.pos.qty <= kQtyEps) h.pos.qty = 0;
    for (final l in h.lots) {
      l.presetId ??= 'futu';
    }
  }

  // history
  final rawR = p.getString(kKeyHistory);
  if (rawR != null) {
    try {
      d.history = (jsonDecode(rawR) as List).map((e) => RealizedRecord.fromJson(e as Map)).toList();
    } catch (_) {}
  }

  // 一次性迁移（V5 批次 → V6 摊薄）：没迁移过才做
  if (p.getString(kKeyAmortized) != '1' && d.holdings.isNotEmpty) {
    migrateToAmortized(d.holdings, d.history);
    await p.setString(kKeyAmortized, '1');
    await saveHoldings(d.holdings);
    await saveHistory(d.history);
  }

  // 调仓
  final rawReb = p.getString(kKeyReb);
  if (rawReb != null) {
    try {
      final m = jsonDecode(rawReb) as Map;
      if (m['assets'] is List) d.rebAssets = (m['assets'] as List).map((e) => RebAsset.fromJson(e as Map)).toList();
      if (m['funds'] != null) d.rebFunds = dnum(m['funds']);
    } catch (_) {}
  }

  final cur = p.getString('ledgerCurrencyV1');
  if (cur == 'HKD' || cur == 'USD') d.currency = cur!;
  return d;
}

Future<void> saveConfig(LedgerData d) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(kKeyConfig, jsonEncode({'exchangeRate': d.exchangeRate, 'rateSource': d.rateSource, 'freeCurrencyApiKey': d.freeCurrencyApiKey}));
}

Future<void> saveHoldings(List<Holding> list) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(kKeyHoldings, jsonEncode(list.map((e) => e.toJson()).toList()));
}

Future<void> saveHistory(List<RealizedRecord> list) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(kKeyHistory, jsonEncode(list.map((e) => e.toJson()).toList()));
}

Future<void> savePresets(List<FeePreset> list) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(kKeyPresets, jsonEncode(list.map((e) => e.toJson()).toList()));
}

Future<void> saveReb(LedgerData d) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(kKeyReb, jsonEncode({'assets': d.rebAssets.map((e) => e.toJson()).toList(), 'funds': d.rebFunds}));
}

Future<void> saveCurrency(String cur) async {
  final p = await SharedPreferences.getInstance();
  await p.setString('ledgerCurrencyV1', cur);
}

/// 导出（备份 / 迁移用）：导出成旧 App localStorage 同款的键 → 值的 JSON
String exportLedgerJson(LedgerData d) => jsonEncode({
      kKeyHoldings: d.holdings.map((e) => e.toJson()).toList(),
      kKeyHistory: d.history.map((e) => e.toJson()).toList(),
      kKeyPresets: d.presets.map((e) => e.toJson()).toList(),
      kKeyConfig: {'exchangeRate': d.exchangeRate, 'rateSource': d.rateSource, 'freeCurrencyApiKey': d.freeCurrencyApiKey},
      kKeyReb: {'assets': d.rebAssets.map((e) => e.toJson()).toList(), 'funds': d.rebFunds},
    });

/// 导入：接受「键→值」的对象（值可为字符串或已解析结构），也接受单个 holdings 数组
Future<String?> importLedger(LedgerData d, String text) async {
  String t = text.trim();
  if (t.isEmpty) return '内容为空';
  dynamic j;
  try {
    j = jsonDecode(t);
  } catch (_) {
    return '不是合法 JSON，检查是否复制完整';
  }
  dynamic val(String k) {
    if (j is Map && j.containsKey(k)) {
      final v = j[k];
      return v is String ? (jsonDecode(v)) : v;
    }
    return null;
  }

  if (j is List) {
    // 直接给了 holdings 数组
    try {
      d.holdings = j.map((e) => Holding.fromJson(e as Map)).toList();
      await saveHoldings(d.holdings);
      return null;
    } catch (_) {
      return '数组解析失败：不是 holdings 结构';
    }
  }
  if (j is! Map) return '格式不对：要 {"appHoldingsV5.1": [...], ...}';
  var got = 0;
  try {
    final h = val(kKeyHoldings);
    if (h is List) {
      d.holdings = h.map((e) => Holding.fromJson(e as Map)).toList();
      got++;
      await saveHoldings(d.holdings);
    }
    final r = val(kKeyHistory);
    if (r is List) {
      d.history = r.map((e) => RealizedRecord.fromJson(e as Map)).toList();
      got++;
      await saveHistory(d.history);
    }
    final pr = val(kKeyPresets);
    if (pr is List && pr.isNotEmpty) {
      d.presets = pr.map((e) => FeePreset.fromJson(e as Map)).toList();
      got++;
      await savePresets(d.presets);
    }
    final cfg = val(kKeyConfig);
    if (cfg is Map) {
      d.exchangeRate = dnum(cfg['exchangeRate']) == 0 ? 7.82 : dnum(cfg['exchangeRate']);
      d.rateSource = (cfg['rateSource'] ?? 'hkma').toString();
      d.freeCurrencyApiKey = (cfg['freeCurrencyApiKey'] ?? '').toString();
      got++;
      await saveConfig(d);
    }
    final reb = val(kKeyReb);
    if (reb is Map) {
      if (reb['assets'] is List) d.rebAssets = (reb['assets'] as List).map((e) => RebAsset.fromJson(e as Map)).toList();
      d.rebFunds = reb['funds'] == null ? null : dnum(reb['funds']);
      got++;
      await saveReb(d);
    }
  } catch (e) {
    return '解析失败：$e';
  }
  if (got == 0) return '没找到 appHoldingsV5.1 / appRealizedHistoryV5.2 这些键';
  // 若导入的是未迁移的 V5 数据（holdings 没有 pos），跑一次迁移
  if (d.holdings.isNotEmpty && d.holdings.every((h) => h.pos.qty == 0 && h.pos.buyAmount == 0) ) {
    migrateToAmortized(d.holdings, d.history);
    await saveHoldings(d.holdings);
    await saveHistory(d.history);
  }
  final sp = await SharedPreferences.getInstance();
  await sp.setString(kKeyAmortized, '1');
  return null;
}
