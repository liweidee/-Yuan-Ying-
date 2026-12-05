# 手动源回收站

## 范围

只覆盖设置 → 手动源管理中的手动源，不改变接口配置、播放器或其他来源管理。
移动端设置中的「Python 爬虫源」入口与手动源管理共享同一回收站；
PY 页面只展示、清空和恢复 `py` 类型条目，不会误删其他手动源。

## 删除与恢复

- 手动源管理顶部工具栏提供“回收站”入口和数量角标。
- 单删、批量删以及手动源自动化删除统一执行软删除。
- 在线源保存完整 `ManualSourceMeta` 快照后从 Hive 移除。
- 本地源把源文件和元数据快照移入应用支持目录下的
  `manual_source_trash/<条目>/`，因此删除期间不会被源目录扫描重新发现。
- 本地 PY 源同时保存 `manual_source_meta` 和 `py_source_meta`，
  恢复后移动端 PY 页面的自定义名称、标题、可搜/快搜/筛选和 ext 保持不变。
- HTML 源的 `.web.json`、`.html` 和配套 `.js` 文件组作为一个条目整体移动、恢复或彻底删除。
- 恢复前检查同名 id/key 和原文件位置冲突；任一文件冲突时保持条目原位，不覆盖现有文件。
- 回收站条目默认保留 30 天，打开回收站时清理超期条目。

## 页面操作

- 恢复：元数据回写、本地文件移回原源目录，并重新扫描手动源和刷新站点列表。
- 彻底删除：永久删除回收站条目及其本地文件，需要二次确认。
- 清空回收站：永久删除全部条目及其本地文件，需要二次确认。

## 验证

- `test/modules/manual_source/manual_source_trash_service_test.dart`
- PY 类型过滤、双元数据往返和按类型清空测试位于同一测试文件。
- `flutter test --no-pub test/modules/manual_source`
- `powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode quick`
