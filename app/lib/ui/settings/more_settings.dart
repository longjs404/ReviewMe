import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/excel_mirror.dart';
import '../../core/legacy_import.dart';
import '../../core/model.dart';
import '../../core/periods.dart';
import '../../core/util.dart';
import '../../services/backup.dart';
import '../../services/reminders.dart';
import '../common.dart';
import '../shell.dart';
import '../widgets/files.dart';

Widget _hint(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
  child: Text(text, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
);

Future<void> _openFolder(String path) async {
  Directory(path).createSync(recursive: true);
  await launchUrl(Uri.file(path));
}

// ───────────────────────── 常规 ─────────────────────────

class GeneralSettingsPage extends StatefulWidget {
  const GeneralSettingsPage({super.key});

  @override
  State<GeneralSettingsPage> createState() => _GeneralSettingsPageState();
}

class _GeneralSettingsPageState extends State<GeneralSettingsPage> {
  Future<void> _editNumber(String title, String current, void Function(String) apply, {String hint = ''}) async {
    final v = await promptText(context, title, initial: current, hint: hint);
    if (v == null) return;
    apply(v.trim());
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final repo = app.repo;
    final prefs = repo.prefs;
    final anchors = prefs.anchors;
    final theme = app.settings.themeMode;
    final autosave = app.settings.get<int>('autosave_seconds', 30);
    return Scaffold(
      appBar: AppBar(title: const Text('常规')),
      body: PageBody(
        maxWidth: 760,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            const SectionTitle('  长周期'),
            for (final c in multiYears.keys)
              ListTile(
                title: Text('${cycleNames[c]}起算年份'),
                subtitle: Text('${anchors[c]} 年起，每 ${{'3y': 3, '5y': 5, '10y': 10}[c]} 年一期'),
                trailing: const Icon(Icons.edit_outlined, size: 18),
                onTap: () => _editNumber('${cycleNames[c]}起算年份', '${anchors[c]}', (v) {
                  final y = int.tryParse(v);
                  if (y == null || y < 1990 || y > 2100) return toast(context, '请输入 1990–2100 之间的年份');
                  repo.savePrefs({
                    'anchors': {...anchors, c: y},
                  });
                }),
              ),
            _hint(context, '改起算年份只影响以后的期间划分，已提交的记录仍按原来的期间保存。'),
            const SectionTitle('  标签'),
            ListTile(
              title: const Text('预设标签'),
              subtitle: Text(prefs.presetTags.join('、')),
              trailing: const Icon(Icons.edit_outlined, size: 18),
              onTap: () async {
                final v = await promptText(
                  context,
                  '预设标签',
                  initial: prefs.presetTags.join('，'),
                  hint: '用逗号或空格分开',
                  multiline: true,
                );
                if (v == null) return;
                final tags = v
                    .split(RegExp(r'[,，、;；\s]+'))
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toSet()
                    .toList();
                repo.savePrefs({'preset_tags': tags});
                if (mounted) setState(() {});
              },
            ),
            const SectionTitle('  复盘与计划'),
            SwitchListTile(
              title: const Text('提交复盘时自动生成下一期计划'),
              subtitle: const Text('“明天第一件事”排到明天，“下周三件事”进下周计划，“下个月的计划调整”进月计划，“明年的三个目标”进目标页'),
              value: prefs.m['review_to_plan'] != false,
              onChanged: (v) {
                repo.savePrefs({'review_to_plan': v});
                setState(() {});
              },
            ),
            const SectionTitle('  里程碑页的两个计数'),
            ListTile(
              title: const Text('海外经历起算日'),
              subtitle: Text(prefs.overseasStart.isEmpty ? '未设置（出国后填，用来累计月数）' : prefs.overseasStart),
              trailing: const Icon(Icons.event_outlined, size: 18),
              onTap: () async {
                final d = await pickDay(context, prefs.overseasStart);
                if (d == null) return;
                repo.savePrefs({'overseas_start': d});
                if (mounted) setState(() {});
              },
            ),
            ListTile(
              title: const Text('海外经历目标月数'),
              subtitle: Text('${prefs.overseasTargetMonths} 个月'),
              onTap: () => _editNumber('目标月数', '${prefs.overseasTargetMonths}', (v) {
                final n = int.tryParse(v);
                if (n != null && n > 0) repo.savePrefs({'overseas_target_months': n});
              }),
            ),
            ListTile(
              title: const Text('任期目标日期'),
              subtitle: Text(prefs.tenureTarget),
              trailing: const Icon(Icons.event_outlined, size: 18),
              onTap: () async {
                final d = await pickDay(context, prefs.tenureTarget, last: DateTime(2080));
                if (d == null || d.isEmpty) return;
                repo.savePrefs({'tenure_target': d});
                if (mounted) setState(() {});
              },
            ),
            const SectionTitle('  提醒阈值'),
            ListTile(
              title: const Text('情绪偏低提醒'),
              subtitle: Text('最近 ${prefs.moodDays} 天平均情绪低于 ${fmtNum(prefs.moodThreshold)} 分时提交日复盘会提醒（每天最多一次）'),
              onTap: () async {
                await _editNumber('情绪阈值（1–10）', fmtNum(prefs.moodThreshold), (v) {
                  final x = double.tryParse(v);
                  if (x != null && x >= 1 && x <= 10) repo.savePrefs({'mood_threshold': x});
                });
                if (!context.mounted) return;
                await _editNumber('统计最近多少天', '${prefs.moodDays}', (v) {
                  final n = int.tryParse(v);
                  if (n != null && n >= 3 && n <= 90) repo.savePrefs({'mood_days': n});
                });
              },
            ),
            ListTile(
              title: Text('“副业积累”占比上限'),
              subtitle: Text('周时间分配里超过 ${(prefs.sideShareLimit * 100).round()}% 时提醒'),
              onTap: () => _editNumber('上限（%）', '${(prefs.sideShareLimit * 100).round()}', (v) {
                final n = double.tryParse(v);
                if (n != null && n > 0 && n < 100) repo.savePrefs({'side_share_limit': n / 100});
              }),
            ),
            _hint(context, '以上设置会同步到其他设备。下面的设置只对本机有效。'),
            const SectionTitle('  本机'),
            ListTile(
              title: const Text('自动保存草稿'),
              subtitle: Text('每 $autosave 秒（重启后生效）'),
              trailing: DropdownButton<int>(
                value: [10, 30, 60, 120, 300].contains(autosave) ? autosave : 30,
                items: [
                  for (final s in [10, 30, 60, 120, 300])
                    DropdownMenuItem(value: s, child: Text(s < 60 ? '$s 秒' : '${s ~/ 60} 分钟')),
                ],
                onChanged: (v) => setState(() => app.settings.set('autosave_seconds', v ?? 30)),
              ),
            ),
            ListTile(
              title: const Text('外观'),
              trailing: DropdownButton<String>(
                value: theme,
                items: const [
                  DropdownMenuItem(value: 'system', child: Text('跟随系统')),
                  DropdownMenuItem(value: 'light', child: Text('浅色')),
                  DropdownMenuItem(value: 'dark', child: Text('深色')),
                ],
                onChanged: (v) {
                  app.settings.set('theme_mode', v ?? 'system');
                  app.refresh();
                },
              ),
            ),
            if (Platform.isWindows)
              SwitchListTile(
                title: const Text('关闭窗口时缩到托盘'),
                subtitle: const Text('提醒照常弹出；托盘菜单里可以“今日速填”或退出'),
                value: closeToTray(app),
                onChanged: (v) {
                  app.reminders.save({'close_to_tray': v});
                  unawaited(app.native.setCloseToTray(v));
                  setState(() {});
                },
              ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 提醒 ─────────────────────────

class ReminderSettingsPage extends StatefulWidget {
  const ReminderSettingsPage({super.key});

  @override
  State<ReminderSettingsPage> createState() => _ReminderSettingsPageState();
}

class _ReminderSettingsPageState extends State<ReminderSettingsPage> {
  static const _weekdays = ['', '周一', '周二', '周三', '周四', '周五', '周六', '周日'];

  Future<void> _time(String key, String current) async {
    final parts = current.split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.tryParse(parts.first) ?? 20, minute: int.tryParse(parts.last) ?? 0),
    );
    if (t == null || !mounted) return;
    _save({key: '${two(t.hour)}:${two(t.minute)}'});
  }

  void _save(Map<String, dynamic> changes) {
    final app = appOf(context, listen: false);
    app.reminders.save(changes);
    unawaited(app.reminders.reschedule(app.repo).catchError((_) {}));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final r = app.reminders.config;
    Widget timeTile(String title, String sub, String key, String value) => ListTile(
      enabled: r.enabled,
      title: Text(title),
      subtitle: Text(sub),
      trailing: Text(value, style: Theme.of(context).textTheme.titleMedium),
      onTap: r.enabled ? () => _time(key, value) : null,
    );
    return Scaffold(
      appBar: AppBar(title: const Text('提醒')),
      body: PageBody(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (!ReminderService.supported) _hint(context, '这个平台不支持系统通知。'),
            SwitchListTile(
              title: const Text('复盘提醒'),
              subtitle: const Text('当期已提交的不再提醒。每台设备单独设置，手机和电脑可以只开一个'),
              value: r.enabled,
              onChanged: (v) async {
                if (v) await app.reminders.requestPermissions();
                _save({'enabled': v});
              },
            ),
            timeTile('每日复盘', '每天', 'daily', r.daily),
            ListTile(
              enabled: r.enabled,
              title: const Text('每周复盘'),
              trailing: DropdownButton<int>(
                value: r.weeklyDay,
                items: [for (var i = 1; i <= 7; i++) DropdownMenuItem(value: i, child: Text(_weekdays[i]))],
                onChanged: r.enabled ? (v) => _save({'weekly_day': v ?? 5}) : null,
              ),
            ),
            timeTile('每周复盘时间', _weekdays[r.weeklyDay], 'weekly_time', r.weeklyTime),
            timeTile('每月复盘', '每月最后一天', 'monthly_time', r.monthlyTime),
            timeTile('年度复盘', '12 月 28 日起每天，直到提交（三年、五年、十年期末年会一并提醒）', 'yearly_time', r.yearlyTime),
            SwitchListTile(
              title: const Text('决策回看提醒'),
              subtitle: const Text('决策到了回看日期还没填结果时提醒'),
              value: r.decisions,
              onChanged: r.enabled ? (v) => _save({'decisions': v}) : null,
            ),
            timeTile('决策回看时间', '回看日当天', 'decision_time', r.decisionTime),
            SwitchListTile(
              title: const Text('排周计划提醒'),
              subtitle: const Text('这一周还没有计划时提醒'),
              value: r.planning,
              onChanged: r.enabled ? (v) => _save({'planning': v}) : null,
            ),
            ListTile(
              enabled: r.enabled && r.planning,
              title: const Text('哪天提醒排计划'),
              trailing: DropdownButton<int>(
                value: r.planDay,
                items: [for (var i = 1; i <= 7; i++) DropdownMenuItem(value: i, child: Text(_weekdays[i]))],
                onChanged: r.enabled && r.planning ? (v) => _save({'plan_day': v ?? 1}) : null,
              ),
            ),
            timeTile('排计划提醒时间', _weekdays[r.planDay], 'plan_time', r.planTime),
            SwitchListTile(
              title: const Text('习惯提醒'),
              subtitle: const Text('每个习惯在 规划 › 习惯 里单独设时间，当天没打卡才提醒'),
              value: r.habits,
              onChanged: r.enabled ? (v) => _save({'habits': v}) : null,
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('发一条测试通知'),
                  onPressed: () => guarded(context, () async {
                    await app.reminders.requestPermissions();
                    await app.reminders.showTest();
                  }),
                ),
              ),
            ),
            if (Platform.isWindows) _hint(context, '电脑上提醒在 ReviewMe 运行时（包括缩到托盘时）弹出；退出程序后不会提醒。'),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 数据与备份 ─────────────────────────

class DataSettingsPage extends StatefulWidget {
  const DataSettingsPage({super.key});

  @override
  State<DataSettingsPage> createState() => _DataSettingsPageState();
}

class _DataSettingsPageState extends State<DataSettingsPage> {
  Future<void> _importLegacy() async {
    final app = appOf(context, listen: false);
    String? path = LegacyConfig.findDatabase();
    if (path != null) {
      final use = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('导入旧版数据'),
          content: Text('找到了旧版数据库：\n$path'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, 'pick'), child: const Text('选别的文件')),
            FilledButton(onPressed: () => Navigator.pop(c, 'use'), child: const Text('导入这个')),
          ],
        ),
      );
      if (use == null) return;
      if (use == 'pick') path = null;
    }
    if (path == null) {
      final f = await FilePicker.pickFile();
      if (f == null) return;
      path = f.path;
      if (path == null) {
        if (mounted) toast(context, '读不到这个文件的路径');
        return;
      }
    }
    if (!mounted) return;
    final again = app.legacyImported
        ? await confirm(context, '再导入一次？', '已经导入过。再次导入会用旧版的内容覆盖同一条记录在新版里的修改。', ok: '继续导入')
        : true;
    if (!again || !mounted) return;
    final p = path;
    await guarded(context, () async {
      final r = await app.importLegacy(p, applyConfig: Platform.isWindows);
      if (!mounted) return;
      await infoDialog(context, '导入完成', [r.summary, ...r.warnings].join('\n\n'));
    });
    if (mounted) setState(() {});
  }

  Future<void> _restore() async {
    final app = appOf(context, listen: false);
    final f = await FilePicker.pickFile();
    if (f == null || !mounted) return;
    final bytes = await f.readAsBytes();
    if (!mounted) return;
    await guarded(context, () async {
      int n;
      try {
        n = await app.backup.restore(bytes);
      } on FormatException {
        rethrow;
      } catch (_) {
        if (!mounted) return;
        final pass = await promptText(context, '这份备份是加密的', hint: '输入当时的加密口令', obscure: true);
        if (pass == null || pass.isEmpty) return;
        n = await app.backup.restore(bytes, passphrase: pass);
      }
      if (mounted) toast(context, n == 0 ? '备份里的内容这里都有了' : '已恢复，合并了 $n 条改动');
      if (n > 0) app.sync.schedule(restored: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final b = app.backup;
    final files = b.existing();
    final canPickDir = !Platform.isAndroid;
    return Scaffold(
      appBar: AppBar(title: const Text('数据与备份')),
      body: PageBody(
        maxWidth: 760,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            const SectionTitle('  Excel 镜像'),
            SwitchListTile(
              title: const Text('自动生成 复盘记录.xlsx'),
              subtitle: Text(app.excelStatus.isEmpty ? '每次提交后更新，七个周期各一张表，另有决策、里程碑、信号、AI 摘要' : app.excelStatus),
              value: app.excelEnabled,
              onChanged: (v) {
                app.settings.setSection('excel', {...app.settings.section('excel'), 'enabled': v});
                if (v) unawaited(app.writeExcelMirror());
                setState(() {});
              },
            ),
            if (app.excelEnabled)
              ListTile(
                title: const Text('位置'),
                subtitle: Text(app.excelPath),
                trailing: Wrap(
                  children: [
                    if (canPickDir)
                      IconButton(
                        tooltip: '换个文件夹',
                        icon: const Icon(Icons.drive_folder_upload_outlined),
                        onPressed: () async {
                          final d = await pickFolder();
                          if (d == null) return;
                          app.settings.setSection('excel', {
                            ...app.settings.section('excel'),
                            'path': '$d${Platform.pathSeparator}复盘记录.xlsx',
                          });
                          unawaited(app.writeExcelMirror());
                          setState(() {});
                        },
                      ),
                    IconButton(
                      tooltip: '立即更新',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => guarded(context, () async {
                        final ok = await app.writeExcelMirror(force: true);
                        if (context.mounted) toast(context, ok ? '已更新' : app.excelStatus);
                      }),
                    ),
                  ],
                ),
              ),
            if (!app.excelEnabled || Platform.isAndroid)
              ListTile(
                leading: const Icon(Icons.table_view_outlined),
                title: const Text('导出一份 Excel'),
                onTap: () => exportBytes(
                  context,
                  '复盘记录-${fmtDate(DateTime.now())}.xlsx',
                  buildExcelMirror(app.repo),
                  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                ),
              ),
            const SectionTitle('  自动备份'),
            SwitchListTile(
              title: const Text('每天自动备份'),
              subtitle: Text(
                b.last == 0
                    ? '完整备份全部记录和历史，保留最近 ${b.keep} 份'
                    : '上次 ${fmtShort(fromMs(b.last))} · 已有 ${files.length} 份${b.lastError.isEmpty ? '' : ' · 上次失败：${b.lastError}'}',
              ),
              value: b.enabled,
              onChanged: (v) => setState(() => b.save({'enabled': v})),
            ),
            ListTile(
              title: const Text('备份位置'),
              subtitle: Text(b.dir),
              trailing: canPickDir
                  ? Wrap(
                      children: [
                        IconButton(
                          tooltip: '打开文件夹',
                          onPressed: () => _openFolder(b.dir),
                          icon: const Icon(Icons.folder_open_outlined),
                        ),
                        IconButton(
                          tooltip: '换个位置',
                          onPressed: () async {
                            final d = await pickFolder();
                            if (d != null) setState(() => b.save({'dir': d}));
                          },
                          icon: const Icon(Icons.drive_folder_upload_outlined),
                        ),
                      ],
                    )
                  : null,
            ),
            if (canPickDir)
              ListTile(
                title: const Text('再复制一份到'),
                subtitle: Text(b.extraDir.isEmpty ? '未设置（可以选网盘同步文件夹或移动硬盘）' : b.extraDir),
                trailing: Wrap(
                  children: [
                    if (b.extraDir.isNotEmpty)
                      IconButton(
                        tooltip: '不再复制',
                        onPressed: () => setState(() => b.save({'extra_dir': ''})),
                        icon: const Icon(Icons.close),
                      ),
                    IconButton(
                      tooltip: '选择文件夹',
                      onPressed: () async {
                        final d = await pickFolder();
                        if (d != null) setState(() => b.save({'extra_dir': d}));
                      },
                      icon: const Icon(Icons.drive_folder_upload_outlined),
                    ),
                  ],
                ),
              ),
            SwitchListTile(
              title: const Text('备份加密'),
              subtitle: Text(app.sync.passphrase.isEmpty ? '先在 设置 › 同步 里设加密口令' : '用同步的加密口令加密；恢复时需要同一个口令'),
              value: b.encrypt && app.sync.passphrase.isNotEmpty,
              onChanged: app.sync.passphrase.isEmpty ? null : (v) => setState(() => b.save({'encrypt': v})),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  BusyButton(
                    label: '立即备份',
                    icon: Icons.save_outlined,
                    onPressed: () => guarded(context, () async {
                      final f = await b.runNow();
                      if (context.mounted) toast(context, '已备份：$f');
                      if (mounted) setState(() {});
                    }),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.ios_share),
                    label: const Text('导出备份文件'),
                    onPressed: () => guarded(context, () async {
                      final bytes = await b.buildBytes();
                      if (!context.mounted) return;
                      await exportBytes(
                        context,
                        'ReviewMe-备份-${fmtDate(DateTime.now())}${AutoBackup.ext}',
                        bytes,
                        'application/octet-stream',
                      );
                    }),
                  ),
                  OutlinedButton.icon(icon: const Icon(Icons.restore), label: const Text('从备份恢复'), onPressed: _restore),
                ],
              ),
            ),
            _hint(context, '恢复是合并：不会删除或覆盖现有内容，恢复后会同步到其他设备。'),
            const SectionTitle('  旧版数据'),
            ListTile(
              leading: const Icon(Icons.move_down),
              title: const Text('导入 1.0 版数据'),
              subtitle: Text(
                app.legacyImported
                    ? '已导入过'
                    : Platform.isWindows
                    ? '自动查找 文档/复盘数据/review.db，也可以手动选择'
                    : '选择从电脑拷过来的 review.db（一般在电脑上导入一次，再同步到手机即可）',
              ),
              onTap: _importLegacy,
            ),
            const SectionTitle('  本机数据'),
            ListTile(
              title: const Text('数据文件夹'),
              subtitle: Text(app.paths.dataDir),
              trailing: canPickDir
                  ? IconButton(
                      tooltip: '打开',
                      icon: const Icon(Icons.folder_open_outlined),
                      onPressed: () => _openFolder(app.paths.dataDir),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 联动 ─────────────────────────

class LinkageSettingsPage extends StatefulWidget {
  const LinkageSettingsPage({super.key});

  @override
  State<LinkageSettingsPage> createState() => _LinkageSettingsPageState();
}

class _LinkageSettingsPageState extends State<LinkageSettingsPage> {
  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final h = app.linkHub;
    final apps = h.enabled ? h.registeredApps() : const <Map<String, dynamic>>[];
    return Scaffold(
      appBar: AppBar(title: const Text('联动')),
      body: PageBody(
        maxWidth: 760,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            _hint(
              context,
              'LitDesk、ResearchNote、HydroSpeak、InterviewMate 和 ReviewMe 通过同一个“联动目录”交换文件：'
              '它们每天的阅读、会议、练习记录会出现在复盘的汇总里；它们发来的信号和决策进收件箱，附注挂到对应日期。'
              'ReviewMe 也把每次提交的复盘写进去，供其他软件显示。',
            ),
            SwitchListTile(
              title: const Text('启用联动'),
              subtitle: Text(h.lastStatus.isEmpty ? '每分钟检查一次' : h.lastStatus),
              value: h.enabled,
              onChanged: (v) {
                h.save({'enabled': v});
                app.restartLinkHub();
                setState(() {});
              },
            ),
            ListTile(
              enabled: h.enabled,
              title: const Text('联动目录'),
              subtitle: Text(h.dir.isEmpty ? '未设置' : h.dir),
              trailing: Wrap(
                children: [
                  if (!Platform.isAndroid)
                    IconButton(
                      tooltip: '打开',
                      icon: const Icon(Icons.folder_open_outlined),
                      onPressed: h.dir.isEmpty ? null : () => _openFolder(h.dir),
                    ),
                  IconButton(
                    tooltip: '换个位置（所有软件要用同一个）',
                    icon: const Icon(Icons.drive_folder_upload_outlined),
                    onPressed: () async {
                      final d = await pickFolder();
                      if (d == null) return;
                      h.save({'dir': d});
                      app.restartLinkHub();
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
            if (h.enabled)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('立即检查'),
                    onPressed: () {
                      app.runLinkHub();
                      setState(() {});
                    },
                  ),
                ),
              ),
            if (Platform.isAndroid) _hint(context, '手机上其他软件的活动一般由电脑写进联动目录，再随复盘同步过来，所以手机上通常不用开。'),
            if (apps.isNotEmpty) ...[
              const SectionTitle('  已登记的软件'),
              for (final a in apps)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.apps),
                  title: Text('${a['name'] ?? a['app']} ${a['version'] ?? ''}'),
                  subtitle: Text('最近 ${asStr(a['updated'] ?? a['seen'] ?? '')}'),
                ),
            ],
            if (app.urlScheme.supported) ...[
              const SectionTitle('  reviewme:// 链接'),
              SwitchListTile(
                title: const Text('让其他软件能打开 ReviewMe 的某一期复盘'),
                subtitle: Text(app.urlScheme.registeredFor.isEmpty ? '未登记' : '已登记到 ${app.urlScheme.registeredFor}'),
                value: app.urlScheme.wanted && app.urlScheme.registeredFor.isNotEmpty,
                onChanged: (v) => guarded(context, () async {
                  final ok = v ? await app.urlScheme.register() : await app.urlScheme.unregister();
                  if (!ok && context.mounted) toast(context, '写注册表失败');
                  if (mounted) setState(() {});
                }),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── 应用锁 ─────────────────────────

class LockSettingsPage extends StatefulWidget {
  const LockSettingsPage({super.key});

  @override
  State<LockSettingsPage> createState() => _LockSettingsPageState();
}

class _LockSettingsPageState extends State<LockSettingsPage> {
  Future<String?> _askPin(String title) async {
    final a = await promptText(context, title, hint: '4～8 位数字', obscure: true);
    if (a == null || !mounted) return null;
    if (!RegExp(r'^\d{4,8}$').hasMatch(a.trim())) {
      toast(context, 'PIN 要 4～8 位数字');
      return null;
    }
    final b = await promptText(context, '再输一次', hint: '确认 PIN', obscure: true);
    if (b == null || !mounted) return null;
    if (a.trim() != b.trim()) {
      toast(context, '两次输入不一样');
      return null;
    }
    return a.trim();
  }

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    final lock = app.lock;
    return Scaffold(
      appBar: AppBar(title: const Text('应用锁')),
      body: PageBody(
        maxWidth: 640,
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            SwitchListTile(
              title: const Text('打开应用锁'),
              subtitle: const Text('打开应用、或在后台待了一会儿再回来时要输 PIN。PIN 只在本机'),
              value: lock.enabled,
              onChanged: (v) async {
                if (v) {
                  final pin = await _askPin('设置 PIN');
                  if (pin != null) lock.setPin(pin);
                } else {
                  final pin = await promptText(context, '输入当前 PIN 关闭应用锁', obscure: true);
                  if (pin != null && lock.check(pin)) {
                    lock.disable();
                    await app.native.setSecure(false);
                  } else if (pin != null && context.mounted) {
                    toast(context, 'PIN 不对');
                  }
                }
                if (mounted) setState(() {});
              },
            ),
            if (lock.enabled) ...[
              ListTile(
                title: const Text('后台多久后重新锁定'),
                trailing: DropdownButton<int>(
                  value: [0, 1, 5, 15, 60].contains(lock.timeoutMinutes) ? lock.timeoutMinutes : 5,
                  items: const [
                    DropdownMenuItem(value: 0, child: Text('立即')),
                    DropdownMenuItem(value: 1, child: Text('1 分钟')),
                    DropdownMenuItem(value: 5, child: Text('5 分钟')),
                    DropdownMenuItem(value: 15, child: Text('15 分钟')),
                    DropdownMenuItem(value: 60, child: Text('1 小时')),
                  ],
                  onChanged: (v) => setState(() => lock.setOptions(timeout: v ?? 5)),
                ),
              ),
              if (Platform.isAndroid)
                SwitchListTile(
                  title: const Text('隐私遮挡'),
                  subtitle: const Text('最近任务里不显示内容，也不能截屏'),
                  value: lock.secure,
                  onChanged: (v) async {
                    lock.setOptions(secure: v);
                    await app.native.setSecure(v);
                    if (mounted) setState(() {});
                  },
                ),
              ListTile(
                leading: const Icon(Icons.password),
                title: const Text('修改 PIN'),
                onTap: () async {
                  final old = await promptText(context, '输入当前 PIN', obscure: true);
                  if (old == null || !context.mounted) return;
                  if (!lock.check(old)) {
                    toast(context, 'PIN 不对');
                    return;
                  }
                  final pin = await _askPin('新的 PIN');
                  if (pin != null) lock.setPin(pin);
                  if (context.mounted) toast(context, '已修改');
                },
              ),
              ListTile(leading: const Icon(Icons.lock_clock), title: const Text('现在锁定'), onTap: lock.lockNow),
            ],
          ],
        ),
      ),
    );
  }
}

/// 锁屏：输 PIN 解锁。
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _ctl = TextEditingController();
  String _msg = '';

  void _try() {
    final lock = appOf(context, listen: false).lock;
    if (lock.check(_ctl.text.trim())) return;
    _ctl.clear();
    final wait = lock.waitLeft;
    setState(() => _msg = wait > Duration.zero ? '输错太多次，请 ${wait.inSeconds} 秒后再试' : 'PIN 不对');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 48, color: scheme.primary),
              const SizedBox(height: 12),
              Text('ReviewMe 已锁定', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 16),
              TextField(
                controller: _ctl,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, letterSpacing: 8),
                decoration: InputDecoration(hintText: 'PIN', errorText: _msg.isEmpty ? null : _msg),
                onSubmitted: (_) => _try(),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _try, child: const Text('解锁')),
            ],
          ),
        ),
      ),
    );
  }
}
