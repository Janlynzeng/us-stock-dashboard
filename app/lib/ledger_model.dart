/// 投资台账（移植自 ALLABOUTMONEY v5.4.1 / V6 摊薄成本口径）——纯数据模型 + 计算
import 'dart:math' as math;

double dnum(dynamic v) => v == null ? 0 : (v is num ? v.toDouble() : double.tryParse('$v') ?? 0);
double m4(double v) => double.parse(v.toStringAsFixed(4));

const double kQtyEps = 0.0005;

/// 券商费率（每股 / 每笔保底 / 最高比率 等）
class FeeSchedule {
  double commissionPerShare = 0, minCommission = 0, platformPerShare = 0, minPlatform = 0, maxPercentRatio = 0;
  double settlementPerShare = 0, auditPerShare = 0, secRate = 0, minSec = 0, tafPerShare = 0, minTaf = 0, maxTaf = 0;

  FeeSchedule();
  FeeSchedule.from(Map? m) {
    if (m == null) return;
    commissionPerShare = dnum(m['commissionPerShare']);
    minCommission = dnum(m['minCommission']);
    platformPerShare = dnum(m['platformPerShare']);
    minPlatform = dnum(m['minPlatform']);
    maxPercentRatio = dnum(m['maxPercentRatio']);
    settlementPerShare = dnum(m['settlementPerShare']);
    auditPerShare = dnum(m['auditPerShare']);
    secRate = dnum(m['secRate']);
    minSec = dnum(m['minSec']);
    tafPerShare = dnum(m['tafPerShare']);
    minTaf = dnum(m['minTaf']);
    maxTaf = dnum(m['maxTaf']);
  }
  factory FeeSchedule.futu() => FeeSchedule.from({
        'commissionPerShare': 0.0049, 'minCommission': 0.99, 'platformPerShare': 0.005, 'minPlatform': 1.00,
        'maxPercentRatio': 0.005, 'settlementPerShare': 0.003, 'auditPerShare': 0.000003, 'secRate': 0.0000206,
        'minSec': 0.01, 'tafPerShare': 0.000195, 'minTaf': 0.01, 'maxTaf': 9.79,
      });
  factory FeeSchedule.webull() => FeeSchedule.from({
        'commissionPerShare': 0, 'minCommission': 0, 'platformPerShare': 0, 'minPlatform': 0,
        'maxPercentRatio': 0.005, 'settlementPerShare': 0, 'auditPerShare': 0.000003, 'secRate': 0.0000206,
        'minSec': 0.01, 'tafPerShare': 0.000195, 'minTaf': 0.01, 'maxTaf': 9.79,
      });
  Map<String, dynamic> toJson() => {
        'commissionPerShare': commissionPerShare, 'minCommission': minCommission, 'platformPerShare': platformPerShare,
        'minPlatform': minPlatform, 'maxPercentRatio': maxPercentRatio, 'settlementPerShare': settlementPerShare,
        'auditPerShare': auditPerShare, 'secRate': secRate, 'minSec': minSec, 'tafPerShare': tafPerShare,
        'minTaf': minTaf, 'maxTaf': maxTaf,
      };
}

class FeeResult {
  final double total;
  final Map<String, double> breakdown;
  const FeeResult(this.total, this.breakdown);
}

double _f4(double v) => double.parse(math.max(0, v).toStringAsFixed(4));

/// 券商费用估算（buy/sell）
FeeResult calcBrokerFees(String type, double price, double qty, FeeSchedule c) {
  final tradeVal = price * qty;
  final commission = math.max(c.minCommission, math.min(qty * c.commissionPerShare, tradeVal * c.maxPercentRatio));
  final platform = math.max(c.minPlatform, math.min(qty * c.platformPerShare, tradeVal * c.maxPercentRatio));
  final settlement = qty * c.settlementPerShare;
  final audit = qty * c.auditPerShare;
  var total = commission + platform + settlement + audit;
  double sec = 0, taf = 0;
  if (type == 'sell') {
    sec = math.max(c.minSec, tradeVal * c.secRate);
    taf = math.min(c.maxTaf, math.max(c.minTaf, qty * c.tafPerShare));
    total += sec + taf;
  }
  return FeeResult(double.parse(total.toStringAsFixed(2)), {
    'commission': _f4(commission), 'platform': _f4(platform), 'settlement': _f4(settlement),
    'audit': _f4(audit), 'sec': _f4(sec), 'taf': _f4(taf),
  });
}

class Lot {
  int id;
  double buyPrice, quantity, buyFee;
  bool isManualFee;
  String? presetId;
  String? buyDate; // 'YYYY-MM-DDTHH:mm'
  Map<String, dynamic>? feeBreakdown;
  Lot({required this.id, required this.buyPrice, required this.quantity, required this.buyFee,
    this.isManualFee = false, this.presetId, this.buyDate, this.feeBreakdown});

  Lot.fromJson(Map m)
      : id = (dnum(m['id'])).round(),
        buyPrice = dnum(m['buyPrice']),
        quantity = dnum(m['quantity']),
        buyFee = dnum(m['buyFee']),
        isManualFee = m['isManualFee'] == true,
        presetId = m['presetId']?.toString(),
        buyDate = m['buyDate']?.toString(),
        feeBreakdown = (m['feeBreakdown'] is Map) ? Map<String, dynamic>.from(m['feeBreakdown'] as Map) : null;

  Map<String, dynamic> toJson() => {
        'id': id, 'buyPrice': buyPrice, 'quantity': quantity, 'buyFee': buyFee, 'isManualFee': isManualFee,
        'presetId': presetId, 'buyDate': buyDate, 'feeBreakdown': feeBreakdown,
      };
}

/// 摊薄口径下的持仓汇总
class Pos {
  double qty = 0, buyAmount = 0, sellAmount = 0, feePool = 0;
  Pos();
  Pos.from(Map? m) {
    if (m == null) return;
    qty = dnum(m['qty']); buyAmount = dnum(m['buyAmount']); sellAmount = dnum(m['sellAmount']); feePool = dnum(m['feePool']);
  }
  Map<String, dynamic> toJson() => {'qty': qty, 'buyAmount': buyAmount, 'sellAmount': sellAmount, 'feePool': feePool};
}

class Holding {
  String ticker;
  List<Lot> lots;
  Pos pos;
  Holding({required this.ticker, required this.lots, required this.pos});
  Holding.fromJson(Map m)
      : ticker = (m['ticker'] ?? '').toString(),
        lots = ((m['lots'] as List?) ?? []).map((e) => Lot.fromJson(e as Map)).toList(),
        pos = Pos.from(m['pos'] as Map?);
  Map<String, dynamic> toJson() => {'ticker': ticker, 'lots': lots.map((e) => e.toJson()).toList(), 'pos': pos.toJson()};

  /// 摊薄成本价 = (买入总额 − 卖出总额) / 持仓量（不含手续费）
  double? get costPrice => pos.qty > kQtyEps ? (pos.buyAmount - pos.sellAmount) / pos.qty : null;
}

class RealizedRecord {
  int id;
  String ticker;
  String date; // MM/DD HH:mm
  String? buyDate;
  double buyPrice, qty, sellPrice;
  double? costAtSell;
  double buyPrincipalStr, buyFeeStr, buyFeeAllocated, sellFeeStr, netProfit;
  RealizedRecord({required this.id, required this.ticker, required this.date, this.buyDate,
    this.buyPrice = 0, this.qty = 0, this.sellPrice = 0, this.costAtSell,
    this.buyPrincipalStr = 0, this.buyFeeStr = 0, this.buyFeeAllocated = 0, this.sellFeeStr = 0, this.netProfit = 0});

  RealizedRecord.fromJson(Map m)
      : id = dnum(m['id']).round(),
        ticker = (m['ticker'] ?? '').toString(),
        date = (m['date'] ?? '').toString(),
        buyDate = m['buyDate']?.toString(),
        buyPrice = dnum(m['buyPrice']),
        qty = dnum(m['qty']),
        sellPrice = dnum(m['sellPrice']),
        costAtSell = m['costAtSell'] == null ? null : dnum(m['costAtSell']),
        buyPrincipalStr = dnum(m['buyPrincipalStr']),
        buyFeeStr = dnum(m['buyFeeStr']),
        buyFeeAllocated = dnum(m['buyFeeAllocated']),
        sellFeeStr = dnum(m['sellFeeStr']),
        netProfit = dnum(m['netProfit']);

  Map<String, dynamic> toJson() => {
        'id': id, 'ticker': ticker, 'date': date, 'buyDate': buyDate, 'buyPrice': buyPrice, 'qty': qty,
        'sellPrice': sellPrice, 'costAtSell': costAtSell, 'buyPrincipalStr': buyPrincipalStr,
        'buyFeeStr': buyFeeStr, 'buyFeeAllocated': buyFeeAllocated, 'sellFeeStr': sellFeeStr, 'netProfit': netProfit,
      };
}

class FeePreset {
  String id, name;
  bool builtIn;
  FeeSchedule fees;
  FeePreset({required this.id, required this.name, this.builtIn = false, required this.fees});
  FeePreset.fromJson(Map m)
      : id = (m['id'] ?? '').toString(),
        name = (m['name'] ?? '').toString(),
        builtIn = m['builtIn'] == true,
        fees = FeeSchedule.from(m['fees'] as Map?);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'builtIn': builtIn, 'fees': fees.toJson()};
}

class RebAsset {
  double id;
  String ticker;
  bool isImported;
  double? qty, currentPrice, targetPercent;
  RebAsset({required this.id, required this.ticker, this.isImported = false, this.qty, this.currentPrice, this.targetPercent});
  RebAsset.fromJson(Map m)
      : id = dnum(m['id']), ticker = (m['ticker'] ?? '').toString(), isImported = m['isImported'] == true,
        qty = m['qty'] == null ? null : dnum(m['qty']),
        currentPrice = m['currentPrice'] == null ? null : dnum(m['currentPrice']),
        targetPercent = m['targetPercent'] == null ? null : dnum(m['targetPercent']);
  Map<String, dynamic> toJson() => {'id': id, 'ticker': ticker, 'isImported': isImported, 'qty': qty, 'currentPrice': currentPrice, 'targetPercent': targetPercent};
}

List<FeePreset> defaultFeePresets() => [
      FeePreset(id: 'futu', name: '富途', builtIn: true, fees: FeeSchedule.futu()),
      FeePreset(id: 'webull', name: '微牛', builtIn: true, fees: FeeSchedule.webull()),
    ];

/// 卖出挂单价测算结果
class CalcResult {
  final double sellPrice, baseCost, buyFee, sellFee, actualNetProfit;
  final Map<String, double> sellBreakdown;
  const CalcResult(this.sellPrice, this.baseCost, this.buyFee, this.sellFee, this.actualNetProfit, this.sellBreakdown);
}

/// 测算：给定目标收益（百分比 / 固定金额）反推限价单挂单价（二分逼近，含卖出费）
CalcResult? calcTargetSellPrice(Holding h, FeeSchedule fees, {required double qty, required bool byPercent, required double target, double exchangeRate = 7.82, bool targetInHkd = false}) {
  if (qty <= 0 || h.pos.qty <= 0 || qty > h.pos.qty + 1e-9) return null;
  final cost = h.costPrice ?? 0;
  final baseCost = cost * qty;
  final buyFee = h.pos.qty > 0 ? h.pos.feePool * (qty / h.pos.qty) : 0.0;
  final totalCostBasis = baseCost + buyFee;
  final targetNet = byPercent ? totalCostBasis * (target / 100) : (targetInHkd ? target / exchangeRate : target);
  final required = totalCostBasis + targetNet;
  var low = 0.01;
  var high = math.max(0.01, cost * 100 + targetNet.abs() + 1);
  var optimal = 0.0;
  var feeRes = const FeeResult(0, {});
  for (var i = 0; i < 100; i++) {
    final mid = (low + high) / 2;
    feeRes = calcBrokerFees('sell', mid, qty, fees);
    final net = mid * qty - feeRes.total;
    if (net < required) {
      low = mid;
    } else {
      high = mid;
    }
    optimal = mid;
  }
  final price = (optimal * 100).ceil() / 100;
  final netProfit = price * qty - feeRes.total - totalCostBasis;
  return CalcResult(price, baseCost, buyFee, feeRes.total, netProfit, feeRes.breakdown);
}

/// 卖出结算预览
class SellPreview {
  final double costPrice, buyCostBase, buyFeeAllocated, sellFee, netProfit, netProfitHkd;
  final Map<String, double> sellBreakdown;
  const SellPreview(this.costPrice, this.buyCostBase, this.buyFeeAllocated, this.sellFee, this.netProfit, this.netProfitHkd, this.sellBreakdown);
}

SellPreview? sellPreviewFor(Holding h, FeeSchedule fees, double price, double qty, double exchangeRate) {
  if (price <= 0 || qty <= 0 || qty > h.pos.qty + 1e-9) return null;
  final cost = h.costPrice ?? 0;
  final buyCostBase = cost * qty;
  final buyFeeAllocated = h.pos.qty > 0 ? h.pos.feePool * (qty / h.pos.qty) : 0.0;
  final totalBuy = buyCostBase + buyFeeAllocated;
  final sellFee = calcBrokerFees('sell', price, qty, fees);
  final net = price * qty - sellFee.total - totalBuy;
  return SellPreview(cost, buyCostBase, buyFeeAllocated, sellFee.total, net, net * exchangeRate, sellFee.breakdown);
}

/// 一次性迁移：V5 批次口径 → V6 摊薄口径（重放买卖事件）。已带 pos 的持仓原样保留。
void migrateToAmortized(List<Holding> holdings, List<RealizedRecord> history) {
  // 收集事件
  final events = <String, List<Map<String, dynamic>>>{};
  void push(String t, Map<String, dynamic> ev) => (events[t] ??= []).add(ev);
  for (final h in holdings) {
    for (final l in h.lots) {
      push(h.ticker, {'type': 'buy', 't': l.buyDate, 'qty': l.quantity, 'price': l.buyPrice, 'fee': l.buyFee});
    }
  }
  for (final r in history) {
    final bp = r.buyPrice != 0 ? r.buyPrice : (r.qty > 0 ? r.buyPrincipalStr / r.qty : 0.0);
    push(r.ticker, {'type': 'buy', 't': r.buyDate, 'qty': r.qty, 'price': bp, 'fee': r.buyFeeStr});
    push(r.ticker, {'type': 'sell', 't': _fullSellStamp(r.date), 'qty': r.qty, 'price': r.sellPrice, 'fee': r.sellFeeStr, 'record': r});
  }
  events.forEach((ticker, evs) {
    evs.sort((a, b) {
      String ta = a['type'] == 'buy' && (a['t'] == null || '${a['t']}'.isEmpty) ? '0000' : (a['type'] == 'sell' && (a['t'] == null || '${a['t']}'.isEmpty) ? '9999' : '${a['t']}');
      String tb = b['type'] == 'buy' && (b['t'] == null || '${b['t']}'.isEmpty) ? '0000' : (b['type'] == 'sell' && (b['t'] == null || '${b['t']}'.isEmpty) ? '9999' : '${b['t']}');
      if (ta != tb) return ta.compareTo(tb);
      if (a['type'] != b['type']) return a['type'] == 'buy' ? -1 : 1;
      return 0;
    });
    double qty = 0, buyAmount = 0, sellAmount = 0, feePool = 0;
    for (final e in evs) {
      final q = dnum(e['qty']), p = dnum(e['price']), f = dnum(e['fee']);
      if (e['type'] == 'buy') {
        qty += q; buyAmount += p * q; feePool += f;
      } else {
        final costAtSell = qty > 0 ? (buyAmount - sellAmount) / qty : 0.0;
        final sellQty = math.min(q, qty);
        final allocated = qty > 0 ? feePool * (sellQty / qty) : 0.0;
        final rec = e['record'] as RealizedRecord?;
        if (rec != null) {
          rec.costAtSell = double.parse(costAtSell.toStringAsFixed(4));
          rec.buyFeeAllocated = double.parse(allocated.toStringAsFixed(2));
          rec.netProfit = double.parse(((p - costAtSell) * sellQty - f - allocated).toStringAsFixed(2));
          if (rec.buyPrice == 0) rec.buyPrice = double.parse(costAtSell.toStringAsFixed(4));
        }
        sellAmount += p * sellQty; qty -= sellQty; feePool = math.max(0, feePool - allocated);
      }
    }
    final idx = holdings.indexWhere((h) => h.ticker == ticker);
    if (idx >= 0) holdings[idx].pos = Pos()..qty = qty..buyAmount = m4(buyAmount)..sellAmount = m4(sellAmount)..feePool = m4(math.max(0, feePool));
  });
}

String? _fullSellStamp(String dateStr) {
  final m = RegExp(r'^(\d{2})/(\d{2}) (\d{2}):(\d{2})').firstMatch(dateStr);
  if (m == null) return null;
  return '2026-${m.group(1)}-${m.group(2)}T${m.group(3)}:${m.group(4)}';
}
