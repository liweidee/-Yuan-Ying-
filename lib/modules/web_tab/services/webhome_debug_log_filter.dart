class WebHomeDebugLogSelection {
  const WebHomeDebugLogSelection({
    required this.siteLogs,
    required this.globalLogs,
  });

  final List<Map<String, dynamic>> siteLogs;
  final List<Map<String, dynamic>> globalLogs;
}

WebHomeDebugLogSelection filterWebHomeDebugLogs(
  Iterable<Map<String, dynamic>> logs, {
  required String siteKey,
  int siteLimit = 20,
  int globalLimit = 8,
}) {
  final normalizedSiteKey = siteKey.trim();
  final newestFirst = logs.toList(growable: false).reversed.toList();

  return WebHomeDebugLogSelection(
    siteLogs: newestFirst
        .where((log) => log['siteKey']?.toString() == normalizedSiteKey)
        .take(siteLimit)
        .toList(growable: false),
    globalLogs: newestFirst
        .where((log) => (log['siteKey']?.toString() ?? '').isEmpty)
        .take(globalLimit)
        .toList(growable: false),
  );
}
