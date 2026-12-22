import 'package:yuanying/modules/hiker/models/hiker_page_rule.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';

enum HikerExecutionType {
  home,
  search,
  preHome,
  detail,
  lastChapter,
  eval,
  string,
  preEngine,
}

class HikerExecutionContext {
  const HikerExecutionContext({
    required this.rule,
    required this.type,
    this.page,
    this.url = '',
    this.pageNumber = 1,
    this.keyword = '',
    this.className = '',
    this.classUrl = '',
    this.areaName = '',
    this.areaUrl = '',
    this.yearName = '',
    this.yearUrl = '',
    this.sortName = '',
    this.sortUrl = '',
    this.params = const {},
    this.input = '',
    this.callbackKey = '',
    this.fromHistory = false,
    this.currentItems = const [],
    this.scriptOverride,
    this.includePreRule = false,
  });

  final HikerRule rule;
  final HikerPageRule? page;
  final HikerExecutionType type;
  final String url;
  final int pageNumber;
  final String keyword;
  final String className;
  final String classUrl;
  final String areaName;
  final String areaUrl;
  final String yearName;
  final String yearUrl;
  final String sortName;
  final String sortUrl;
  final Map<String, dynamic> params;
  final String input;
  final String callbackKey;
  final bool fromHistory;
  final List<Map<String, dynamic>> currentItems;
  final String? scriptOverride;
  final bool includePreRule;

  HikerExecutionContext copyWith({
    HikerExecutionType? type,
    String? url,
    Map<String, dynamic>? params,
    String? input,
    String? callbackKey,
    List<Map<String, dynamic>>? currentItems,
    String? scriptOverride,
    bool? includePreRule,
  }) {
    return HikerExecutionContext(
      rule: rule,
      type: type ?? this.type,
      page: page,
      url: url ?? this.url,
      pageNumber: pageNumber,
      keyword: keyword,
      className: className,
      classUrl: classUrl,
      areaName: areaName,
      areaUrl: areaUrl,
      yearName: yearName,
      yearUrl: yearUrl,
      sortName: sortName,
      sortUrl: sortUrl,
      params: params ?? this.params,
      input: input ?? this.input,
      callbackKey: callbackKey ?? this.callbackKey,
      fromHistory: fromHistory,
      currentItems: currentItems ?? this.currentItems,
      scriptOverride: scriptOverride ?? this.scriptOverride,
      includePreRule: includePreRule ?? this.includePreRule,
    );
  }

  String get typeName {
    switch (type) {
      case HikerExecutionType.preHome:
        return 'preHome';
      case HikerExecutionType.lastChapter:
        return 'lastChapter';
      case HikerExecutionType.preEngine:
        return 'preEngine';
      case HikerExecutionType.detail:
        // 883 的普通详情规则会复制到临时 ArticleListRule.find_rule，
        // 仍由 parseHome() 执行；脚本看到的 MY_TYPE 是 home，不是 detail。
        return 'home';
      default:
        return type.name;
    }
  }
}
