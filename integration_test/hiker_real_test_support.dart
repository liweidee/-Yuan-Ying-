import 'dart:io';

import 'package:path/path.dart' as path;

abstract final class HikerRealTestEnvironment {
  static String resolve(String name, {String define = ''}) {
    if (define.trim().isNotEmpty) return define.trim();
    final value = Platform.environment[name]?.trim() ?? '';
    if (value.isNotEmpty) return value;
    return switch (name) {
      'HIKER_ACTUAL_HIVE_ROOT' => _documentsDirectory,
      'HIKER_ACTUAL_DATA_ROOT' => _hikerDataDirectory,
      'HIKER_QJS_LIB' => _quickJsLibrary,
      _ => '',
    };
  }

  static Future<void> copyHiveFiles(
    Directory source,
    Directory target, {
    bool Function(String name)? include,
  }) async {
    await target.create(recursive: true);
    if (!source.existsSync()) return;
    for (final entity in source.listSync()) {
      if (entity is File && entity.path.endsWith('.hive')) {
        final name = path.basename(entity.path);
        if (include?.call(name) ?? true) {
          await entity.copy(path.join(target.path, name));
        }
      }
    }
  }

  static Future<void> copyDirectory(
    Directory source,
    Directory target,
  ) async {
    await target.create(recursive: true);
    if (!source.existsSync()) return;
    for (final entity in source.listSync(
      recursive: true,
      followLinks: false,
    )) {
      final relative = path.relative(entity.path, from: source.path);
      final destination = path.join(target.path, relative);
      if (entity is Directory) {
        await Directory(destination).create(recursive: true);
      } else if (entity is File) {
        await Directory(path.dirname(destination)).create(recursive: true);
        await entity.copy(destination);
      }
    }
  }

  static String get _documentsDirectory {
    final profile = Platform.environment['USERPROFILE']?.trim() ?? '';
    return profile.isEmpty ? '' : path.join(profile, 'Documents');
  }

  static String get _hikerDataDirectory {
    final appData = Platform.environment['APPDATA']?.trim() ?? '';
    return appData.isEmpty
        ? ''
        : path.join(appData, 'com.example', 'yuanying', 'hiker');
  }

  static String get _quickJsLibrary {
    final appData = Platform.environment['APPDATA']?.trim() ?? '';
    if (appData.isNotEmpty) {
      final plugin = path.join(
        appData,
        'com.example',
        'yuanying',
        'plugins',
        'qjs-win',
        'bin',
        'quickjs_bridge.dll',
      );
      if (File(plugin).existsSync()) return plugin;
    }
    final localAppData = Platform.environment['LOCALAPPDATA']?.trim() ?? '';
    if (localAppData.isEmpty) return '';
    final runtimeRoot = Directory(
      path.join(localAppData, 'com.example', 'yuanying', 'qjs-runtime'),
    );
    if (!runtimeRoot.existsSync()) return '';
    for (final entity in runtimeRoot.listSync(recursive: true)) {
      if (entity is File &&
          entity.path.toLowerCase().endsWith('quickjs_bridge.dll')) {
        return entity.path;
      }
    }
    return '';
  }
}
