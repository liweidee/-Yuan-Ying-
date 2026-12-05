import 'package:yuanying/modules/manual_source/models/manual_source_item.dart';

class ManualSourceTrashFile {
  final String originalPath;
  final String storedName;
  final int size;

  const ManualSourceTrashFile({
    required this.originalPath,
    required this.storedName,
    required this.size,
  });

  factory ManualSourceTrashFile.fromJson(Map<String, dynamic> json) {
    final originalPath = json['originalPath']?.toString() ?? '';
    final storedName = json['storedName']?.toString() ?? '';
    if (originalPath.isEmpty || storedName.isEmpty) {
      throw const FormatException('回收站文件记录缺少路径');
    }
    return ManualSourceTrashFile(
      originalPath: originalPath,
      storedName: storedName,
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'originalPath': originalPath,
    'storedName': storedName,
    'size': size,
  };
}

class ManualSourceTrashEntry {
  final String trashId;
  final String sourceId;
  final ManualSourceType type;
  final String name;
  final String displayName;
  final String path;
  final String? sourceKey;
  final bool online;
  final bool disabled;
  final int searchable;
  final int filterable;
  final int quickSearch;
  final String ext;
  final DateTime deletedAt;
  final ManualSourceMeta meta;
  final Map<String, dynamic>? pyMeta;
  final List<ManualSourceTrashFile> files;

  const ManualSourceTrashEntry({
    required this.trashId,
    required this.sourceId,
    required this.type,
    required this.name,
    required this.displayName,
    required this.path,
    required this.deletedAt,
    required this.meta,
    required this.files,
    this.pyMeta,
    this.sourceKey,
    this.online = false,
    this.disabled = false,
    this.searchable = 1,
    this.filterable = 1,
    this.quickSearch = 1,
    this.ext = '',
  });

  int get fileCount => files.length;

  bool get hasLocalFiles => files.isNotEmpty;

  factory ManualSourceTrashEntry.fromJson(Map<String, dynamic> json) {
    final trashId = json['trashId']?.toString() ?? '';
    final sourceId = json['sourceId']?.toString() ?? '';
    final typeName = json['type']?.toString() ?? '';
    final name = json['name']?.toString() ?? '';
    if (trashId.isEmpty || sourceId.isEmpty || name.isEmpty) {
      throw const FormatException('回收站条目缺少必要字段');
    }
    final type = ManualSourceType.values.firstWhere(
      (item) => item.name == typeName,
      orElse: () => throw FormatException('未知的手动源类型：$typeName'),
    );
    final rawMeta = json['meta'];
    final rawPyMeta = json['pyMeta'];
    final rawFiles = json['files'];
    return ManualSourceTrashEntry(
      trashId: trashId,
      sourceId: sourceId,
      type: type,
      name: name,
      displayName: json['displayName']?.toString() ?? '$name(${type.label})',
      path: json['path']?.toString() ?? '',
      sourceKey: json['sourceKey']?.toString(),
      online: json['online'] == true,
      disabled: json['disabled'] == true,
      searchable: (json['searchable'] as num?)?.toInt() ?? 1,
      filterable: (json['filterable'] as num?)?.toInt() ?? 1,
      quickSearch: (json['quickSearch'] as num?)?.toInt() ?? 1,
      ext: json['ext']?.toString() ?? '',
      deletedAt: _parseDeletedAt(json['deletedAt']),
      meta: rawMeta is Map
          ? ManualSourceMeta.fromJson(Map<String, dynamic>.from(rawMeta))
          : ManualSourceMeta(
              name: name,
              api: json['path']?.toString(),
              sourceKey: json['sourceKey']?.toString(),
              manualKind: type.name,
              online: json['online'] == true,
              disabled: json['disabled'] == true,
            ),
      pyMeta: rawPyMeta is Map ? Map<String, dynamic>.from(rawPyMeta) : null,
      files: rawFiles is List
          ? rawFiles
                .whereType<Map>()
                .map(
                  (item) => ManualSourceTrashFile.fromJson(
                    Map<String, dynamic>.from(item),
                  ),
                )
                .toList()
          : const [],
    );
  }

  Map<String, dynamic> toJson() => {
    'trashId': trashId,
    'sourceId': sourceId,
    'type': type.name,
    'name': name,
    'displayName': displayName,
    'path': path,
    if (sourceKey != null) 'sourceKey': sourceKey,
    'online': online,
    'disabled': disabled,
    'searchable': searchable,
    'filterable': filterable,
    'quickSearch': quickSearch,
    'ext': ext,
    'deletedAt': deletedAt.millisecondsSinceEpoch,
    'meta': meta.toJson(),
    if (pyMeta != null) 'pyMeta': pyMeta,
    'files': files.map((file) => file.toJson()).toList(),
  };

  static DateTime _parseDeletedAt(Object? value) {
    if (value is num) {
      return DateTime.fromMillisecondsSinceEpoch(value.toInt());
    }
    return DateTime.tryParse(value?.toString() ?? '') ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }
}
