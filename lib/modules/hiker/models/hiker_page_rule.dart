class HikerPageRule {
  const HikerPageRule({
    required this.name,
    required this.path,
    required this.rule,
    required this.colType,
    required this.params,
    required this.raw,
  });

  final String name;
  final String path;
  final String rule;
  final String colType;
  final Map<String, String> params;
  final Map<String, dynamic> raw;

  static HikerPageRule? tryParse(Object? value) {
    if (value is! Map) return null;
    final raw = value.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    final path = _string(raw['path']).trim();
    if (path.isEmpty) return null;
    return HikerPageRule(
      name: _string(raw['name']),
      path: path,
      rule: _string(raw['rule']),
      colType: _string(raw['col_type']),
      params: _stringMap(raw['params']),
      raw: raw,
    );
  }

  static List<HikerPageRule> parseMany(Object? value) {
    if (value is! List) return const [];
    return [
      for (final entry in value) ?tryParse(entry),
    ];
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      ...raw,
      'name': name,
      'path': path,
      'rule': rule,
      'col_type': colType,
      if (params.isNotEmpty) 'params': params,
    };
  }

  static String _string(Object? value) => value?.toString() ?? '';

  static Map<String, String> _stringMap(Object? value) {
    if (value is! Map) return const {};
    return value.map(
      (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
    );
  }
}
