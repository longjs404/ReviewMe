import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:rn_sync/rn_sync.dart';

import '../core/store.dart';
import '../core/util.dart';
import 'settings.dart';

/// 自动本地备份：每天第一次启动时备份全部改动，只保留最近几份。
/// 备份文件可以选择用同步口令加密；恢复时与本机数据合并，不会丢掉本机已有的内容。
class AutoBackup {
  AutoBackup(this.settings, this.store, {required this.defaultDir, required this.cipher});

  final LocalSettings settings;
  final NoteStore store;
  final String defaultDir;

  /// 当前的同步加密（有口令时备份也能加密）。
  final SyncCipher Function() cipher;

  static const prefix = 'ReviewMe-备份-';
  static const ext = '.rmbak';

  Map<String, dynamic> get _cfg => settings.section('backup');

  bool get enabled => _cfg.containsKey('enabled') ? _cfg['enabled'] == true : Platform.isWindows;
  String get dir => asStr(_cfg['dir']).isEmpty ? defaultDir : asStr(_cfg['dir']);
  String get extraDir => asStr(_cfg['extra_dir']);
  int get keep => asInt(_cfg['keep'], 30).clamp(1, 365);
  bool get encrypt => _cfg['encrypt'] == true;
  int get last => asInt(_cfg['last']);
  String get lastError => asStr(_cfg['error']);

  void save(Map<String, dynamic> changes) => settings.setSection('backup', {..._cfg, ...changes});

  bool _running = false;

  Future<List<int>> buildBytes({bool? encrypted}) async {
    final ops = [for (final o in store.allOps()) o.toJson()];
    final body = utf8.encode(
      jsonEncode({
        'format': 'reviewme-backup',
        'version': 1,
        'created': DateTime.now().millisecondsSinceEpoch,
        'device': store.deviceId,
        'ops': ops,
      }),
    );
    final c = (encrypted ?? encrypt) ? cipher() : SyncCipher.plain();
    return c.seal(body, 'reviewme-backup');
  }

  /// 距离上次超过 20 小时就备份一次。
  Future<String?> runIfDue({DateTime? now}) async {
    final t = now ?? DateTime.now();
    if (!enabled || t.millisecondsSinceEpoch - last < const Duration(hours: 20).inMilliseconds) return null;
    try {
      return await runNow(now: t);
    } catch (_) {
      return null;
    }
  }

  Future<String> runNow({DateTime? now}) async {
    if (_running) throw StateError('正在备份');
    _running = true;
    final t = now ?? DateTime.now();
    try {
      final d = Directory(dir);
      if (!d.existsSync()) d.createSync(recursive: true);
      final bytes = await buildBytes();
      final name = '$prefix${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}${two(t.second)}$ext';
      final f = File(p.join(d.path, name));
      await f.writeAsBytes(bytes, flush: true);
      _prune(d.path);
      if (extraDir.isNotEmpty) {
        try {
          final x = Directory(extraDir)..createSync(recursive: true);
          await f.copy(p.join(x.path, name));
          _prune(x.path);
        } catch (_) {
          // 额外位置不可用时不影响主备份
        }
      }
      save({'last': t.millisecondsSinceEpoch, 'error': ''});
      return f.path;
    } catch (e) {
      save({'error': '$e'});
      rethrow;
    } finally {
      _running = false;
    }
  }

  List<File> existing([String? folder]) {
    final d = Directory(folder ?? dir);
    if (!d.existsSync()) return const [];
    return d
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith(prefix) && f.path.endsWith(ext))
        .toList()
      ..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
  }

  void _prune(String folder) {
    for (final f in existing(folder).skip(keep)) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
  }

  /// 读备份里的改动。加密备份需要同一个口令（[passphrase] 为空时用当前的同步口令）。
  static Future<List<Op>> readOps(List<int> bytes, SyncCipher current, {String passphrase = ''}) async {
    final c = passphrase.isNotEmpty ? await SyncCipher.fromPassphrase(passphrase) : current;
    final plain = await c.open(bytes, 'reviewme-backup');
    final m = asMap(jsonDecode(utf8.decode(plain)));
    if (m['format'] != 'reviewme-backup') throw const FormatException('这不是 ReviewMe 的备份文件');
    return [for (final o in asList(m['ops'])) Op.fromJson(asMap(o))];
  }

  /// 恢复：把备份里的改动合并进来，返回新增的条数。
  Future<int> restore(List<int> bytes, {String passphrase = ''}) async {
    final ops = await readOps(bytes, cipher(), passphrase: passphrase);
    return store.importOps(ops);
  }
}
