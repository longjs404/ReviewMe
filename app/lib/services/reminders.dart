import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/periods.dart';
import '../core/plan.dart';
import '../core/repo.dart';
import '../core/util.dart';
import 'settings.dart';

/// 提醒设置（每台设备自己的）。
class ReminderSettings {
  ReminderSettings(this.m);

  final Map<String, dynamic> m;

  bool get enabled => m['enabled'] != false;
  String get daily => asStr(m['daily'], '22:30');

  /// 1=周一 … 7=周日。
  int get weeklyDay => asInt(m['weekly_day'], 5).clamp(1, 7);
  String get weeklyTime => asStr(m['weekly_time'], '17:00');
  String get monthlyTime => asStr(m['monthly_time'], '20:00');
  String get yearlyTime => asStr(m['yearly_time'], '20:00');
  bool get decisions => m['decisions'] != false;
  String get decisionTime => asStr(m['decision_time'], '09:00');

  /// 排周计划的提醒：这一周还没有计划时提醒。1=周一 … 7=周日。
  bool get planning => m['planning'] != false;
  int get planDay => asInt(m['plan_day'], 1).clamp(1, 7);
  String get planTime => asStr(m['plan_time'], '08:30');

  /// 习惯提醒（每个习惯自己设时间，这里是总开关）。
  bool get habits => m['habits'] != false;
}

class PlannedReminder {
  PlannedReminder(this.key, this.at, this.title, this.body, this.payload);

  final String key;
  final DateTime at;
  final String title;
  final String body;

  /// review:周期:期间键、decision:ID
  final String payload;

  int get id => key.codeUnits.fold<int>(7, (a, b) => (a * 31 + b) & 0x7fffffff);
}

(int, int) parseHm(String hhmm, (int, int) fallback) {
  final p = hhmm.split(':');
  if (p.length != 2) return fallback;
  final h = int.tryParse(p[0]), m = int.tryParse(p[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) return fallback;
  return (h, m);
}

/// 未来 [days] 天要弹的提醒。只在对应复盘还没提交时提醒（与 1.0 版相同）。
List<PlannedReminder> planReminders(Repo repo, ReminderSettings s, DateTime now, {int days = 14, int max = 60}) {
  final out = <PlannedReminder>[];
  final today = dateOnly(now);
  final anchors = repo.prefs.anchors;
  bool submitted(String cycle, String key) => repo.entry(cycle, key) != null;
  void add(String cycle, DateTime d, String hm, (int, int) fb, String title, String body) {
    final (h, m) = parseHm(hm, fb);
    final at = DateTime(d.year, d.month, d.day, h, m);
    if (!at.isAfter(now)) return;
    final key = keyFor(cycle, d, anchors);
    if (submitted(cycle, key)) return;
    out.add(PlannedReminder('$cycle:$key:${fmtDate(d)}', at, title, body, 'review:$cycle:$key'));
  }

  for (var i = 0; i < days; i++) {
    final d = addDays(today, i);
    add('day', d, s.daily, (22, 30), '今天的日复盘还没写', '一行记录就够：明天最重要的一件事是什么？');
    if (d.weekday == s.weeklyDay) add('week', d, s.weeklyTime, (17, 0), '该写周复盘了', '本周的时间分配、资产和下周三件事');
    if (d.day == daysInMonth(d.year, d.month)) {
      add('month', d, s.monthlyTime, (20, 0), '今天是月末，写月复盘', '对照时间表看偏差，定下个月的计划调整');
    }
    if (d.month == 12 && d.day >= 28) {
      final extra = [
        for (final c in const ['3y', '5y', '10y'])
          if (isBlockEndYear(c, d.year, anchors) && !submitted(c, keyFor(c, d, anchors))) cycleNames[c]!,
      ];
      add(
        'year',
        d,
        s.yearlyTime,
        (20, 0),
        '年底了，写年复盘',
        extra.isEmpty ? '成绩单、最大的错误、明年的三个目标' : '今年也是${extra.join('、')}的最后一年',
      );
    }
  }
  final pl = Planner(repo);
  if (s.planning) {
    for (var i = 0; i < days; i++) {
      final d = addDays(today, i);
      if (d.weekday != s.planDay) continue;
      final (h, m) = parseHm(s.planTime, (8, 30));
      final at = DateTime(d.year, d.month, d.day, h, m);
      final wk = keyFor('week', d, anchors);
      if (!at.isAfter(now) || pl.completion('week', wk).$2 > 0) continue;
      out.add(PlannedReminder('plan:$wk', at, '排一下这周的计划', '写下这周最重要的三件事，挂到对应的目标上', 'plan:week:${fmtDate(d)}'));
    }
  }
  if (s.habits) {
    final hs = pl.habits().where((h) => h.remind.isNotEmpty).toList();
    for (var i = 0; i < days && i < 7; i++) {
      final d = addDays(today, i);
      final day = fmtDate(d);
      final done = pl.checkinsOn(day);
      for (final hb in hs) {
        if ((done[hb.id] ?? 0) >= hb.threshold) continue;
        final (h, m) = parseHm(hb.remind, (21, 0));
        final at = DateTime(d.year, d.month, d.day, h, m);
        if (!at.isAfter(now)) continue;
        out.add(PlannedReminder('habit:${hb.id}:$day', at, '今天还没打卡：${hb.name}', '打开 ReviewMe 打个卡', 'plan:day:$day'));
      }
    }
  }
  if (s.decisions) {
    final (h, m) = parseHm(s.decisionTime, (9, 0));
    for (final d in repo.decisions()) {
      if (d.reviewed || d.reviewOn.isEmpty) continue;
      final day = parseDay(d.reviewOn);
      if (day == null) continue;
      var at = DateTime(day.year, day.month, day.day, h, m);
      // 已经过了回看日期：今天（或明天）再提醒一次
      if (!at.isAfter(now)) {
        at = DateTime(today.year, today.month, today.day, h, m);
        if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
      }
      if (at.difference(now).inDays > days) continue;
      out.add(PlannedReminder('dec:${d.id}:${fmtDate(at)}', at, '该回看一个决定了', d.title, 'decision:${d.id}'));
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.take(max).toList();
}

/// 系统通知：安卓用本地定时通知；Windows 未打包成 MSIX 的程序排不了可取消的定时通知，
/// 改为程序开着（包括缩到托盘）时每 30 秒检查一次，到点弹出。
class ReminderService {
  ReminderService(this.settings);

  final LocalSettings settings;
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  String status = '';
  Timer? _ticker;
  List<PlannedReminder> _plan = const [];
  final Set<String> _shown = {};
  DateTime _lastTick = DateTime.now();

  /// 点通知打开应用时回调（payload）。
  void Function(String payload)? onOpen;

  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isWindows);

  ReminderSettings get config => ReminderSettings(settings.section('reminders'));

  void save(Map<String, dynamic> changes) => settings.setSection('reminders', {...config.m, ...changes});

  Future<void> init() async {
    if (!supported || _ready) return;
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        windows: WindowsInitializationSettings(
          appName: 'ReviewMe',
          appUserModelId: 'Longjs.ReviewMe',
          guid: '6a2d9f14-3b7e-4c58-9e12-8f4b0d7c3a95',
        ),
      ),
      onDidReceiveNotificationResponse: (r) => onOpen?.call(r.payload ?? ''),
    );
    _ready = true;
  }

  Future<void> requestPermissions() async {
    if (!supported) return;
    await init();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
  }

  Future<String?> launchPayload() async {
    if (!supported) return null;
    await init();
    final d = await _plugin.getNotificationAppLaunchDetails();
    return d?.didNotificationLaunchApp == true ? d?.notificationResponse?.payload : null;
  }

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'rm_reminders',
      '复盘提醒',
      channelDescription: '日、周、月、年复盘和决定回看',
      importance: Importance.high,
      priority: Priority.high,
    ),
    windows: WindowsNotificationDetails(),
  );

  Future<void> reschedule(Repo repo) async {
    if (!supported) return;
    final s = config;
    if (!s.enabled) {
      if (_ready) await _plugin.cancelAll();
      _ticker?.cancel();
      _ticker = null;
      status = '提醒已关闭';
      return;
    }
    await init();
    final now = DateTime.now();
    _plan = planReminders(repo, s, now);
    if (Platform.isWindows) {
      _lastTick = now;
      _ticker ??= Timer.periodic(const Duration(seconds: 30), (_) => _tick());
      status = '电脑端：程序开着（包括缩到托盘）时到点弹出，共 ${_plan.length} 条待提醒';
      return;
    }
    await _plugin.cancelAll();
    for (final r in _plan) {
      await _plugin.zonedSchedule(
        id: r.id,
        scheduledDate: tz.TZDateTime.from(r.at, tz.local),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: r.title,
        body: r.body,
        payload: r.payload,
      );
    }
    status = '已安排 ${_plan.length} 条提醒（系统可能晚几分钟弹出）';
  }

  Future<void> _tick() async {
    final now = DateTime.now();
    for (final r in _plan) {
      if (r.at.isAfter(_lastTick.subtract(const Duration(seconds: 1))) && !r.at.isAfter(now) && _shown.add(r.key)) {
        await _plugin.show(id: r.id, title: r.title, body: r.body, payload: r.payload, notificationDetails: _details);
      }
    }
    _lastTick = now;
  }

  Future<void> showTest() async {
    if (!supported) return;
    await init();
    await _plugin.show(id: 1, title: 'ReviewMe 提醒测试', body: '能看到这条通知，说明提醒可以正常工作。', notificationDetails: _details);
  }

  /// 立即弹一条（情绪关怀等）。
  Future<void> showNow(String title, String body, {String payload = ''}) async {
    if (!supported) return;
    await init();
    await _plugin.show(id: 2, title: title, body: body, payload: payload, notificationDetails: _details);
  }

  void dispose() => _ticker?.cancel();
}
