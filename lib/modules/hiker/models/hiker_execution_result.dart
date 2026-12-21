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
    this.itemsMutated = false,
    this.refreshRequested = false,
    this.refreshFromSelector = false,
  });

  final Object? rawResult;
  final List<HikerItem> items;
  final String pageTitle;
  final String pagePic;
  final String? actionUrl;
  final String? error;
  final List<String> warnings;
  final bool resultSet;
  final bool itemsMutated;
  final bool refreshRequested;
  // refreshPage 是否由 hikerPop / showSelectOptions 的已选项回调发出。
  // 规则里的 setPreResult 本身不能说明刷新来源，普通分类刷新也会调用它。
  final bool refreshFromSelector;

  bool get success => error == null;
}
