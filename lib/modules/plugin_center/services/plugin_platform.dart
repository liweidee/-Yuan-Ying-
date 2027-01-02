import 'dart:ffi' show Abi;
import 'dart:io' show Platform;

/// 插件市场与可执行文件解析使用的平台标识。
abstract final class PluginPlatform {
  static String get key {
    if (Platform.isWindows) return 'win32';
    if (Platform.isAndroid) return 'android';
    if (Platform.isMacOS) {
      if (Abi.current() == Abi.macosArm64) return 'macos-arm64';
      if (Abi.current() == Abi.macosX64) return 'macos-x64';
    }
    return '';
  }

  static String get label {
    switch (key) {
      case 'win32':
        return 'Windows';
      case 'android':
        return 'Android';
      case 'macos-arm64':
        return 'macOS ARM64';
      case 'macos-x64':
        return 'macOS Intel';
      default:
        return '当前平台';
    }
  }

  static bool supports(List<String> platforms) {
    final current = key;
    return current.isNotEmpty && platforms.contains(current);
  }

  /// 当前平台是否具备运行本地网盘驱动服务的能力。
  ///
  /// pan-driver 当前只声明 Windows 与 Android，并依赖对应 Node 运行时。
  static bool get supportsPanDriver => Platform.isWindows || Platform.isAndroid;

  static bool isNodeRuntime(String pluginId) {
    return pluginId == 'nodejs' ||
        pluginId == 'nodejs-win' ||
        pluginId == 'nodejs-macos-arm64' ||
        pluginId == 'nodejs-macos-x64';
  }

  static String get nodeRuntimePluginId {
    if (Platform.isWindows) return 'nodejs-win';
    if (Platform.isAndroid) return 'nodejs';
    if (Platform.isMacOS) return 'nodejs-$key';
    return '';
  }
}
