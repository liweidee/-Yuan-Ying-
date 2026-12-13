import 'package:yuanying/modules/hiker/models/hiker_item.dart';

class HikerExecutionResult {
  const HikerExecutionResult({
    this.rawResult,
    this.items = const [],
    this.pageTitle = '',
    this.pagePic = '',
    this.actionUrl,
    this.error,
    this.warnings = const [],
    this.resultSet = false,
    this.refreshRequested = false,
  });

  final Object? rawResult;
  final List<HikerItem> items;
  final String pageTitle;
  final String pagePic;
  final String? actionUrl;
  final String? error;
  final List<String> warnings;
  final bool resultSet;
  final bool refreshRequested;

  bool get success => error == null;
}
