import 'package:file_selector/file_selector.dart';

typedef PickedUpload = ({String? folderLocation, List<XFile> files});
typedef UploadSelectionHandler<T> = Future<T?> Function(PickedUpload selection);

/// 先完成系统文件/目录选择，再把已选内容交给进度与入队阶段。
///
/// 系统选择器本身就是可见的用户交互，之前不应再叠加应用内加载弹窗；用户
/// 取消选择时直接返回，不进入扫描、校验或入队流程。
Future<T?> pickUploadSelection<T>({
  required bool folder,
  required List<XFile>? droppedFiles,
  required Future<List<XFile>> Function() pickFiles,
  required Future<String?> Function() pickFolder,
  required UploadSelectionHandler<T> selected,
}) async {
  if (folder) {
    final location = await pickFolder();
    if (location == null) return null;
    return selected((folderLocation: location, files: const []));
  }
  if (droppedFiles != null) {
    if (droppedFiles.isEmpty) return null;
    return selected((folderLocation: null, files: droppedFiles));
  }
  final files = await pickFiles();
  if (files.isEmpty) return null;
  return selected((folderLocation: null, files: files));
}
