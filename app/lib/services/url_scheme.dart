import 'dart:io';

import 'settings.dart';

/// Windows：把 reviewme:// 链接登记给本程序（写当前用户的注册表，不需要管理员权限）。
/// 其他软件（LitDesk、ResearchNote）点“在 ReviewMe 里打开”时由系统启动本程序并带上链接。
class UrlScheme {
  UrlScheme(this.settings);

  final LocalSettings settings;
  static const scheme = 'reviewme';

  bool get supported => Platform.isWindows;

  /// 默认登记；用户可以在 设置 › 联动 里关掉。
  bool get wanted => settings.get<bool>('scheme_enabled', true);

  String get registeredFor => settings.get<String>('scheme_exe', '');

  String get _key => r'HKCU\Software\Classes\' + scheme;

  Future<bool> _reg(List<String> args) async {
    try {
      final r = await Process.run('reg', args, runInShell: false);
      return r.exitCode == 0;
    } catch (_) {
      return false;
    }
  }

  /// 程序位置变了（换了安装位置、用免安装版）或还没登记过时登记一次。
  Future<void> ensure() async {
    if (!supported || !wanted) return;
    final exe = Platform.resolvedExecutable;
    if (registeredFor == exe) return;
    if (await register()) settings.set('scheme_exe', exe);
  }

  Future<bool> register() async {
    if (!supported) return false;
    final exe = Platform.resolvedExecutable;
    final ok =
        await _reg(['add', _key, '/ve', '/d', 'URL:ReviewMe Protocol', '/f']) &&
        await _reg(['add', _key, '/v', 'URL Protocol', '/d', '', '/f']) &&
        await _reg(['add', '$_key\\DefaultIcon', '/ve', '/d', '"$exe",0', '/f']) &&
        await _reg(['add', '$_key\\shell\\open\\command', '/ve', '/d', '"$exe" "%1"', '/f']);
    if (ok) {
      settings.set('scheme_exe', exe);
      settings.set('scheme_enabled', true);
    }
    return ok;
  }

  Future<bool> unregister() async {
    if (!supported) return false;
    final ok = await _reg(['delete', _key, '/f']);
    settings.set('scheme_exe', '');
    settings.set('scheme_enabled', false);
    return ok;
  }
}
