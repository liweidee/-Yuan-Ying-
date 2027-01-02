import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';
import 'package:yuanying/modules/net_cloud/upstream/download/download_activity.dart';

/// 源影网盘上传、跨盘和直写下载共用的后台活动汇总。
///
/// 每次状态变化都从当前队列重新计算，旧的原生调用由 [AsyncGate] 串行化，
/// 因此较早返回的空队列不会把稍后启动的上传或下载前台服务误停掉。
class NetCloudTransferActivity {
  NetCloudTransferActivity({
    required this.downloads,
    required this.uploads,
    required this.rapid,
    required this.publish,
  });

  final DownloadActivity Function() downloads;
  final DownloadActivity Function() uploads;
  final DownloadActivity Function() rapid;
  final Future<void> Function(Json activity) publish;
  final AsyncGate _gate = AsyncGate();

  Future<void> sync() => _gate.run(() async {
    final down = downloads();
    final up = uploads();
    final fast = rapid();
    final mixed =
        [
          down.active,
          up.active,
          fast.active,
        ].where((count) => count > 0).length >
        1;
    await publish({
      'active': down.active + up.active + fast.active,
      'uploads': up.active,
      'rapid': fast.active,
      'progress': mixed
          ? -1
          : down.active > 0
          ? down.progress
          : up.active > 0
          ? up.progress
          : fast.progress,
      'text': [
        if (down.active > 0) '下载 ${down.active} · ${down.text}',
        if (up.active > 0) '上传 ${up.active} · ${up.text}',
        if (fast.active > 0) '跨盘 ${fast.active} · ${fast.text}',
      ].join('；'),
    });
  });
}
