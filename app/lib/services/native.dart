import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 原生功能。
///
/// Windows（runner 里的 C++）：单实例（第二次启动把链接转给正在运行的窗口）、托盘图标和菜单、
/// 关闭时缩到托盘、速填时窗口置顶并缩小。
/// 安卓（MainActivity.kt）：reviewme:// 链接、防截屏。
class NativeBridge {
  NativeBridge() {
    if (supported) _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('reviewme/native');

  static bool get supported => !kIsWeb && (Platform.isWindows || Platform.isAndroid);

  final _links = StreamController<String>.broadcast();
  final _tray = StreamController<String>.broadcast();

  /// 收到的 reviewme:// 链接（第二次启动转过来的、安卓新 Intent）。
  Stream<String> get links => _links.stream;

  /// 托盘菜单：show / quick / quit。
  Stream<String> get trayActions => _tray.stream;

  Future<dynamic> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'onLink':
        final s = '${call.arguments ?? ''}';
        if (s.isNotEmpty) _links.add(s);
      case 'onTray':
        _tray.add('${call.arguments ?? ''}');
    }
    return null;
  }

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// 安卓：启动时带的链接（只取一次）。
  Future<String?> initialLink() => _invoke<String>('getInitialLink');

  /// Windows：显示托盘图标。
  Future<void> trayShow(String tooltip) => _invoke<void>('trayShow', tooltip);

  Future<void> trayHide() => _invoke<void>('trayHide');

  /// Windows：点关闭按钮时缩到托盘（false 则直接退出）。
  Future<void> setCloseToTray(bool v) => _invoke<void>('setCloseToTray', v);

  /// Windows：把窗口调到前面。
  Future<void> showWindow() => _invoke<void>('showWindow');

  /// Windows：速填模式（小窗口、可置顶）。
  Future<void> setCompact(bool compact, {bool onTop = false}) =>
      _invoke<void>('setCompact', {'compact': compact, 'onTop': onTop});

  Future<void> setAlwaysOnTop(bool v) => _invoke<void>('setAlwaysOnTop', v);

  /// Windows：真正退出（托盘菜单“退出”）。
  Future<void> quit() async {
    await _invoke<void>('quit');
    if (Platform.isWindows) exit(0);
  }

  /// 安卓：最近任务里遮住内容、禁止截屏。
  Future<void> setSecure(bool v) => _invoke<void>('setSecure', v);

  void dispose() {
    _links.close();
    _tray.close();
  }
}
