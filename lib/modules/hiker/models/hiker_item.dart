class HikerItemExtra {
  const HikerItemExtra(this.raw);

  final Map<String, dynamic> raw;

  String get id => _string(raw['id']);
  bool get lineVisible => raw['lineVisible'] != false;
  bool get gradient => raw['gradient'] == true;
  String get backgroundColor => _string(raw['backgroundColor']);
  int get textSize => _int(raw['textSize']);
  int get lineSpacing => _int(raw['lineSpacing']);
  String get ua => _string(raw['ua']);
  bool get autoPlay => raw['autoPlay'] == true;
  bool get floatVideo => raw['floatVideo'] == true;
  List<dynamic> get blockRules {
    final value = raw['blockRules'];
    return value is List ? value : const [];
  }

  List<Map<String, dynamic>> get longClick {
    final value = raw['longClick'];
    if (value is! List) return const [];
    return [
      for (final entry in value)
        if (entry is Map)
          entry.map((key, value) => MapEntry(key.toString(), value)),
    ];
  }

  static String _string(Object? value) => value?.toString() ?? '';

  static int _int(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class HikerItem {
  const HikerItem({required this.raw});

  final Map<String, dynamic> raw;

  static HikerItem? tryParse(Object? value) {
    if (value is! Map) return null;
    return HikerItem(
      raw: value.map(
        (key, value) => MapEntry(key.toString(), value),
      ),
    );
  }

  static List<HikerItem> parseMany(Object? value) {
    if (value is! List) return const [];
    return [
      for (final entry in value) ?tryParse(entry),
    ];
  }

  String get title => _string(raw['title']);
  String get desc => _string(raw['desc']);
  String get content => _string(raw['content']);
  String get url => _string(raw['url']);
  String get pic => _firstNonEmpty([raw['pic_url'], raw['pic'], raw['img']]);
  String get colType {
    final configured = _string(raw['col_type']).trim();
    if (pic == '*') return 'text_1';
    return configured.isEmpty ? 'movie_3' : configured;
  }

  HikerItemExtra get extra {
    final value = raw['extra'];
    return HikerItemExtra(
      value is Map
          ? value.map((key, value) => MapEntry(key.toString(), value))
          : const {},
    );
  }

  HikerItem copyWith(Map<String, dynamic> changes) {
    return HikerItem(
      raw: <String, dynamic>{...raw, ...changes},
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{...raw};

  static String _firstNonEmpty(List<Object?> values) {
    for (final value in values) {
      final text = _string(value);
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  static String _string(Object? value) => value?.toString() ?? '';
}
