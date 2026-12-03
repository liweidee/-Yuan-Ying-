import 'dart:convert';

import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';
import 'package:yuanying/modules/manual_source/services/manual_source_control_service.dart';
import 'package:yuanying/t4/services/qjs_catvod_service.dart';
import 'package:yuanying/t4/services/qjs_drpy2_service.dart';
import 'package:yuanying/t4/services/qjs_drpy3_service.dart';

/// DR2/DR3 源开发试跑。
///
/// 每次试跑创建独立的 QJS 服务实例，不触碰 SourceManager 当前正在使用的
/// 爬虫实例。支持运行已扫描的本地源，也支持直接试跑尚未写入文件的源代码。
abstract final class SourceRunService {
  static const int maxDraftChars = 2 * 1024 * 1024;
  static const int maxResultChars = 8192;

  static const List<String> dr3Methods = <String>[
    'home',
    'homeVod',
    'category',
    'search',
    'detail',
    'play',
    'action',
  ];

  static const List<String> dr2Methods = <String>[
    'home',
    'homeVod',
    'category',
    'search',
    'detail',
    'play',
  ];

  static const List<String> catMethods = <String>[
    'home',
    'homeVod',
    'category',
    'search',
    'detail',
    'play',
  ];

  static List<String> methodsFor(ManualSourceType type) {
    if (type == ManualSourceType.dr3) return dr3Methods;
    if (type == ManualSourceType.dr2) return dr2Methods;
    if (type == ManualSourceType.js) return catMethods;
    throw ArgumentError('只有 DR2/DR3/CAT(JS) 源支持运行试跑');
  }

  static List<dynamic> resolveArgs(
    ManualSourceType type,
    String method,
    Object? rawArgs,
  ) {
    final normalizedMethod = _normalizeMethod(type, method);
    if (rawArgs == null || (rawArgs is String && rawArgs.trim().isEmpty)) {
      return _defaultArgs(type, normalizedMethod);
    }

    dynamic decoded = rawArgs;
    if (rawArgs is String) {
      try {
        decoded = jsonDecode(rawArgs);
      } catch (e) {
        throw ArgumentError('args 必须是 JSON 数组：$e');
      }
    }
    if (decoded is! List) {
      throw ArgumentError('args 必须是数组');
    }
    return List<dynamic>.from(decoded);
  }

  static Future<Map<String, dynamic>> run({
    required ManualSourceType type,
    required String method,
    String? sourceId,
    String? content,
    Object? args,
    Object? initExt,
  }) async {
    final supportedMethods = methodsFor(type);
    final normalizedMethod = _normalizeMethod(type, method);
    final callArgs = resolveArgs(type, normalizedMethod, args);
    final hasSourceId = sourceId?.trim().isNotEmpty == true;
    final hasDraft = content?.trim().isNotEmpty == true;
    if (hasSourceId == hasDraft) {
      throw ArgumentError('sourceId 与 content 必须二选一');
    }
    if (hasDraft && content!.length > maxDraftChars) {
      throw ArgumentError('源代码过大，上限 $maxDraftChars 字符');
    }

    String sourceCode;
    Map<String, dynamic>? sourceInfo;
    if (hasSourceId) {
      final loaded = await ManualSourceControlService.read(
        sourceId!,
        maxBytes: maxDraftChars,
      );
      final rawSource = loaded['source'];
      if (rawSource is! Map) {
        throw StateError('无法读取源信息');
      }
      sourceInfo = Map<String, dynamic>.from(rawSource);
      final actualType = sourceInfo['type']?.toString();
      if (actualType != type.name) {
        throw StateError(
          '源类型不匹配：${type.name}_run 只能试跑 $type 源，当前为 $actualType',
        );
      }
      sourceCode = sourceInfo['path']?.toString() ?? '';
      if (sourceCode.isEmpty) throw StateError('源文件路径为空');
    } else {
      sourceCode = content!;
    }

    final stopwatch = Stopwatch()..start();
    dynamic result;
    if (type == ManualSourceType.dr3) {
      result = await _runDr3(
        sourceCode,
        normalizedMethod,
        callArgs,
      );
    } else if (type == ManualSourceType.dr2) {
      result = await _runDr2(
        sourceCode,
        normalizedMethod,
        callArgs,
      );
    } else {
      result = await _runCat(
        sourceCode,
        normalizedMethod,
        callArgs,
        initExt,
      );
    }
    stopwatch.stop();

    final failure = _failureText(result);
    if (failure != null) {
      throw StateError('${type.name} $normalizedMethod 运行失败：$failure');
    }

    var encoded = _encodeResult(result);
    final totalLength = encoded.length;
    final truncated = totalLength > maxResultChars;
    if (truncated) {
      encoded =
          '${encoded.substring(0, maxResultChars)}'
          '…（截断，总长 $totalLength 字符）';
    }

    return <String, dynamic>{
      'ok': true,
      'engine': type.name,
      'method': normalizedMethod,
      'sourceId': sourceInfo?['id'],
      'sourceName': sourceInfo?['name'],
      'draft': !hasSourceId,
      'durationMs': stopwatch.elapsedMilliseconds,
      'truncated': truncated,
      'result': encoded,
      'supportedMethods': supportedMethods,
    };
  }

  static Future<dynamic> _runDr3(
    String source,
    String method,
    List<dynamic> args,
  ) async {
    final service = QjsDrpy3Service();
    try {
      await service
          .loadSource(
            source,
            'agent_dr3_run',
            ext: source,
          )
          .timeout(const Duration(seconds: 60));
      return await service
          .callSource(method, args)
          .timeout(const Duration(seconds: 110));
    } finally {
      service.dispose();
    }
  }

  static Future<dynamic> _runDr2(
    String source,
    String method,
    List<dynamic> args,
  ) async {
    final service = QjsDrpy2Service();
    try {
      await service
          .loadSource(
            source,
            'agent_dr2_run',
            ext: source,
          )
          .timeout(const Duration(seconds: 60));
      return await service
          .callSource(method, args)
          .timeout(const Duration(seconds: 110));
    } finally {
      service.dispose();
    }
  }

  static Future<dynamic> _runCat(
    String source,
    String method,
    List<dynamic> args,
    Object? initExt,
  ) async {
    final service = QjsCatVodService();
    try {
      await service
          .switchSite(
            source,
            'agent_cat_run',
            ext: initExt,
          )
          .timeout(const Duration(seconds: 60));
      return await service
          .call(method, args)
          .timeout(const Duration(seconds: 110));
    } finally {
      await service.close();
    }
  }

  static String _normalizeMethod(ManualSourceType type, String method) {
    final normalized = method.trim().isEmpty ? 'home' : method.trim();
    final supported = methodsFor(type);
    if (!supported.contains(normalized)) {
      throw ArgumentError(
        '${type.name} 不支持 method=$normalized，可用：${supported.join("/")}',
      );
    }
    return normalized;
  }

  static List<dynamic> _defaultArgs(
    ManualSourceType type,
    String method,
  ) {
    if (type == ManualSourceType.js) {
      return switch (method) {
        'home' => <dynamic>[1],
        'homeVod' => <dynamic>[],
        'category' => <dynamic>['1', 1, null, <String, dynamic>{}],
        'search' => <dynamic>['测试', 0, 1],
        'detail' => <dynamic>[''],
        'play' => <dynamic>['', '', <dynamic>[]],
        _ => throw ArgumentError('不支持的 CAT method：$method'),
      };
    }
    return switch (method) {
      'home' || 'homeVod' => <dynamic>[],
      'category' => <dynamic>['1', 1, false, <String, dynamic>{}],
      'search' => <dynamic>['测试', false, 1],
      'detail' => <dynamic>[''],
      'play' => <dynamic>['', '', <dynamic>[]],
      'action' => <dynamic>[''],
      _ => throw ArgumentError('不支持的 method：$method'),
    };
  }

  static String? _failureText(dynamic result) {
    if (result is! Map) return null;
    final runtimeError = result['__drpy3_error'];
    if (runtimeError != null) {
      if (runtimeError is Map && runtimeError['error'] != null) {
        return runtimeError['error'].toString();
      }
      return runtimeError.toString();
    }
    if (result['success'] == false) {
      return result['error']?.toString() ?? '运行结果返回 success=false';
    }
    if (result['ok'] == false) {
      return result['error']?.toString() ?? '运行结果返回 ok=false';
    }
    if (result['error'] != null) {
      return result['error'].toString();
    }
    return null;
  }

  static String _encodeResult(dynamic result) {
    try {
      return jsonEncode(result);
    } catch (_) {
      return result.toString();
    }
  }
}
