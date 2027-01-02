import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'package:yuanying/modules/net_cloud/upstream/data/state_store.dart';

/// 网盘完整状态（含登录凭据）的备份文件读写。
///
/// 恢复先暂存为 pending 文件，在下次网盘服务初始化之前原子替换，避免运行中的
/// Vault、上传队列和下载任务用旧内存状态覆盖刚恢复的数据。
abstract final class CloudStateBackupStore {
  static const sourceName = 'state-v2.json';
  static const pendingName = 'backup-restore.pending.json';

  static File sourceFile(Directory cloudDirectory) =>
      File(p.join(cloudDirectory.path, sourceName));

  static File pendingFile(Directory cloudDirectory) =>
      File(p.join(cloudDirectory.path, pendingName));

  static Future<Uint8List?> read(Directory cloudDirectory) async {
    final file = sourceFile(cloudDirectory);
    if (!file.existsSync()) return null;
    return file.readAsBytes();
  }

  static Future<void> stageRestore(
    Directory cloudDirectory,
    Uint8List bytes,
  ) async {
    // 在确认恢复前校验格式与 checksum，坏文件不能进入下次启动流程。
    decodePlainState(bytes);
    await cloudDirectory.create(recursive: true);
    final temporary = File('${pendingFile(cloudDirectory).path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    final target = pendingFile(cloudDirectory);
    if (target.existsSync()) await target.delete();
    await temporary.rename(target.path);
  }

  static Future<bool> applyPending(
    StateStore store,
    Directory cloudDirectory,
  ) async {
    final pending = pendingFile(cloudDirectory);
    if (!pending.existsSync()) return false;
    try {
      final bytes = await pending.readAsBytes();
      final snapshot = decodePlainState(bytes);
      await store.replaceSnapshot(snapshot);
      await pending.delete();
      return true;
    } catch (_) {
      try {
        final failed = File(
          '${pending.path}.failed-${DateTime.now().microsecondsSinceEpoch}',
        );
        await pending.rename(failed.path);
      } catch (_) {}
      rethrow;
    }
  }
}
