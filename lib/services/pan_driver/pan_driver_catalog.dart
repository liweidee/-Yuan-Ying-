import 'package:yuanying/services/pan_driver/pan_driver_client.dart';

class PanDriverCapability {
  const PanDriverCapability({
    required this.id,
    required this.label,
    required this.version,
    required this.loginModes,
    required this.supportsShare,
    required this.shareRequiresAccount,
    required this.downloadRequiresAccount,
    this.webLogin,
  });

  final String id;
  final String label;
  final String version;
  final List<String> loginModes;
  final bool supportsShare;
  final bool shareRequiresAccount;
  final bool downloadRequiresAccount;
  final Map<String, dynamic>? webLogin;

  factory PanDriverCapability.fromJson(Map<String, dynamic> json) {
    final rawModes = json['loginModes'];
    final rawWeb = json['webLogin'];
    return PanDriverCapability(
      id: json['id']?.toString() ?? '',
      label: json['label']?.toString() ?? '',
      version: json['version']?.toString() ?? '',
      loginModes: rawModes is List
          ? rawModes
                .map((e) => e.toString())
                .where((e) => e.isNotEmpty)
                .toList()
          : const [],
      supportsShare: json['supportsShare'] == true,
      shareRequiresAccount: json['shareRequiresAccount'] == true,
      downloadRequiresAccount: json['downloadRequiresAccount'] == true,
      webLogin: rawWeb is Map ? Map<String, dynamic>.from(rawWeb) : null,
    );
  }
}

class PanDriverCatalog {
  PanDriverCatalog({
    PanDriverClient? client,
    this.ttl = const Duration(seconds: 15),
  }) : client = client ?? PanDriverClient.instance;

  final PanDriverClient client;
  final Duration ttl;
  List<PanDriverCapability>? _cached;
  DateTime? _cachedAt;
  Future<List<PanDriverCapability>>? _loading;

  Future<List<PanDriverCapability>> load({bool force = false}) async {
    final cached = _cached;
    final cachedAt = _cachedAt;
    if (!force &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < ttl) {
      return cached;
    }
    final active = _loading;
    if (active != null) return active;

    final loading = () async {
      final raw = await client.drives();
      final entries = raw
          .map(PanDriverCapability.fromJson)
          .where((entry) => entry.id.isNotEmpty)
          .toList();
      _cached = List.unmodifiable(entries);
      _cachedAt = DateTime.now();
      return _cached!;
    }();
    _loading = loading;
    try {
      return await loading;
    } finally {
      if (identical(_loading, loading)) _loading = null;
    }
  }

  Future<PanDriverCapability?> find(String provider) async {
    for (final entry in await load()) {
      if (entry.id == provider) return entry;
    }
    return null;
  }

  void invalidate() {
    _cached = null;
    _cachedAt = null;
    _loading = null;
  }
}
