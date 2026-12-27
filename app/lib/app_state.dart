import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:rn_sync/rn_sync.dart';

import 'ai/llm.dart';
import 'core/db.dart';
import 'core/excel_mirror.dart';
import 'core/legacy_import.dart';
import 'core/repo.dart';
import 'core/store.dart';
import 'core/util.dart';
import 'services/app_lock.dart';
import 'services/backup.dart';
import 'services/linkhub.dart';
import 'services/native.dart';
import 'services/paths.dart';
import 'services/reminders.dart';
import 'services/settings.dart';
import 'services/sync_controller.dart';
import 'services/url_scheme.dart';
import 'core/plan.dart';
import 'sync/engine.dart';

const appVersion = '2.1.1';

/// 全局状态：数据库、同步、大模型、联动。数据一变就通知界面刷新。
class AppState extends ChangeNotifier {
  AppState._({
    required this.paths,
    required this.db,
    required this.store,
    required this.repo,
    required this.settings,
    required this.secrets,
    required this.engine,
    required this.sync,
    required this.llm,
    required this.native,
    required this.reminders,
    required this.backup,
    required this.lock,
    required this.linkHub,
  }) {
    _sub = store.changes.listen(_onChange);
    sync.addListener(_bump);
    lock.addListener(notifyListeners);
  }

  static Future<AppState> create() async {
    final paths = await AppPaths.resolve();
    final settings = LocalSettings(paths.settingsPath);
    final secrets = SecureSecretStore(FileSecretStore(paths.secretsFallbackPath));
    final db = AppDatabase.open(paths.dbPath);
    return _assemble(paths, db, settings, secrets);
  }

  /// 测试用：内存数据库、临时文件夹。
  static AppState forTest(String tmpDir) => _assemble(
    AppPaths(tmpDir, documentsDir: tmpDir)
      ..backupDir = p.join(tmpDir, 'backups')
      ..exportsDir = p.join(tmpDir, 'exports'),
    AppDatabase.memory(),
    LocalSettings.memory(),
    MemorySecretStore(),
  );

  static AppState _assemble(AppPaths paths, AppDatabase db, LocalSettings settings, SecretStore secrets) {
    var deviceId = db.meta('device_id');
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = randomDeviceId();
      db.setMeta('device_id', deviceId);
    }
    final store = NoteStore(db, deviceId: deviceId);
    final repo = Repo(store)..seedDefaults();
    final engine = SyncEngine(store: store, deviceName: '', platform: Platform.operatingSystem);
    final sync = SyncController(engine: engine, settings: settings, secrets: secrets);
    return AppState._(
      paths: paths,
      db: db,
      store: store,
      repo: repo,
      settings: settings,
      secrets: secrets,
      engine: engine,
      sync: sync,
      llm: LlmService(settings, secrets),
      native: NativeBridge(),
      reminders: ReminderService(settings),
      backup: AutoBackup(settings, store, defaultDir: paths.backupDir, cipher: () => engine.cipher),
      lock: AppLock(settings),
      linkHub: LinkHub(settings, repo, defaultDir: paths.linkHubDefault, appVersion: appVersion),
    );
  }

  final AppPaths paths;
  final AppDatabase db;
  final NoteStore store;
  final Repo repo;
  final LocalSettings settings;
  final SecretStore secrets;
  final SyncEngine engine;
  final SyncController sync;
  final LlmService llm;
  final NativeBridge native;
  final ReminderService reminders;
  final AutoBackup backup;
  final AppLock lock;
  final LinkHub linkHub;
  late final UrlScheme urlScheme = UrlScheme(settings);
  late final Planner planner = Planner(repo);

  late final StreamSubscription<StoreChange> _sub;

  /// 每次数据变化加一；页面用它判断是否要重新查询。
  int version = 0;
  bool _pending = false;
  bool _background = false;

  /// 界面要打开的东西（链接、通知、托盘菜单）。
  final _nav = StreamController<AppLink>.broadcast();
  Stream<AppLink> get navigation => _nav.stream;
  AppLink? pendingLink;

  void openLink(AppLink link) {
    pendingLink = link;
    _nav.add(link);
  }

  void openLinkText(String raw) {
    final l = AppLink.parse(raw);
    if (l != null) openLink(l);
  }

  void refresh() => notifyListeners();

  void _onChange(StoreChange c) {
    if (!c.remote) sync.schedule();
    _bump();
    _scheduleDerived(c.types);
  }

  Timer? _derivedTimer;
  Timer? _linkTimer;
  bool _entriesChanged = false;

  void _scheduleDerived(Set<String> types) {
    if (types.contains('entry') ||
        types.contains('decision') ||
        types.contains('milestone') ||
        types.contains('obs') ||
        types.contains('task') ||
        types.contains('goal') ||
        types.contains('habit') ||
        types.contains('checkin')) {
      _entriesChanged = true;
    }
    if (!_background) return;
    _derivedTimer?.cancel();
    _derivedTimer = Timer(const Duration(seconds: 4), () {
      unawaited(reminders.reschedule(repo).catchError((_) {}));
      if (_entriesChanged) {
        _entriesChanged = false;
        unawaited(writeExcelMirror());
        runLinkHub();
      }
    });
  }

  void _bump() {
    if (_pending) return;
    _pending = true;
    scheduleMicrotask(() {
      _pending = false;
      if (_disposed) return;
      version++;
      notifyListeners();
    });
  }

  // ───────────────────────── 后台任务 ─────────────────────────

  Future<void> startBackground() async {
    _background = true;
    await sync.load();
    sync.start();
    unawaited(sync.syncNow());
    unawaited(native.setSecure(lock.enabled && lock.secure));
    reminders.onOpen = _onNotification;
    unawaited(reminders.reschedule(repo).catchError((_) {}));
    unawaited(backup.runIfDue());
    native.links.listen(openLinkText);
    if (Platform.isAndroid) {
      final l = await native.initialLink();
      if (l != null) openLinkText(l);
    }
    final payload = await reminders.launchPayload().catchError((_) => null);
    if (payload != null) _onNotification(payload);
    if (linkHub.enabled) {
      runLinkHub();
      _linkTimer = Timer.periodic(const Duration(seconds: 60), (_) => runLinkHub());
    }
    if (excelEnabled && excelPending) unawaited(writeExcelMirror());
    unawaited(urlScheme.ensure());
  }

  void _onNotification(String payload) {
    final parts = payload.split(':');
    if (parts.length >= 3 && parts[0] == 'review') {
      final key = parts.sublist(2).join(':');
      try {
        openLink(LinkReview(parts[1], DateTime.now(), key: key));
      } catch (_) {}
    } else if (parts.length == 3 && parts[0] == 'plan') {
      openLink(LinkPlan(parts[1], parseDay(parts[2]) ?? DateTime.now()));
    } else if (parts.length == 2 && parts[0] == 'decision') {
      openLink(LinkDecision(parts[1]));
    }
  }

  /// 回到前台（手机切回来、窗口获得焦点）：同步、联动、需要时备份。
  void onResume() {
    unawaited(sync.syncNow());
    lock.onForeground();
    if (!_background) return;
    unawaited(backup.runIfDue());
    runLinkHub();
  }

  bool _linkBusy = false;

  void runLinkHub() {
    if (!linkHub.enabled || _linkBusy) return;
    _linkBusy = true;
    try {
      linkHub.run();
    } finally {
      _linkBusy = false;
    }
    notifyListeners();
  }

  void restartLinkHub() {
    _linkTimer?.cancel();
    _linkTimer = null;
    if (linkHub.enabled) {
      runLinkHub();
      _linkTimer = Timer.periodic(const Duration(seconds: 60), (_) => runLinkHub());
    }
  }

  // ───────────────────────── Excel 镜像 ─────────────────────────

  Map<String, dynamic> get _excelCfg => settings.section('excel');
  bool get excelEnabled => _excelCfg.containsKey('enabled') ? _excelCfg['enabled'] == true : Platform.isWindows;
  String get excelPath =>
      asStr(_excelCfg['path']).isEmpty ? p.join(paths.exportsDir, '复盘记录.xlsx') : asStr(_excelCfg['path']);
  bool get excelPending => _excelCfg['pending'] == true;
  String excelStatus = '';
  Timer? _excelRetry;

  /// 重新生成 Excel 镜像。文件被 Excel 打开时写不进去，一分钟后再试。
  Future<bool> writeExcelMirror({bool force = false}) async {
    if (!excelEnabled && !force) return false;
    _excelRetry?.cancel();
    try {
      final bytes = buildExcelMirror(repo);
      final f = File(excelPath);
      f.parent.createSync(recursive: true);
      final tmp = File(p.join(f.parent.path, '.~${p.basenameWithoutExtension(f.path)}.tmp.xlsx'));
      await tmp.writeAsBytes(bytes, flush: true);
      try {
        if (f.existsSync()) f.deleteSync();
        tmp.renameSync(f.path);
      } catch (e) {
        try {
          tmp.deleteSync();
        } catch (_) {}
        rethrow;
      }
      settings.setSection('excel', {..._excelCfg, 'pending': false});
      excelStatus = 'Excel 已同步 ${fmtTime(DateTime.now())}';
      notifyListeners();
      return true;
    } catch (e) {
      settings.setSection('excel', {..._excelCfg, 'pending': true});
      excelStatus = 'Excel 文件正被占用（可能在 Excel 里打开着），数据已存好，关闭 Excel 后会自动补写';
      _excelRetry = Timer(const Duration(minutes: 1), () => unawaited(writeExcelMirror()));
      notifyListeners();
      return false;
    }
  }

  // ───────────────────────── 旧版数据 ─────────────────────────

  bool get legacyImported => settings.get<bool>('legacy_imported', false);

  /// 导入 1.0 版数据库；[applyConfig] 时同时沿用旧版的设置（长周期起算年份、标签、提醒时间、大模型 Key）。
  Future<LegacyImportResult> importLegacy(String dbPath, {bool applyConfig = true}) async {
    final res = importLegacyDatabase(repo, dbPath);
    if (applyConfig) {
      final cfg = LegacyConfig.load();
      if (cfg != null) {
        final prefs = cfg.prefs();
        if (prefs.isNotEmpty) repo.savePrefs(prefs);
        final r = cfg.reminders;
        if (r.isNotEmpty) {
          reminders.save({
            if (r['enabled'] != null) 'enabled': r['enabled'] == true,
            if (asStr(r['daily']).isNotEmpty) 'daily': asStr(r['daily']),
            if (r['weekly_day'] != null) 'weekly_day': asInt(r['weekly_day'], 5),
            if (asStr(r['weekly_time']).isNotEmpty) 'weekly_time': asStr(r['weekly_time']),
            if (asStr(r['monthly_time']).isNotEmpty) 'monthly_time': asStr(r['monthly_time']),
            if (asStr(r['yearly_time']).isNotEmpty) 'yearly_time': asStr(r['yearly_time']),
            if (r['decisions'] != null) 'decisions': r['decisions'] == true,
            if (r['close_to_tray'] != null) 'close_to_tray': r['close_to_tray'] == true,
          });
        }
        settings.set('autosave_seconds', cfg.autosaveSeconds);
        var n = 0;
        for (final (id, base, model, key) in cfg.aiProviders()) {
          final c = llm.config(id);
          if (await llm.apiKey(id) != '' && key.isNotEmpty) continue;
          c.enabled = n == 0 || c.enabled;
          if (base.isNotEmpty && !base.contains('api.anthropic.com')) c.baseUrl = base;
          if (model.isNotEmpty) c.model = model;
          llm.saveProvider(c);
          if (key.isNotEmpty) await llm.setApiKey(id, key);
          n++;
        }
        if (n > 0) res.warnings.add('沿用了旧版的 $n 家大模型设置；旧版的模型名可能已经下线，可在 设置 › 大模型 里“获取模型列表”重新选');
      }
    }
    settings.set('legacy_imported', true);
    unawaited(writeExcelMirror());
    return res;
  }

  // ───────────────────────── 连接码 ─────────────────────────

  /// 本机的连接码（含 OSS、口令和大模型设置），给自己的手机用。
  Future<String> connectionCode() async =>
      ConnectionCode.encode(sync.connectionInfo(extra: {'llm': await llm.exportForConnection()}));

  /// 粘贴 ResearchNote 或 ReviewMe 的连接码。返回说明文字。
  Future<String> applyConnectionCode(String code) async {
    final info = ConnectionCode.parse(code);
    final parts = <String>[];
    if (info.oss != null || info.passphrase.isNotEmpty) {
      await sync.applyConnection(info);
      if (info.oss != null) parts.add('OSS（存储桶 ${info.oss!.bucket}，前缀 ${sync.oss?.prefix ?? ''}）');
      if (info.passphrase.isNotEmpty) parts.add('加密口令');
    }
    final llmCfg = info.extra['llm'];
    if (llmCfg is Map) {
      final n = await llm.importFromConnection(asMap(llmCfg));
      if (n > 0) parts.add('$n 家大模型');
    }
    unawaited(sync.syncNow());
    notifyListeners();
    return parts.isEmpty ? '连接码里没有可用的设置' : '已导入：${parts.join('、')}';
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _derivedTimer?.cancel();
    _linkTimer?.cancel();
    _excelRetry?.cancel();
    reminders.dispose();
    native.dispose();
    _nav.close();
    _sub.cancel();
    sync.dispose();
    store.dispose();
    db.close();
    super.dispose();
  }
}
