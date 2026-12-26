/// 通用小说阅读页的外部章节来源。
///
/// 普通书源继续走 [ISpiderService]；海阔小程序阅读页通过这个最小接口接入，
/// 不需要伪造播放地址，也不会改动现有书源的加载链路。
class NovelReaderChapterRef {
  const NovelReaderChapterRef({
    required this.id,
    required this.title,
  });

  final String id;
  final String title;
}

class NovelReaderChapterPayload {
  const NovelReaderChapterPayload({
    required this.title,
    required this.text,
  });

  final String title;
  final String text;
}

abstract interface class NovelReaderChapterSource {
  String get bookId;
  String get bookName;
  String get bookCover;
  String get sourceName;

  /// 当前已经确定的章节。实现可以在加载正文时向前/向后补充相邻章节。
  List<NovelReaderChapterRef> get chapters;

  int get initialIndex;

  Future<NovelReaderChapterPayload> loadChapter(
    NovelReaderChapterRef chapter,
  );
}
