/// 顶栏「下一期更新时间 / 云端更新状态」的纯逻辑（可单测）
library;

/// 美东是否在夏令时（3 月第二个周日 ～ 11 月第一个周日）
bool usIsDst(DateTime d) {
  if (d.month > 3 && d.month < 11) return true;
  if (d.month < 3 || d.month > 11) return false;
  final firstSun = 1 + (7 - (DateTime(d.year, d.month, 1).weekday % 7)) % 7;
  if (d.month == 3) return d.day >= firstSun + 7; // 第二个周日
  return d.day < firstSun; // 11 月第一个周日之前
}

/// 美股 16:00 收盘换算成香港时间：夏令时 04:00、冬令时 05:00（次日）
String usCloseHourHk(DateTime md) => usIsDst(md) ? '04:00' : '05:00';

/// NYSE 全天休市日（2026–2027 两年；每年年初记得补下一年的）
const Set<String> nyseHolidays = {
  // 2026
  '2026-01-01', '2026-01-19', '2026-02-16', '2026-04-03', '2026-05-25',
  '2026-06-19', '2026-07-03', '2026-09-07', '2026-11-26', '2026-12-25',
  // 2027
  '2027-01-01', '2027-01-18', '2027-02-15', '2027-03-26', '2027-05-31',
  '2027-06-18', '2027-07-05', '2027-09-06', '2027-11-25', '2027-12-24',
};

String ymd(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String mdText(DateTime d) => '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

bool isTradingDay(DateTime d) => d.weekday <= 5 && !nyseHolidays.contains(ymd(d));

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// 下一个交易日（严格在其后）
DateTime nextTradingDay(DateTime d) {
  var x = _dateOnly(d).add(const Duration(days: 1));
  while (!isTradingDay(x)) {
    x = x.add(const Duration(days: 1));
  }
  return x;
}

/// 上一个交易日（严格在其前）
DateTime prevTradingDay(DateTime d) {
  var x = _dateOnly(d).subtract(const Duration(days: 1));
  while (!isTradingDay(x)) {
    x = x.subtract(const Duration(days: 1));
  }
  return x;
}

/// 香港时间 → 美东本地时间（按当时是否夏令时取 -4 / -5）
DateTime etNow(DateTime hkt) {
  final utc = hkt.toUtc();
  final guess = utc.subtract(const Duration(hours: 5));
  final off = usIsDst(guess) ? 4 : 5;
  return utc.subtract(Duration(hours: off));
}

/// 最近一个「已经收盘」的美东交易日（美东 16:00 后算当天已收盘）
DateTime lastClosedSession(DateTime nowHkt) {
  final et = etNow(nowHkt);
  final today = _dateOnly(et);
  if (isTradingDay(today) && et.hour >= 16) return today;
  return prevTradingDay(today);
}

/// 顶栏「更新状态」的结构化结果（B 方案：酒红小标 + 加粗主文案 + 第二行小字）
class UpdateStatus {
  final String tag; // 酒红小标：下一期 / 状态
  final String value; // 加粗主文案
  final String detail; // 第二行小字（收盘换算），可能为空
  const UpdateStatus({required this.tag, required this.value, this.detail = ''});
}

/// 覆盖：云端采集中 / 采集失败 / 美股交易中 / 已是最新 / 等今日更新 / 今日休市
UpdateStatus updateStatus({
  Map<String, dynamic>? data,
  Map<String, dynamic>? status,
  required DateTime nowHkt,
}) {
  final md = (data?['marketDate'] ?? '').toString();
  final cutoff = md.length >= 10 ? md.substring(5, 10) : '';
  final state = (status?['state'] ?? '').toString();

  if (state == 'collecting') {
    final started = DateTime.tryParse((status?['startedAt'] ?? '').toString());
    if (started != null) {
      final local = started.toLocal();
      final mins = nowHkt.difference(local).inMinutes;
      final hhmm = '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
      return UpdateStatus(tag: '状态', value: '● 云端采集中… $hhmm 开始 · 已 ${mins < 1 ? '不到 1' : mins} 分钟');
    }
    return const UpdateStatus(tag: '状态', value: '● 云端采集中…');
  }
  if (state == 'error') {
    return UpdateStatus(tag: '状态', value: '今天采集失败（显示 $cutoff 数据），稍后重试');
  }

  final dataDate = md.length >= 10 ? DateTime.tryParse(md) : null;
  if (dataDate == null) return const UpdateStatus(tag: '', value: '');
  final et = etNow(nowHkt);
  final etToday = _dateOnly(et);
  final lastClosed = lastClosedSession(nowHkt);

  // 下一期 = 数据日之后的第一个交易日；报告在美股收盘后的香港次日早上出来
  final nextSession = nextTradingDay(dataDate);
  final windowDay = nextSession.add(const Duration(days: 1));
  final detail = '美东 ${mdText(nextSession)} 16:00 收盘 ＝ 香港 ${mdText(windowDay)} ${usCloseHourHk(nextSession)}';
  final win = '${mdText(windowDay)} 06:30–10:30 更新';

  if (ymd(dataDate) == ymd(lastClosed)) {
    if (isTradingDay(etToday) && et.hour < 16) {
      return UpdateStatus(tag: '下一期', value: '美股交易中 · $win', detail: detail);
    }
    if (!isTradingDay(etToday)) {
      return UpdateStatus(tag: '下一期', value: '今日休市 · $win', detail: detail);
    }
    return UpdateStatus(tag: '下一期', value: win, detail: detail);
  }

  // 数据还没到（今日已收盘或昨天该出的还没出）
  return UpdateStatus(tag: '下一期', value: '等今日更新 · ${mdText(windowDay)} 06:30–10:30', detail: detail);
}
