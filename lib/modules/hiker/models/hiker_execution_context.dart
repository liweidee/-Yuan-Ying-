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

  String get typeName {
    switch (type) {
      case HikerExecutionType.preHome:
        return 'preHome';
      case HikerExecutionType.lastChapter:
        return 'lastChapter';
      case HikerExecutionType.preEngine:
        return 'preEngine';
      default:
        return type.name;
    }
  }
}
