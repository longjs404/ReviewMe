import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quick_actions/quick_actions.dart';

import '../app_state.dart';
import '../core/legacy_import.dart';
import '../core/periods.dart';
import '../services/linkhub.dart';
import 'common.dart';
import 'pages/ai_page.dart';
import 'pages/calendar_page.dart';
import 'pages/decisions_page.dart';
import 'pages/goals_page.dart';
import 'pages/inbox_page.dart';
import 'pages/lookback_page.dart';
import 'pages/milestones_page.dart';
import 'pages/plan_page.dart';
import 'pages/records_page.dart';
import 'pages/report_page.dart';
import 'pages/review_page.dart';
import 'pages/signals_page.dart';
import 'pages/trends_page.dart';
import 'settings/settings_page.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.selected);

  final String label;
  final IconData icon;
  final IconData selected;
}

const _dests = [
  _Dest('复盘', Icons.edit_note_outlined, Icons.edit_note),
  _Dest('规划', Icons.checklist_outlined, Icons.checklist),
  _Dest('日历', Icons.calendar_month_outlined, Icons.calendar_month),
  _Dest('记录', Icons.list_alt_outlined, Icons.list_alt),
  _Dest('趋势', Icons.show_chart_outlined, Icons.show_chart),
  _Dest('决策', Icons.gavel_outlined, Icons.gavel),
  _Dest('里程碑', Icons.flag_outlined, Icons.flag),
  _Dest('信号', Icons.radar_outlined, Icons.radar),
  _Dest('回看', Icons.history_outlined, Icons.history),
  _Dest('收件箱', Icons.move_to_inbox_outlined, Icons.move_to_inbox),
  _Dest('设置', Icons.settings_outlined, Icons.settings),
];

const _tabReview = 0, _tabPlan = 1, _tabRecords = 3, _tabInbox = 9, _tabSettings = 10;

/// 主框架：电脑上左侧导航栏，手机上底部四个标签（复盘、日历、记录、更多）。
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late AppState app;
  int _tab = 0;
  bool _compact = false;
  final _reviewKey = GlobalKey<ReviewPageState>();
  final _recordsKey = GlobalKey<RecordsPageState>();
  final _planKey = GlobalKey<PlanPageState>();
  final _subs = <StreamSubscription<dynamic>>[];

  @override
  void initState() {
    super.initState();
    app = appOf(context, listen: false);
    _subs.add(app.navigation.listen(_onLink));
    _subs.add(app.native.trayActions.listen(_onTray));
    if (Platform.isWindows) {
      unawaited(app.native.trayShow('ReviewMe 复盘'));
      unawaited(app.native.setCloseToTray(closeToTray(app)));
    }
    if (Platform.isAndroid) {
      const qa = QuickActions();
      qa.initialize((type) {
        if (type == 'quick') app.openLink(const LinkQuick());
        if (type == 'week') app.openLink(LinkReview('week', DateTime.now()));
        if (type == 'today') app.openLink(LinkPlan('day', DateTime.now()));
      });
      qa.setShortcutItems(const [
        ShortcutItem(type: 'today', localizedTitle: '今天的计划和打卡'),
        ShortcutItem(type: 'quick', localizedTitle: '今日速填'),
        ShortcutItem(type: 'week', localizedTitle: '本周复盘'),
      ]);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final l = app.pendingLink;
      if (l != null) {
        app.pendingLink = null;
        _onLink(l);
      }
      _maybeOfferLegacy();
    });
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// 第一次在电脑上打开，且找到了 1.0 版的数据，问一下要不要导入。
  Future<void> _maybeOfferLegacy() async {
    if (!Platform.isWindows || app.legacyImported || app.settings.get<bool>('legacy_offer_done', false)) return;
    final path = LegacyConfig.findDatabase();
    if (path == null || !mounted) return;
    app.settings.set('legacy_offer_done', true);
    final ok = await confirm(
      context,
      '导入旧版复盘数据',
      '找到了 1.0 版的数据库：\n$path\n\n要把里面的复盘记录、草稿、模板、决策、里程碑、信号和 AI 摘要导入新版吗？'
          '旧版设置（长周期起算年份、标签、提醒时间、大模型 Key）也会一起沿用。旧文件不会被修改。',
      ok: '导入',
    );
    if (!ok || !mounted) return;
    await guarded(context, () async {
      final r = await app.importLegacy(path);
      if (mounted) await infoDialog(context, '导入完成', r.summary);
    });
  }

  void _onLink(AppLink l) {
    if (!mounted) return;
    app.pendingLink = null;
    unawaited(app.native.showWindow());
    switch (l) {
      case LinkReview():
        _setCompact(false);
        setState(() => _tab = _tabReview);
        _popToRoot();
        final key = l.key ?? keyFor(l.cycle, l.date, app.repo.prefs.anchors);
        WidgetsBinding.instance.addPostFrameCallback((_) => _reviewKey.currentState?.open(l.cycle, key));
      case LinkDecision():
        final d = app.repo.decision(l.id);
        if (d == null) {
          toast(context, '这条决策已删除或还没同步过来');
          return;
        }
        editDecision(context, d);
      case LinkQuick():
        _setCompact(true);
      case LinkPlan():
        _setCompact(false);
        _popToRoot();
        setState(() => _tab = _tabPlan);
        WidgetsBinding.instance.addPostFrameCallback((_) => _planKey.currentState?.openPeriod(l.period, l.date));
      case LinkGoal():
        _setCompact(false);
        _popToRoot();
        setState(() => _tab = _tabPlan);
        if (l.id.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _planKey.currentState?.openGoals());
          return;
        }
        if (app.planner.goal(l.id) == null) {
          toast(context, '这个目标已删除或还没同步过来');
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _planKey.currentState?.openGoals();
          if (mounted) openGoal(context, l.id);
        });
    }
  }

  void _onTray(String action) {
    switch (action) {
      case 'show':
        unawaited(app.native.showWindow());
      case 'quick':
        _setCompact(true);
      case 'quit':
        unawaited(app.native.quit());
    }
  }

  void _popToRoot() => Navigator.of(context).popUntil((r) => r.isFirst);

  void _setCompact(bool v) {
    if (_compact == v) return;
    if (v) _popToRoot();
    setState(() => _compact = v);
    if (Platform.isWindows) unawaited(app.native.setCompact(v, onTop: v));
  }

  void _goRecordsSearch() {
    if (!isWide(context)) {
      setState(() => _tab = _tabRecords);
    } else {
      setState(() => _tab = _tabRecords);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _recordsKey.currentState?.focusSearch());
  }

  Widget _page(int i) => switch (i) {
    0 => ReviewPage(key: _reviewKey),
    1 => PlanPage(key: _planKey),
    2 => const CalendarPage(),
    3 => RecordsPage(key: _recordsKey),
    4 => const TrendsPage(),
    5 => const DecisionsPage(),
    6 => const MilestonesPage(),
    7 => const SignalsPage(),
    8 => const LookbackPage(),
    9 => const InboxPage(),
    _ => const SettingsPage(),
  };

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    if (_compact) {
      return Scaffold(
        body: SafeArea(child: ReviewPage(compact: true, onExitCompact: () => _setCompact(false))),
      );
    }
    final wide = isWide(context);
    final inbox = app.repo.inboxCount;
    Widget badge(int i, Widget icon) => i == _tabInbox && inbox > 0 ? Badge.count(count: inbox, child: icon) : icon;

    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.keyF, control: true): _goRecordsSearch,
      const SingleActivator(LogicalKeyboardKey.keyD, control: true, shift: true): () => _setCompact(true),
      const SingleActivator(LogicalKeyboardKey.comma, control: true): () => setState(() => _tab = _tabSettings),
    };

    Widget body;
    if (wide) {
      body = Row(
        children: [
          NavigationRail(
            scrollable: true,
            selectedIndex: _tab,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: (i) => setState(() => _tab = i),
            leading: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: IconButton(
                tooltip: '今日速填（Ctrl+Shift+D）',
                icon: const Icon(Icons.bolt),
                onPressed: () => _setCompact(true),
              ),
            ),
            trailing: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _SyncIndicator(app: app),
            ),
            destinations: [
              for (var i = 0; i < _dests.length; i++)
                NavigationRailDestination(
                  icon: badge(i, Icon(_dests[i].icon)),
                  selectedIcon: badge(i, Icon(_dests[i].selected)),
                  label: Text(_dests[i].label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: IndexedStack(index: _tab, children: [for (var i = 0; i < _dests.length; i++) _page(i)]),
          ),
        ],
      );
      return CallbackShortcuts(
        bindings: shortcuts,
        child: Focus(autofocus: true, child: Scaffold(body: body)),
      );
    }

    // 手机：复盘、日历、记录常驻，其余放进“更多”。
    final mobileTab = _tab <= 3 ? _tab : 4;
    final titles = ['复盘', '规划', '日历', '记录', '更多'];
    return CallbackShortcuts(
      bindings: shortcuts,
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: Text(titles[mobileTab]),
            actions: [
              _SyncIndicator(app: app),
              if (mobileTab == 0)
                IconButton(tooltip: '今日速填', icon: const Icon(Icons.bolt), onPressed: () => _setCompact(true)),
            ],
          ),
          body: IndexedStack(
            index: mobileTab,
            children: [
              _page(0),
              _page(1),
              _page(2),
              _page(3),
              MorePage(inbox: inbox),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: mobileTab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              for (var i = 0; i < 4; i++)
                NavigationDestination(
                  icon: Icon(_dests[i].icon),
                  selectedIcon: Icon(_dests[i].selected),
                  label: _dests[i].label,
                ),
              NavigationDestination(
                icon: inbox > 0
                    ? Badge.count(count: inbox, child: const Icon(Icons.more_horiz))
                    : const Icon(Icons.more_horiz),
                label: '更多',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Windows 上点关闭按钮是否缩到托盘（默认是）。
bool closeToTray(AppState app) => app.reminders.config.m['close_to_tray'] != false;

class _SyncIndicator extends StatelessWidget {
  const _SyncIndicator({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final s = app.sync;
    if (!s.hasRemotes) return const SizedBox.shrink();
    final icon = s.running
        ? Icons.sync
        : s.cipherError != null || (s.lastResult?.error ?? '').isNotEmpty
        ? Icons.sync_problem
        : s.pending > 0
        ? Icons.cloud_upload_outlined
        : Icons.cloud_done_outlined;
    return IconButton(tooltip: s.stateText, icon: Icon(icon, size: 20), onPressed: () => unawaited(s.syncNow()));
  }
}

/// 手机上的“更多”：其余页面的入口。
class MorePage extends StatelessWidget {
  const MorePage({super.key, required this.inbox});

  final int inbox;

  @override
  Widget build(BuildContext context) {
    void push(String title, Widget page, {bool ownBar = false}) => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ownBar
            ? page
            : Scaffold(
                appBar: AppBar(title: Text(title)),
                body: page,
              ),
      ),
    );
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap, {Widget? trailing}) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(sub),
      trailing: trailing ?? const Icon(Icons.chevron_right),
      onTap: onTap,
    );
    return ListView(
      children: [
        tile(Icons.history, '回看', '往年今日、目标和里程碑时间线', () => push('回看', const LookbackPage(), ownBar: true)),
        tile(Icons.show_chart, '趋势', '专注、睡眠、运动、情绪和时间分配', () => push('趋势', const TrendsPage())),
        tile(Icons.gavel, '决策日志', '记录判断和信心，到期回看，算校准', () => push('决策日志', const DecisionsPage())),
        tile(Icons.flag, '里程碑', '长期目标、海外经历和任期倒计时', () => push('里程碑', const MilestonesPage())),
        tile(Icons.radar, '长期信号', '持续观察的外部变化', () => push('长期信号', const SignalsPage())),
        tile(
          Icons.move_to_inbox,
          '收件箱',
          '其他软件发来的信号和决策',
          () => push('收件箱', const InboxPage(), ownBar: true),
          trailing: inbox > 0 ? Badge.count(count: inbox, child: const Icon(Icons.chevron_right)) : null,
        ),
        tile(Icons.auto_awesome, 'AI 摘要', '保存过的 AI 分析', () => push('AI 摘要', const AiNotesPage(), ownBar: true)),
        tile(
          Icons.description_outlined,
          '年度报告',
          '导出 Word 或 Markdown',
          () => push('年度报告', const ReportPage(), ownBar: true),
        ),
        const Divider(),
        tile(Icons.settings, '设置', '同步、大模型、提醒、模板、备份', () => push('设置', const SettingsPage())),
      ],
    );
  }
}
