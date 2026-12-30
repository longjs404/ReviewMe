import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:longjs_linkhub/change_sync.dart';
import 'package:longjs_linkhub/managed_oss.dart';
import 'package:rn_sync/rn_sync.dart';

import '../core/util.dart';
import '../sync/engine.dart';
import 'settings.dart';

enum SyncState { notConfigured, idle, syncing, ok, offline, error }

/// OSS 前缀：同一个存储桶里 ReviewMe 用 reviewme/，与 ResearchNote 的 researchnote/ 分开。
const defaultOssPrefix = 'reviewme/';

/// 同步的配置、定时和状态（界面上的同步图标、设置页都看这里）。
class SyncController extends ChangeNotifier {
  SyncController({required this.engine, required this.settings, required this.secrets});

  final SyncEngine engine;
  final LocalSettings settings;
  final SecretStore secrets;

  ManagedOss? managed;
  bool get automatic => managed?.automatic(settings.autoSync) ?? settings.autoSync;
  bool ossEnabled = false;
  OssConfig? oss;
  String passphrase = '';

  bool _running = false;
  late final ChangeSync _queue = ChangeSync(
    read: engine.store.db.meta,
    write: engine.store.db.setMeta,
    ready: () => automatic && hasRemotes && cipherError == null,
    minutes: () => managed?.minutes ?? settings.syncMinutes,
    run: syncNow,
  );
  bool _closed = false;
  DateTime? lastSyncAt;
  DateTime? lastAttemptAt;
  RemoteSyncResult? lastResult;
  final List<String> log = [];
  String? cipherError;

  /// 测试时注入（代替 OSS）。
  RemoteStore? testRemote;

  bool get running => _running;

  int get pending => engine.store.unpushedCount;

  bool get hasRemotes => testRemote != null || (ossEnabled && oss != null && oss!.valid);

  SyncState get state {
    if (_running) return SyncState.syncing;
    if (cipherError != null) return SyncState.error;
    if (!hasRemotes) return SyncState.notConfigured;
    final r = lastResult;
    if (r == null) return SyncState.idle;
    if (!r.ok && !r.offline) return SyncState.error;
    if (r.offline) return SyncState.offline;
    return SyncState.ok;
  }

  String get stateText {
    final p = pending;
    switch (state) {
      case SyncState.notConfigured:
        return '未设置同步（数据只在本机）';
      case SyncState.idle:
        return p > 0 ? '$p 条改动待同步' : '等待同步';
      case SyncState.syncing:
        return '正在同步…';
      case SyncState.ok:
        return p > 0 ? '已存本机，$p 条改动待同步' : '已同步 ${lastSyncAt == null ? '' : fmtShort(lastSyncAt!)}';
      case SyncState.offline:
        return '离线：已存本机${p > 0 ? '，$p 条待同步' : ''}';
      case SyncState.error:
        return cipherError ?? lastResult?.error ?? '同步出错';
    }
  }

  // ───────────────────────── 配置 ─────────────────────────

  Future<void> load() async {
    final s = settings.section('sync');
    ossEnabled = s['oss_enabled'] == true;
    oss = OssConfig.fromJson({
      'prefix': defaultOssPrefix,
      ...asMap(s['oss']),
      'access_key_secret': await secrets.read('oss.secret') ?? '',
    });
    passphrase = await secrets.read('sync.passphrase') ?? '';
    final profile = managed = ManagedOss.load('reviewme');
    if (profile != null) {
      oss = OssConfig.fromJson(profile.config);
      ossEnabled = profile.valid && oss != null;
      passphrase = profile.password;
    }
    engine.deviceName = deviceName;
    await _setupCipher();
  }

  String get deviceName {
    final n = settings.deviceName.trim();
    if (n.isNotEmpty) return n;
    if (Platform.isAndroid) return '安卓手机';
    try {
      return Platform.localHostname;
    } catch (_) {
      return '电脑';
    }
  }

  Future<void> _setupCipher() async {
    cipherError = null;
    if (passphrase.isEmpty) {
      engine.cipher = SyncCipher.plain();
      return;
    }
    final tag = SyncCipher.passphraseTag(passphrase);
    final cached = await secrets.read('sync.key') ?? '';
    final parts = cached.split(':');
    try {
      if (parts.length == 2 && parts[0] == tag) {
        engine.cipher = SyncCipher.fromKeyBytes(base64.decode(parts[1]));
      } else {
        final key = await SyncCipher.deriveKeyBytes(passphrase);
        if (managed == null) await secrets.write('sync.key', '$tag:${base64.encode(key)}');
        engine.cipher = SyncCipher.fromKeyBytes(key);
      }
    } catch (e) {
      cipherError = '加密口令无法使用：$e';
    }
  }

  Future<void> saveConfig({required bool ossEnabled, OssConfig? oss, required String passphrase}) async {
    if (managed != null) throw const FormatException('请在 LinkHub 修改统一同步方案');
    this.ossEnabled = ossEnabled && oss != null;
    this.oss = oss;
    final ossJson = oss?.toJson()?..remove('access_key_secret');
    settings.setSection('sync', {...settings.section('sync'), 'oss_enabled': this.ossEnabled, 'oss': ?ossJson});
    await secrets.write('oss.secret', oss?.accessKeySecret);
    if (passphrase != this.passphrase) {
      this.passphrase = passphrase;
      await secrets.write('sync.passphrase', passphrase);
      await _setupCipher();
    }
    lastResult = null;
    start();
    notifyListeners();
  }

  /// 连接码里的 OSS 设置换成 ReviewMe 自己的前缀（ResearchNote 的连接码用的是 researchnote/）。
  static OssConfig adaptOss(OssConfig o) {
    final p = OssConfig.normalizePrefix(o.prefix);
    final prefix = (p.isEmpty || p == 'researchnote/') ? defaultOssPrefix : p;
    return OssConfig(
      endpoint: o.endpoint,
      bucket: o.bucket,
      accessKeyId: o.accessKeyId,
      accessKeySecret: o.accessKeySecret,
      regionOverride: o.regionOverride,
      prefix: prefix,
    );
  }

  /// 用连接码（ResearchNote 或 ReviewMe 的）填好 OSS 和口令。
  Future<void> applyConnection(ConnectionInfo info) async {
    final shared = info.extra['managed'] == true;
    if (shared) {
      if (managed != null || info.extra['target'] != 'reviewme' || info.oss?.prefix != 'reviewme/') {
        throw const FormatException('请使用 LinkHub 中本应用的配对码');
      }
      final delay = info.extra['minutes'];
      if (delay is int && delay >= 1 && delay <= 1440) settings.syncMinutes = delay;
      if (info.extra['auto'] == 'auto') settings.autoSync = true;
      if (info.extra['auto'] == 'manual') settings.autoSync = false;
    }
    await saveConfig(
      ossEnabled: info.oss != null ? true : ossEnabled,
      oss: info.oss != null ? adaptOss(info.oss!) : oss,
      passphrase: shared || info.passphrase.isNotEmpty ? info.passphrase : passphrase,
    );
  }

  ConnectionInfo connectionInfo({bool includePassphrase = true, Map<String, dynamic> extra = const {}}) =>
      ConnectionInfo(oss: ossEnabled ? oss : null, passphrase: includePassphrase ? passphrase : '', extra: extra);

  RemoteStore? remote() {
    if (testRemote != null) return testRemote;
    if (ossEnabled && oss != null && oss!.valid) return OssRemote(oss!);
    return null;
  }

  // ───────────────────────── 同步 ─────────────────────────

  void _log(String line) {
    log.insert(0, '${fmtTime(DateTime.now())} $line');
    if (log.length > 80) log.removeLast();
  }

  Future<void> syncNow() async {
    if (_closed || _running || !hasRemotes || cipherError != null) return;
    if (managed?.current == false) {
      cipherError = 'LinkHub 账户变更，请重新启动本应用';
      notifyListeners();
      return;
    }
    _queue.begin();
    _running = true;
    lastAttemptAt = DateTime.now();
    notifyListeners();
    var success = false;
    try {
      final r = remote()!;
      try {
        final res = await engine.sync(r);
        lastResult = res;
        success = res.ok;
        if (!res.ok || res.summary != '已是最新') _log('${r.label} · ${res.summary}');
      } finally {
        if (r != testRemote) await r.close();
      }
      if (success) lastSyncAt = DateTime.now();
    } catch (e) {
      success = false;
      _log('同步出错 · $e');
    } finally {
      _running = false;
      _queue.finish(success);
      if (!_closed) notifyListeners();
    }
  }

  void schedule({bool restored = false}) {
    if (_closed || (!restored && pending == 0)) return;
    _queue.changed();
    notifyListeners();
  }

  void start() {
    if (!_closed) _queue.resume(unsent: pending > 0);
  }

  Future<String> test() async {
    final r = remote();
    if (r == null) throw SyncException('还没有启用 OSS 同步');
    try {
      return await engine.test(r);
    } on RemoteException catch (e) {
      throw SyncException(e.message);
    } on CipherException catch (e) {
      throw SyncException(e.message);
    } finally {
      if (r != testRemote) await r.close();
    }
  }

  Future<List<DeviceInfo>> devices() async {
    final r = remote();
    if (r == null) return const [];
    try {
      return await engine.devices(r);
    } catch (_) {
      return const [];
    } finally {
      if (r != testRemote) await r.close();
    }
  }

  @override
  void dispose() {
    _closed = true;
    _queue.dispose();
    super.dispose();
  }
}
