import 'util.dart';

/// 复盘周期：日/周/月/年/三年/五年/十年的期间键、日期范围和显示名称。
const cycles = ['day', 'week', 'month', 'year', '3y', '5y', '10y'];

const cycleNames = {
  'day': '日复盘',
  'week': '周复盘',
  'month': '月复盘',
  'year': '年复盘',
  '3y': '三年复盘',
  '5y': '五年复盘',
  '10y': '十年复盘',
};

const cycleShort = {'day': '日', 'week': '周', 'month': '月', 'year': '年', '3y': '三年', '5y': '五年', '10y': '十年'};

const multiYears = {'3y': 3, '5y': 5, '10y': 10};

const defaultAnchors = {'3y': 2027, '5y': 2027, '10y': 2028};

/// 上级复盘时汇总哪些下级记录。
const childCycle = {'week': 'day', 'month': 'week', 'year': 'month', '3y': 'year', '5y': 'year', '10y': 'year'};

const _weekdayCn = '一二三四五六日';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// ISO 周：（周年, 周数）。
(int, int) isoWeek(DateTime d) {
  final day = dateOnly(d);
  final thursday = addDays(day, 4 - day.weekday);
  final jan1 = DateTime(thursday.year, 1, 1);
  final week = (thursday.difference(jan1).inHours / 24).round() ~/ 7 + 1;
  return (thursday.year, week);
}

/// ISO 周的周一。
DateTime isoWeekStart(int year, int week) {
  final jan4 = DateTime(year, 1, 4);
  final week1Monday = addDays(jan4, 1 - jan4.weekday);
  return addDays(week1Monday, (week - 1) * 7);
}

int daysInMonth(int y, int m) => DateTime(y, m + 1, 0).day;

/// 一个期间：周期 + 期间键（例如 day 2026-12-11、week 2026-W50、month 2026-12、year 2026、3y 2027-2029）。
class Period {
  const Period(this.cycle, this.key);

  final String cycle;
  final String key;

  String get id => '$cycle:$key';

  static Period? parseId(String id) {
    final i = id.indexOf(':');
    if (i <= 0) return null;
    final p = Period(id.substring(0, i), id.substring(i + 1));
    return p.valid ? p : null;
  }

  bool get valid {
    try {
      range;
      return cycles.contains(cycle);
    } catch (_) {
      return false;
    }
  }

  (DateTime, DateTime) get range => rangeOf(cycle, key);
  DateTime get start => range.$1;
  DateTime get end => range.$2;

  String get label => periodLabel(cycle, key);
  String get shortLabel => periodShortLabel(cycle, key);
  String get cycleName => cycleNames[cycle] ?? cycle;

  Period shifted(int delta) => Period(cycle, shiftKey(cycle, key, delta));

  @override
  bool operator ==(Object other) => other is Period && other.cycle == cycle && other.key == key;

  @override
  int get hashCode => Object.hash(cycle, key);

  @override
  String toString() => id;
}

int _anchor(String cycle, Map<String, int>? anchors) => (anchors ?? defaultAnchors)[cycle] ?? defaultAnchors[cycle]!;

String keyFor(String cycle, DateTime d, [Map<String, int>? anchors]) {
  switch (cycle) {
    case 'day':
      return fmtDate(d);
    case 'week':
      final (y, w) = isoWeek(d);
      return '$y-W${two(w)}';
    case 'month':
      return '${d.year}-${two(d.month)}';
    case 'year':
      return '${d.year}';
  }
  final n = multiYears[cycle]!;
  final a = _anchor(cycle, anchors);
  final start = a + ((d.year - a) / n).floor() * n;
  return '$start-${start + n - 1}';
}

Period periodFor(String cycle, DateTime d, [Map<String, int>? anchors]) => Period(cycle, keyFor(cycle, d, anchors));

(DateTime, DateTime) rangeOf(String cycle, String key) {
  switch (cycle) {
    case 'day':
      final d = parseDay(key);
      if (d == null) throw FormatException('日期不对：$key');
      return (d, d);
    case 'week':
      final m = RegExp(r'^(\d{4})-W(\d{1,2})$').firstMatch(key);
      if (m == null) throw FormatException('周不对：$key');
      final s = isoWeekStart(int.parse(m[1]!), int.parse(m[2]!));
      return (s, addDays(s, 6));
    case 'month':
      final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(key);
      if (m == null) throw FormatException('月份不对：$key');
      final y = int.parse(m[1]!), mo = int.parse(m[2]!);
      return (DateTime(y, mo, 1), DateTime(y, mo, daysInMonth(y, mo)));
    case 'year':
      final y = int.parse(key);
      return (DateTime(y, 1, 1), DateTime(y, 12, 31));
  }
  final m = RegExp(r'^(\d{4})-(\d{4})$').firstMatch(key);
  if (m == null) throw FormatException('期间不对：$key');
  return (DateTime(int.parse(m[1]!), 1, 1), DateTime(int.parse(m[2]!), 12, 31));
}

String shiftKey(String cycle, String key, int delta) {
  final (s, _) = rangeOf(cycle, key);
  switch (cycle) {
    case 'day':
      return fmtDate(addDays(s, delta));
    case 'week':
      return keyFor('week', addDays(s, 7 * delta));
    case 'month':
      final m = s.year * 12 + (s.month - 1) + delta;
      return '${m ~/ 12}-${two(m % 12 + 1)}';
    case 'year':
      return '${s.year + delta}';
  }
  final n = multiYears[cycle]!;
  final a = s.year + delta * n;
  return '$a-${a + n - 1}';
}

String periodLabel(String cycle, String key) {
  final (s, e) = rangeOf(cycle, key);
  switch (cycle) {
    case 'day':
      return '${s.year}年${s.month}月${s.day}日 星期${_weekdayCn[s.weekday - 1]}';
    case 'week':
      final w = int.parse(key.split('-W')[1]);
      return '${key.split('-W')[0]}年第$w周（${s.month}月${s.day}日–${e.month}月${e.day}日）';
    case 'month':
      return '${s.year}年${s.month}月';
    case 'year':
      return '${s.year}年';
  }
  return '${s.year}–${e.year}年';
}

String periodShortLabel(String cycle, String key) {
  final (s, e) = rangeOf(cycle, key);
  switch (cycle) {
    case 'day':
      return '${s.month}月${s.day}日';
    case 'week':
      return '第${int.parse(key.split('-W')[1])}周';
    case 'month':
      return '${s.month}月';
    case 'year':
      return '${s.year}';
  }
  return '${s.year}–${e.year}';
}

/// 当前日期在该期间里走过的比例（0–1）。
double periodProgress(String cycle, String key, DateTime today) {
  final (s, e) = rangeOf(cycle, key);
  final t = dateOnly(today);
  final total = e.difference(s).inDays + 1;
  if (t.isBefore(s)) return 0;
  if (t.isAfter(e)) return 1;
  return (t.difference(s).inDays + 1) / total;
}

/// 与 [start, end] 有交集的全部期间键（按时间顺序）。
List<String> keysInRange(String cycle, DateTime start, DateTime end, [Map<String, int>? anchors]) {
  final keys = <String>[];
  var k = keyFor(cycle, start, anchors);
  for (var guard = 0; guard < 5000; guard++) {
    final (s, _) = rangeOf(cycle, k);
    if (s.isAfter(end)) break;
    keys.add(k);
    k = shiftKey(cycle, k, 1);
  }
  return keys;
}

/// 某年是否为三年/五年/十年期间的最后一年（用于年底提醒）。
bool isBlockEndYear(String cycle, int year, [Map<String, int>? anchors]) {
  final key = keyFor(cycle, DateTime(year, 6, 1), anchors);
  return rangeOf(cycle, key).$2.year == year;
}
