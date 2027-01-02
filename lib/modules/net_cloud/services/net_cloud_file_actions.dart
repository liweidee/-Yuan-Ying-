import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:yuanying/modules/net_cloud/upstream/core/json.dart';

/// 网盘下载完成后的本机文件操作。
///
/// Android 需要把私有路径转换成带临时读权限的 content URI，不能直接暴露
/// `file://`；Windows 复用系统资源管理器和“打开方式”对话框。其他桌面平台
/// 使用系统 open/xdg-open，分享统一复用项目已有的 share_plus。
class NetCloudFileActions {
  NetCloudFileActions._();

  static final instance = NetCloudFileActions._();

  static const _androidChannel = MethodChannel(
    'com.example.yuanying/net_cloud_files',
  );
  static const _windowsActionsChannel = MethodChannel(
    'com.asterlink.app/file_actions',
  );

  Future<void> openFile(String path, String name) async {
    _requireFile(path);
    try {
      switch (Platform.operatingSystem) {
        case 'android':
          await _androidChannel.invokeMethod<void>('openFile', {
            'path': path,
            'name': name,
          });
        case 'windows':
          await _start('explorer.exe', [path]);
        case 'macos':
          await _start('open', [path]);
        default:
          await _start('xdg-open', [path]);
      }
    } on PlatformException catch (error) {
      throw AppException(error.message ?? '无法打开文件，请检查文件访问权限');
    } on ProcessException {
      throw const AppException('无法打开文件，请检查系统文件关联');
    }
  }

  Future<void> revealFile(String path) async {
    _requireFile(path);
    try {
      switch (Platform.operatingSystem) {
        case 'windows':
          await _windowsActionsChannel.invokeMethod<void>('revealFile', {
            'path': path,
          });
        case 'macos':
          await _start('open', ['-R', path]);
        case 'linux':
          await _start('xdg-open', [p.dirname(path)]);
        default:
          throw const AppException('当前系统不支持打开所在文件夹');
      }
    } on PlatformException catch (error) {
      throw AppException(error.message ?? '无法打开文件所在文件夹');
    } on ProcessException {
      throw const AppException('无法打开文件所在文件夹');
    }
  }

  Future<void> openDirectory(String path) async {
    if (Platform.isIOS) {
      throw const AppException('iOS 暂不支持打开下载目录');
    }
    var exists = false;
    try {
      exists = path.isNotEmpty && Directory(path).existsSync();
    } on FileSystemException {
      exists = false;
    }
    if (!exists) {
      throw const AppException('下载目录不存在或无权限访问');
    }
    try {
      switch (Platform.operatingSystem) {
        case 'android':
          await _androidChannel.invokeMethod<void>('openDirectory', {
            'path': path,
          });
        case 'windows':
          await _windowsActionsChannel.invokeMethod<void>('openDirectory', {
            'path': path,
          });
        case 'macos':
          await _start('open', [path]);
        default:
          await _start('xdg-open', [path]);
      }
    } on PlatformException catch (error) {
      throw AppException(error.message ?? '无法打开下载目录');
    } on ProcessException {
      throw const AppException('无法打开下载目录');
    }
  }

  Future<void> openWith(String path, String name) async {
    _requireFile(path);
    try {
      if (Platform.isAndroid) {
        await _androidChannel.invokeMethod<void>('openWith', {
          'path': path,
          'name': name,
        });
      } else if (Platform.isWindows) {
        await _windowsActionsChannel.invokeMethod<void>('openWith', {
          'path': path,
        });
      } else {
        // macOS/Linux 没有统一的原生“打开方式”接口，使用系统分享面板，
        // 其中会列出可接收该文件的应用。
        await shareFile(path, name);
      }
    } on PlatformException catch (error) {
      throw AppException(error.message ?? '无法选择其他应用，请检查文件访问权限');
    } on ProcessException {
      throw const AppException('无法选择其他应用打开此文件');
    }
  }

  Future<void> shareFile(String path, String name) async {
    _requireFile(path);
    try {
      if (Platform.isAndroid) {
        await _androidChannel.invokeMethod<void>('shareFile', {
          'path': path,
          'name': name,
        });
      } else {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(path, name: name)]),
        );
      }
    } on PlatformException catch (error) {
      throw AppException(error.message ?? '无法分享文件，请检查文件访问权限');
    }
  }

  void _requireFile(String path) {
    var exists = false;
    try {
      exists = path.isNotEmpty && File(path).existsSync();
    } on FileSystemException {
      throw const AppException('无法访问文件，请检查文件权限');
    }
    if (!exists) {
      throw const AppException('文件已被移动或删除');
    }
  }

  Future<void> _start(String executable, List<String> arguments) async {
    final process = await Process.start(
      executable,
      arguments,
      runInShell: false,
      mode: ProcessStartMode.detached,
    );
    // explorer / open / xdg-open 启动后可能长期不退出，必须分离进程，否则
    // 用户界面会无意义地等待超时。可立即检测到的启动错误仍会抛出
    // ProcessException 并由调用方转换成中文提示。
    unawaited(process.exitCode.catchError((Object _) => -1));
  }
}
