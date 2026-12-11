import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import '../../core/util.dart';
import '../common.dart';

/// 导出文件：电脑上弹“另存为”，手机上用系统分享（存到文件、发微信或邮箱）。
Future<void> exportBytes(BuildContext context, String fileName, List<int> bytes, String mime) async {
  await guarded(context, () async {
    final name = safeFileName(fileName, max: 120);
    if (Platform.isAndroid || Platform.isIOS) {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(Uint8List.fromList(bytes), mimeType: mime, name: name)],
          fileNameOverrides: [name],
        ),
      );
      return;
    }
    final uri = await FilePicker.saveFile(fileName: name, bytes: Uint8List.fromList(bytes), mimeType: mime);
    if (uri != null && context.mounted) {
      toast(context, '已保存：${uri.isScheme('file') ? uri.toFilePath() : p.basename(uri.path)}');
    }
  });
}

/// 选一个文件夹，返回本地路径（选不到返回 null）。
Future<String?> pickFolder() async {
  final d = await FilePicker.pickDirectory();
  if (d == null) return null;
  return d.isScheme('file') ? d.toFilePath() : d.toString();
}
