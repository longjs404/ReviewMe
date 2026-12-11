import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 数据存放位置。Windows 上如果 exe 旁边有 portable.txt，就把数据放在 exe 旁边的 data 文件夹（免安装版、U 盘）。
class AppPaths {
  AppPaths(this.dataDir, {this.documentsDir = ''});

  final String dataDir;

  /// 用户的“文档”文件夹（电脑端）。
  final String documentsDir;

  String get dbPath => p.join(dataDir, 'reviewme.db');
  String get settingsPath => p.join(dataDir, 'settings.json');
  String get secretsFallbackPath => p.join(dataDir, 'secrets.dat');
  String get tempDir => p.join(dataDir, 'tmp');

  /// 导出文件（Excel 镜像、年度报告）默认放的文件夹：电脑上是“文档\复盘数据”（与 1.0 版相同），手机上在应用自己的文件夹里。
  String exportsDir = '';

  /// 自动备份的默认位置。
  String backupDir = '';

  /// 联动目录的默认位置：文档\LinkHub。
  String get linkHubDefault => documentsDir.isEmpty ? '' : p.join(documentsDir, 'LinkHub');

  static bool get portable =>
      Platform.isWindows && File(p.join(p.dirname(Platform.resolvedExecutable), 'portable.txt')).existsSync();

  static Future<AppPaths> resolve() async {
    String dir;
    var docs = '';
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      try {
        docs = (await getApplicationDocumentsDirectory()).path;
      } catch (_) {
        docs = p.join(Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'] ?? '.', 'Documents');
      }
    }
    if (portable) {
      dir = p.join(p.dirname(Platform.resolvedExecutable), 'data');
    } else {
      dir = (await getApplicationSupportDirectory()).path;
    }
    final paths = AppPaths(dir, documentsDir: docs);
    if (portable) {
      final base = p.dirname(Platform.resolvedExecutable);
      paths.backupDir = p.join(base, '备份');
      paths.exportsDir = p.join(base, '复盘数据');
    } else if (docs.isNotEmpty) {
      paths.backupDir = p.join(docs, '复盘数据', 'backups');
      paths.exportsDir = p.join(docs, '复盘数据');
    } else {
      paths.backupDir = p.join(dir, 'backups');
      paths.exportsDir = p.join(dir, 'exports');
    }
    for (final d in [paths.dataDir, paths.tempDir]) {
      Directory(d).createSync(recursive: true);
    }
    return paths;
  }
}
