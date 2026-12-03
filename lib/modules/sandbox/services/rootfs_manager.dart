// lib/modules/sandbox/services/rootfs_manager.dart
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'package:yuanying/http/init.dart';
import 'package:yuanying/modules/sandbox/models/rootfs_progress.dart';
import 'package:yuanying/modules/sandbox/models/sandbox_pref.dart';
import 'package:yuanying/modules/sandbox/services/sandbox_paths.dart';

class DistroInfo {
  final String id;
  final String name;
  final String version;
  final int sizeBytes;
  final String sha256;
  final List<({String label, String url})> mirrors;

  const DistroInfo({
    required this.id,
    required this.name,
    required this.version,
    required this.sizeBytes,
    required this.sha256,
    required this.mirrors,
  });
}

const kDistros = <DistroInfo>[
  DistroInfo(
    id: 'alpine',
    name: 'Alpine',
    version: '3.22.7',
    sizeBytes: 3_500_000,
    sha256: '7e9b34ff3304381909e566e2c93de450664ccc724191261423974fc121c11623',
    mirrors: [
      (
        label: '华为云',
        url:
            'https://mirrors.huaweicloud.com/alpine/v3.22/releases/aarch64/alpine-minirootfs-3.22.7-aarch64.tar.gz',
      ),
      (
        label: '清华',
        url:
            'https://mirrors.tuna.tsinghua.edu.cn/alpine/v3.22/releases/aarch64/alpine-minirootfs-3.22.7-aarch64.tar.gz',
      ),
      (
        label: '官方',
        url:
            'https://dl-cdn.alpinelinux.org/alpine/v3.22/releases/aarch64/alpine-minirootfs-3.22.7-aarch64.tar.gz',
      ),
    ],
  ),
  DistroInfo(
    id: 'ubuntu',
    name: 'Ubuntu',
    version: '24.04.3',
    sizeBytes: 30_000_000,
    sha256: '7b2dced6dd56ad5e4a813fa25c8de307b655fdabc6ea9213175a92c48dabb048',
    mirrors: [
      (
        label: '清华',
        url:
            'https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/24.04.3/release/ubuntu-base-24.04.3-base-arm64.tar.gz',
      ),
      (
        label: '官方',
        url:
            'https://cdimage.ubuntu.com/ubuntu-base/releases/24.04.3/release/ubuntu-base-24.04.3-base-arm64.tar.gz',
      ),
    ],
  ),
];

class RootfsCancelledException implements Exception {
  @override
  String toString() => '已取消';
}

/// 软件源元信息
class SoftwareSource {
  final String id;
  final String label;
  final String icon;
  const SoftwareSource(this.id, this.label, this.icon);
}

/// 各发行版支持的软件源列表
List<SoftwareSource> softwareSourcesFor(String distroId) {
  if (distroId == 'alpine') {
    return const [
      SoftwareSource('aliyun', '阿里云', 'aliyun'),
      SoftwareSource('tuna', '清华 TUNA', 'tuna'),
      SoftwareSource('huawei', '华为云', 'huawei'),
      SoftwareSource('official', '官方 CDN', 'official'),
    ];
  } else if (distroId == 'ubuntu') {
    return const [
      SoftwareSource('tuna', '清华 TUNA', 'tuna'),
      SoftwareSource('aliyun', '阿里云', 'aliyun'),
      SoftwareSource('huawei', '华为云', 'huawei'),
      SoftwareSource('official', '官方', 'official'),
    ];
  }
  return const [];
}

String softwareSourceLabel(String distroId, String id) {
  for (final s in softwareSourcesFor(distroId)) {
    if (s.id == id) return s.label;
  }
  return id;
}

class RootfsManager {
  RootfsManager._();
  static final RootfsManager instance = RootfsManager._();
  static bool _installBusy = false;

  Future<void> install(
    DistroInfo distro, {
    required void Function(RootfsProgress) onProgress,
    CancelToken? cancelToken,
    String? mirrorLabel,
  }) async {
    if (_installBusy) {
      throw StateError('已有 rootfs 安装任务正在运行，请等待完成');
    }
    _installBusy = true;
    try {
      await _installInternal(
        distro,
        onProgress: onProgress,
        cancelToken: cancelToken,
        mirrorLabel: mirrorLabel,
      );
    } finally {
      _installBusy = false;
    }
  }

  Future<void> _installInternal(
    DistroInfo distro, {
    required void Function(RootfsProgress) onProgress,
    CancelToken? cancelToken,
    String? mirrorLabel,
  }) async {
    final token = cancelToken ?? CancelToken();

    void emit(RootfsStage stage, {int r = 0, int t = 0, String? detail}) {
      onProgress(
        RootfsProgress(
          stage: stage,
          received: r,
          total: t,
          detail: detail,
        ),
      );
    }

    emit(RootfsStage.checking);
    final cache = await SandboxPaths.cache();
    final tgz = File(p.join(cache.path, '${distro.id}.tar.gz'));

    final cachedOk =
        tgz.existsSync() &&
        await tgz.length() >= (distro.sizeBytes * 0.8).round() &&
        await _sha256OfFile(tgz) == distro.sha256;

    if (!cachedOk) {
      if (tgz.existsSync()) {
        try {
          await tgz.delete();
        } catch (_) {}
      }

      List<({String label, String url})> targets;
      if (mirrorLabel == null || mirrorLabel.isEmpty) {
        targets = distro.mirrors;
      } else {
        final matched = distro.mirrors
            .where((m) => m.label == mirrorLabel)
            .toList();
        if (matched.isEmpty) {
          throw Exception('镜像「$mirrorLabel」不存在');
        }
        targets = matched;
      }

      DioException? lastDioError;
      Exception? lastError;
      bool downloaded = false;

      for (int i = 0; i < targets.length; i++) {
        final mirror = targets[i];
        final tag = (mirrorLabel == null && i > 0)
            ? '（切换镜像 ${mirror.label}）'
            : '';
        emit(RootfsStage.downloading, detail: '从 ${mirror.label} 下载$tag');

        try {
          await _download(
            mirror.url,
            tgz,
            token,
            (received, total) {
              final effectiveTotal = total > 0 ? total : distro.sizeBytes;
              emit(
                RootfsStage.downloading,
                r: received,
                t: effectiveTotal,
                detail: '从 ${mirror.label} 下载',
              );
            },
          );
          if (await _sha256OfFile(tgz) != distro.sha256) {
            try {
              await tgz.delete();
            } catch (_) {}
            throw Exception('镜像校验失败（SHA-256 不符）');
          }
          downloaded = true;
          break;
        } on RootfsCancelledException {
          try {
            await tgz.delete();
          } catch (_) {}
          rethrow;
        } on DioException catch (e) {
          if (CancelToken.isCancel(e)) {
            try {
              await tgz.delete();
            } catch (_) {}
            throw RootfsCancelledException();
          }
          lastDioError = e;
          debugPrint('[RootfsManager] mirror ${mirror.label} failed: $e');
        } catch (e) {
          lastDioError = null;
          lastError = e is Exception ? e : Exception(e.toString());
          debugPrint('[RootfsManager] mirror ${mirror.label} failed: $e');
        }
      }

      if (!downloaded) {
        final msg = mirrorLabel != null
            ? '镜像「$mirrorLabel」下载失败，请尝试其它源'
            : '所有镜像均下载失败，请检查网络';
        throw lastDioError ?? lastError ?? Exception(msg);
      }
    }

    if (token.isCancelled) throw RootfsCancelledException();
    emit(RootfsStage.extracting);
    await Future.delayed(const Duration(milliseconds: 80));

    final rootfsDir = await SandboxPaths.rootfs(distro.id);
    final marker = await SandboxPaths.installedMarker(distro.id);
    final staging = await SandboxPaths.staging(distro.id);
    final previous = Directory('${rootfsDir.path}.previous');
    if (staging.existsSync()) {
      await staging.delete(recursive: true);
    }
    await staging.create(recursive: true);
    var switched = false;
    try {
      try {
        await _extractTarGz(tgz, staging);
      } catch (e) {
        try {
          await tgz.delete();
        } catch (_) {}
        throw Exception('解压失败：$e');
      }
      if (token.isCancelled) throw RootfsCancelledException();

      final shellFile = File(p.join(staging.path, 'bin', 'sh'));
      final shellLink = Link(p.join(staging.path, 'bin', 'sh'));
      if (!shellFile.existsSync() && !shellLink.existsSync()) {
        throw Exception('镜像内容异常：缺少 /bin/sh');
      }

      emit(RootfsStage.fixingPerms);
      await _fixPermissions(staging);

      emit(RootfsStage.configuring);
      await _setupNetwork(distro, staging);
      if (token.isCancelled) throw RootfsCancelledException();

      if (previous.existsSync()) {
        final currentEntries = rootfsDir.existsSync()
            ? await rootfsDir.list().toList()
            : const <FileSystemEntity>[];
        if (currentEntries.isEmpty) {
          if (rootfsDir.existsSync()) {
            await rootfsDir.delete(recursive: true);
          }
          await previous.rename(rootfsDir.path);
        } else {
          await previous.delete(recursive: true);
        }
      }
      if (rootfsDir.existsSync()) {
        await rootfsDir.rename(previous.path);
      }
      try {
        await staging.rename(rootfsDir.path);
        switched = true;
      } catch (e) {
        if (!rootfsDir.existsSync() && previous.existsSync()) {
          await previous.rename(rootfsDir.path);
        }
        throw Exception('切换 rootfs 失败：$e');
      }

      await marker.writeAsString(
        jsonEncode({
          'id': distro.id,
          'name': distro.name,
          'version': distro.version,
          'sha256': distro.sha256,
          'installedAt': DateTime.now().toIso8601String(),
        }),
      );
      if (previous.existsSync()) {
        await previous.delete(recursive: true);
      }
    } catch (e) {
      if (!switched && !rootfsDir.existsSync() && previous.existsSync()) {
        await previous.rename(rootfsDir.path);
      }
      rethrow;
    } finally {
      if (staging.existsSync()) {
        try {
          await staging.delete(recursive: true);
        } catch (_) {}
      }
    }

    try {
      await tgz.delete();
    } catch (_) {}

    emit(RootfsStage.done);
  }

  Future<void> applySoftwareSource(String distroId, String sourceId) async {
    final distro = kDistros.firstWhere(
      (d) => d.id == distroId,
      orElse: () => throw Exception('未知发行版：$distroId'),
    );
    final rootfs = await SandboxPaths.rootfs(distroId);
    final marker = await SandboxPaths.installedMarker(distroId);
    if (!marker.existsSync()) {
      throw Exception('rootfs 未安装');
    }

    switch (distroId) {
      case 'alpine':
        await _applyAlpineSoftwareSource(distro, rootfs, sourceId);
        break;
      case 'ubuntu':
        await _applyUbuntuSoftwareSource(rootfs, sourceId);
        break;
      default:
        throw Exception('$distroId 不支持切换软件源');
    }

    await SandboxPref.setSoftwareMirror(sourceId);
  }

  Future<void> uninstall(String distroId) async {
    final rootfs = await SandboxPaths.rootfs(distroId);
    if (rootfs.existsSync()) {
      try {
        await _chmodRecursive(rootfs.path, '755');
      } catch (_) {}
      await rootfs.delete(recursive: true);
    }
    final marker = await SandboxPaths.installedMarker(distroId);
    if (marker.existsSync()) await marker.delete();
  }

  Future<bool> isInstalled(String distroId) async {
    final marker = await SandboxPaths.installedMarker(distroId);
    if (!marker.existsSync()) return false;
    final rootfs = await SandboxPaths.rootfs(distroId);
    return FileSystemEntity.typeSync(
          p.join(rootfs.path, 'bin', 'sh'),
          followLinks: false,
        ) !=
        FileSystemEntityType.notFound;
  }

  Future<Map<String, dynamic>?> readMarker(String distroId) async {
    final f = await SandboxPaths.installedMarker(distroId);
    if (!f.existsSync()) return null;
    try {
      return jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<String?> currentInstalledDistro() async {
    String? latestId;
    DateTime? latestTime;
    for (final d in kDistros) {
      if (!await isInstalled(d.id)) continue;
      final marker = await SandboxPaths.installedMarker(d.id);
      try {
        final json = jsonDecode(await marker.readAsString()) as Map;
        final installedAt = json['installedAt']?.toString();
        final t = installedAt != null
            ? (DateTime.tryParse(installedAt) ??
                  DateTime.fromMillisecondsSinceEpoch(0))
            : DateTime.fromMillisecondsSinceEpoch(0);
        if (latestTime == null || t.isAfter(latestTime)) {
          latestTime = t;
          latestId = d.id;
        }
      } catch (_) {}
    }
    return latestId;
  }

  Future<void> _download(
    String url,
    File target,
    CancelToken cancelToken,
    void Function(int received, int total) onProgress,
  ) async {
    final dio = HttpClientFactory.dio;
    final resp = await dio.get<ResponseBody>(
      url,
      options: Options(
        responseType: ResponseType.stream,
        followRedirects: true,
        maxRedirects: 5,
        validateStatus: (s) => s != null && s < 400,
        receiveTimeout: const Duration(minutes: 5),
      ),
      cancelToken: cancelToken,
    );

    if (resp.statusCode != 200 && resp.statusCode != 206) {
      throw Exception('HTTP ${resp.statusCode}');
    }

    final contentLength =
        int.tryParse(
          resp.headers.value(Headers.contentLengthHeader) ?? '',
        ) ??
        0;

    final sink = target.openWrite();
    int received = 0;
    try {
      await for (final chunk in resp.data!.stream) {
        if (cancelToken.isCancelled) {
          throw RootfsCancelledException();
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress(received, contentLength);
      }
    } finally {
      try {
        await sink.flush();
        await sink.close();
      } catch (_) {}
    }

    if (received < 1024) {
      throw Exception('下载内容为空');
    }
  }

  Future<String> _sha256OfFile(File file) async {
    return (await sha256.bind(file.openRead()).first).toString();
  }

  Future<void> _setupNetwork(DistroInfo distro, Directory rootfs) async {
    final resolv = File(p.join(rootfs.path, 'etc/resolv.conf'));
    await resolv.parent.create(recursive: true);
    if (resolv.existsSync()) {
      try {
        await resolv.delete();
      } catch (_) {}
    }
    await resolv.writeAsString(
      'nameserver 223.5.5.5\n'
      'nameserver 119.29.29.29\n',
    );

    // Android 的非 root 进程创建网络 socket 需要 inet GID 3003。
    // PRoot 不会自动补齐，部分语言运行时和网络工具会因此失败。
    final group = File(p.join(rootfs.path, 'etc/group'));
    if (group.existsSync()) {
      final text = await group.readAsString();
      if (!text.contains('x:3003:')) {
        final separator = text.isEmpty || text.endsWith('\n') ? '' : '\n';
        await group.writeAsString(
          '$text${separator}android_inet:x:3003:\n',
        );
      }
    }

    String sourceId = SandboxPref.softwareMirror;
    if (sourceId.isEmpty) {
      sourceId = SandboxPref.defaultSoftwareMirrorFor(distro.id);
    }

    switch (distro.id) {
      case 'alpine':
        await _applyAlpineSoftwareSource(distro, rootfs, sourceId);
        break;
      case 'ubuntu':
        await _applyUbuntuSoftwareSource(rootfs, sourceId);
        break;
      default:
        break;
    }

    final hosts = File(p.join(rootfs.path, 'etc/hosts'));
    if (!hosts.existsSync()) {
      await hosts.parent.create(recursive: true);
      await hosts.writeAsString(
        '127.0.0.1   localhost localhost.localdomain\n'
        '::1         localhost localhost.localdomain\n',
      );
    }
  }

  String? _alpineMirrorBase(String sourceId, String minor) {
    switch (sourceId) {
      case 'aliyun':
        return 'https://mirrors.aliyun.com/alpine/v$minor';
      case 'tuna':
        return 'https://mirrors.tuna.tsinghua.edu.cn/alpine/v$minor';
      case 'huawei':
        return 'https://mirrors.huaweicloud.com/alpine/v$minor';
      case 'official':
        return 'https://dl-cdn.alpinelinux.org/alpine/v$minor';
      default:
        return null;
    }
  }

  String? _ubuntuMirrorBase(String sourceId) {
    switch (sourceId) {
      case 'tuna':
        return 'https://mirrors.tuna.tsinghua.edu.cn/ubuntu-ports/';
      case 'aliyun':
        return 'https://mirrors.aliyun.com/ubuntu-ports/';
      case 'huawei':
        return 'https://mirrors.huaweicloud.com/ubuntu-ports/';
      case 'official':
        return 'http://ports.ubuntu.com/ubuntu-ports/';
      default:
        return null;
    }
  }

  Future<void> _applyAlpineSoftwareSource(
    DistroInfo distro,
    Directory rootfs,
    String sourceId,
  ) async {
    final minor = _majorMinorVersion(distro.version);
    final baseUrl = _alpineMirrorBase(sourceId, minor);
    if (baseUrl == null) {
      throw Exception('不支持的 Alpine 软件源：$sourceId');
    }
    final apkRepos = File(p.join(rootfs.path, 'etc/apk/repositories'));
    if (!apkRepos.parent.existsSync()) {
      throw Exception('rootfs 目录结构异常（etc/apk 不存在）');
    }
    await apkRepos.writeAsString(
      '$baseUrl/main\n'
      '$baseUrl/community\n',
    );
  }

  Future<void> _applyUbuntuSoftwareSource(
    Directory rootfs,
    String sourceId,
  ) async {
    final baseUrl = _ubuntuMirrorBase(sourceId);
    if (baseUrl == null) {
      throw Exception('不支持的 Ubuntu 软件源：$sourceId');
    }
    const codename = 'noble';

    final keyring = File(
      p.join(
        rootfs.path,
        'usr/share/keyrings/ubuntu-archive-keyring.gpg',
      ),
    );
    final hasKeyring = keyring.existsSync();

    final sourcesDeb822 = File(
      p.join(
        rootfs.path,
        'etc/apt/sources.list.d/ubuntu.sources',
      ),
    );
    await sourcesDeb822.parent.create(recursive: true);
    if (hasKeyring) {
      await sourcesDeb822.writeAsString('''
Types: deb
URIs: $baseUrl
Suites: $codename $codename-updates $codename-backports $codename-security
Components: main restricted universe multiverse
Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg
''');
    } else {
      await sourcesDeb822.writeAsString('''
Types: deb
URIs: $baseUrl
Suites: $codename $codename-updates $codename-backports $codename-security
Components: main restricted universe multiverse
Trusted: yes
''');
    }

    final sourcesList = File(p.join(rootfs.path, 'etc/apt/sources.list'));
    if (sourcesList.existsSync()) {
      await sourcesList.writeAsString(
        '# 已迁移到 /etc/apt/sources.list.d/ubuntu.sources\n',
      );
    }
  }

  String _majorMinorVersion(String version) {
    final parts = version.split('.');
    if (parts.length >= 2) return '${parts[0]}.${parts[1]}';
    return version;
  }

  Future<void> _extractTarGz(File tgz, Directory target) async {
    final bytes = await tgz.readAsBytes();
    final gz = const GZipDecoder().decodeBytes(bytes);
    final archive = TarDecoder().decodeBytes(gz);

    final normalizedTarget = p.normalize(target.path);
    final pendingHardLinks = <({String source, String destination})>[];

    for (final f in archive) {
      final outPath = p.normalize(p.join(target.path, f.name));

      if (outPath != normalizedTarget &&
          !p.isWithin(normalizedTarget, outPath)) {
        debugPrint('[RootfsManager] skip unsafe entry: ${f.name}');
        continue;
      }

      if (f.isHardLink && f.symbolicLink != null) {
        final source = p.normalize(
          p.join(p.dirname(outPath), f.symbolicLink!),
        );
        if (source != normalizedTarget &&
            !p.isWithin(normalizedTarget, source)) {
          debugPrint('[RootfsManager] skip unsafe hard link: ${f.name}');
          continue;
        }
        pendingHardLinks.add((source: source, destination: outPath));
        continue;
      }

      if (f.isSymbolicLink) {
        // archive >= 4.x stores the link target in symbolicLink. Reading
        // content here yields an empty byte array, which made every Alpine
        // BusyBox applet symlink fail to be created.
        final linkTarget = f.symbolicLink;
        if (linkTarget == null || linkTarget.isEmpty) {
          debugPrint('[RootfsManager] skip empty link target: ${f.name}');
          continue;
        }
        try {
          final link = Link(outPath);
          await link.parent.create(recursive: true);
          if (link.existsSync()) await link.delete();
          await link.create(linkTarget, recursive: true);
        } catch (e) {
          debugPrint('[RootfsManager] symlink ${f.name} failed: $e');
        }
        continue;
      }

      if (f.isFile) {
        final out = File(outPath);
        await out.parent.create(recursive: true);
        await out.writeAsBytes(f.content as List<int>);
        final mode = f.mode;
        if ((mode & 0x49) != 0) {
          try {
            await Process.run('chmod', ['755', outPath]);
          } catch (e) {
            debugPrint('[RootfsManager] chmod $outPath failed: $e');
          }
        }
        continue;
      }

      await Directory(outPath).create(recursive: true);
    }

    for (final link in pendingHardLinks) {
      final source = File(link.source);
      if (!source.existsSync()) {
        debugPrint(
          '[RootfsManager] hard link target missing: ${link.source}',
        );
        continue;
      }
      final destination = File(link.destination);
      await destination.parent.create(recursive: true);
      await source.copy(destination.path);
    }
  }

  Future<void> _fixPermissions(Directory rootfs) async {
    const criticalDirs = [
      'bin',
      'sbin',
      'usr',
      'usr/bin',
      'usr/sbin',
      'usr/lib',
      'usr/local',
      'usr/local/bin',
      'usr/share',
      'etc',
      'var',
      'var/lib',
      'var/cache',
      'tmp',
      'root',
      'lib',
      'lib64',
      'dev',
      'proc',
      'sys',
      'run',
    ];
    for (final rel in criticalDirs) {
      final d = Directory(p.join(rootfs.path, rel));
      if (d.existsSync()) {
        try {
          await Process.run('chmod', ['755', d.path]);
        } catch (_) {}
      }
    }

    const criticalFiles = [
      'bin/sh',
      'bin/busybox',
      'bin/ash',
      'sbin/apk',
      'usr/bin/env',
      'usr/bin/apt',
      'usr/bin/apt-get',
      'usr/bin/dpkg',
      'bin/dash',
      'usr/bin/perl',
    ];
    for (final rel in criticalFiles) {
      final f = File(p.join(rootfs.path, rel));
      if (f.existsSync()) {
        try {
          await Process.run('chmod', ['755', f.path]);
        } catch (_) {}
      }
    }

    final tmp = Directory(p.join(rootfs.path, 'tmp'));
    if (tmp.existsSync()) {
      try {
        await Process.run('chmod', ['1777', tmp.path]);
      } catch (_) {}
    }
  }

  Future<void> _chmodRecursive(String path, String perm) async {
    try {
      await Process.run('chmod', ['-R', perm, path]);
    } catch (_) {}
  }
}
