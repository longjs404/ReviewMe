import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../app_state.dart';
import '../common.dart';
import '../pages/ai_page.dart';
import '../pages/report_page.dart';
import 'ai_settings.dart';
import 'more_settings.dart';
import 'sync_settings.dart';
import 'template_settings.dart';

/// 设置首页：各项设置的入口。
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = appOf(context);
    void push(Widget page) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    Widget tile(IconData icon, String title, String sub, Widget page) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: Text(sub),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => push(page),
    );
    return PageBody(
      maxWidth: 760,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          tile(Icons.tune, '常规', '长周期起算年份、预设标签、目标日期、提醒阈值、外观', const GeneralSettingsPage()),
          tile(Icons.view_list_outlined, '复盘模板', '七个周期的问题，修改保存为新版本', const TemplateSettingsPage()),
          tile(
            Icons.cloud_sync_outlined,
            '同步',
            app.sync.hasRemotes ? app.sync.stateText : '阿里云 OSS，可粘贴 ResearchNote 连接码',
            const SyncSettingsPage(),
          ),
          tile(Icons.auto_awesome_outlined, '大模型', 'AI 分析和年度报告用的服务商与 API Key', const AiSettingsPage()),
          tile(Icons.notifications_outlined, '提醒', '每日、每周、每月、年度复盘和决策回看提醒', const ReminderSettingsPage()),
          tile(Icons.save_outlined, '数据与备份', 'Excel 镜像、自动备份、恢复、导入旧版数据', const DataSettingsPage()),
          tile(Icons.hub_outlined, '联动', _linkSub(app), const LinkageSettingsPage()),
          tile(Icons.lock_outline, '应用锁', app.lock.enabled ? '已开启' : 'PIN 锁定，防止别人看到复盘内容', const LockSettingsPage()),
          const Divider(),
          tile(Icons.description_outlined, '年度报告', '导出 Word 或 Markdown，可附 AI 起草的总结', const ReportPage()),
          tile(Icons.history_edu_outlined, 'AI 摘要', '保存过的 AI 分析', const AiNotesPage()),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于'),
            subtitle: Text('ReviewMe $appVersion · ${Platform.operatingSystem} · 数据在 ${app.paths.dataDir}'),
            onTap: () => infoDialog(
              context,
              'ReviewMe 复盘 $appVersion',
              '日、周、月、年和三年、五年、十年复盘，决策日志、里程碑和长期信号。\n'
                  '数据存在本机（${app.paths.dbPath}），可通过阿里云 OSS 端到端加密同步到其他电脑和手机。\n'
                  '快捷键：Ctrl+1～7 切换周期，Alt+←/→ 上一期/下一期，Ctrl+S 保存草稿，Ctrl+Enter 提交，'
                  'Ctrl+F 搜索记录，Ctrl+Shift+D 今日速填，Ctrl+, 设置。',
            ),
          ),
        ],
      ),
    );
  }

  String _linkSub(AppState app) {
    final h = app.linkHub;
    if (!h.enabled) return '与 LitDesk、ResearchNote、HydroSpeak、InterviewMate 交换活动记录和收件箱';
    return h.lastStatus.isEmpty ? '联动目录 ${h.dir}' : h.lastStatus;
  }
}
