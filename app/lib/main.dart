import 'package:longjs_linkhub/plans.dart' as shared;
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rn_sync/rn_sync.dart';

import 'app_state.dart';
import 'services/linkhub.dart' show LinkGoal;
import 'core/docx.dart';
import 'core/excel_mirror.dart';
import 'core/periods.dart';
import 'core/report.dart';
import 'ui/settings/more_settings.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final smoke = args.where((a) => a.startsWith('--smoke-test=')).firstOrNull;
  if (smoke != null) {
    await _smokeTest(smoke.substring('--smoke-test='.length));
    return;
  }
  try {
    final state = await AppState.create();
    // Windows：系统通过 reviewme:// 链接启动时，链接在命令行参数里。
    final link = args.where((a) => a.toLowerCase().startsWith('reviewme:')).firstOrNull;
    if (link != null) state.openLinkText(link);
    runApp(ChangeNotifierProvider<AppState>.value(value: state, child: const ReviewMeApp()));
    await state.startBackground();
  } catch (e, st) {
    runApp(StartupError('$e\n\n$st'));
  }
}

class ReviewMeApp extends StatefulWidget {
  const ReviewMeApp({super.key});

  @override
  State<ReviewMeApp> createState() => _ReviewMeAppState();
}

class _ReviewMeAppState extends State<ReviewMeApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final app = Provider.of<AppState>(context, listen: false);
    if (state == AppLifecycleState.resumed) {
      app.onResume();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      app.lock.onBackground();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = context.select<AppState, String>((s) => s.settings.themeMode);
    return MaterialApp(
      title: 'ReviewMe 复盘',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (mode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      },
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Consumer<AppState>(
        child: const AppShell(),
        builder: (context, state, child) => shared.PlanFrame(
          goals: [
            for (final g in state.planner.goals(includeClosed: false).where((g) => g.active))
              {'id': g.id, 'title': g.title, 'progress': state.planner.goalProgress(g), 'horizon': g.horizon},
          ],
          onOpen: (id) => state.openLink(LinkGoal(id)),
          child: child!,
        ),
      ),
      // 应用锁：盖在所有页面和对话框上面
      builder: (context, child) => Consumer<AppState>(
        builder: (context, app, _) => Stack(
          children: [
            ?child,
            if (app.lock.locked) Overlay(initialEntries: [OverlayEntry(builder: (_) => const LockScreen())]),
          ],
        ),
      ),
    );
  }
}

class StartupError extends StatelessWidget {
  const StartupError(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      appBar: AppBar(title: const Text('ReviewMe 启动失败')),
      body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: SelectableText(message)),
    ),
  );
}

/// 打包后的冒烟测试（CI 用）：数据库、密钥存储、加密、Word 和 Excel 导出都能用就写 ok。
Future<void> _smokeTest(String outPath) async {
  final lines = <String>[];
  try {
    final state = await AppState.create();
    final key = keyFor('day', DateTime(2000, 1, 3), state.repo.prefs.anchors);
    final t = state.repo.activeTemplate('day');
    final id = state.repo.saveEntry('day', key, {'main_task': 'smoke test'}, const [], t.id);
    lines.add('entry=${state.repo.entryById(id)?.answers['main_task']}');
    state.repo.deleteEntry(id);
    lines.add('templates=${cycles.map((c) => state.repo.activeTemplate(c).questions.length).join(',')}');
    await state.secrets.write('smoke.key', 'v1');
    lines.add('secret=${await state.secrets.read('smoke.key')}');
    await state.secrets.write('smoke.key', null);
    final c = await SyncCipher.fromPassphrase('smoke-pass');
    lines.add('cipher=${c.encrypted}');
    lines.add('docx=${buildDocx(buildYearReport(state.repo, 2000)).length > 1000}');
    lines.add('xlsx=${buildExcelMirror(state.repo).length > 1000}');
    lines.add('data=${state.paths.dataDir}');
    lines.add('ok');
  } catch (e, st) {
    lines.add('error=$e\n$st');
  }
  File(outPath).writeAsStringSync(lines.join('\n'));
  exit(0);
}
