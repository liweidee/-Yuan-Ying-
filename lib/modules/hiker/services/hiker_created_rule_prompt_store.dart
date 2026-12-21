import 'package:get/get.dart';
import 'package:yuanying/modules/hiker/models/hiker_rule.dart';

enum HikerResultBarKind { created, imported, updated }

class HikerResultBarNotice {
  const HikerResultBarNotice._({required this.kind, this.rule});

  const HikerResultBarNotice.created(HikerRule rule)
    : this._(kind: HikerResultBarKind.created, rule: rule);

  const HikerResultBarNotice.imported(HikerRule rule)
    : this._(kind: HikerResultBarKind.imported, rule: rule);

  const HikerResultBarNotice.updated(HikerRule rule)
    : this._(kind: HikerResultBarKind.updated, rule: rule);

  final HikerResultBarKind kind;
  final HikerRule? rule;

  String get message {
    final title = rule?.displayTitle.trim() ?? '';
    return switch (kind) {
      HikerResultBarKind.created => '已新增“$title”',
      HikerResultBarKind.imported => '已导入“$title”',
      HikerResultBarKind.updated => '已更新“$title”',
    };
  }

  String get subtitle =>
      kind == HikerResultBarKind.updated ? '已保存最新规则内容' : '已加入小程序列表';
}

/// 单条规则保存完成后，等待工作台展示的一次性底部打开条。
///
/// 883 只对带规则名的单条保存事件显示打开提示；批量导入只刷新列表。
/// 工作台展示前还会比较当前选中的 Tab，当前就在目标规则时不显示。
class HikerCreatedRulePromptStore extends GetxController {
  final Rxn<HikerResultBarNotice> pending = Rxn<HikerResultBarNotice>();

  bool get hasPending => pending.value != null;

  void publishCreated(HikerRule rule) {
    pending.value = HikerResultBarNotice.created(rule);
  }

  void publishImported(HikerRule rule) {
    pending.value = HikerResultBarNotice.imported(rule);
  }

  void publishUpdated(HikerRule rule) {
    pending.value = HikerResultBarNotice.updated(rule);
  }

  void reportSaved(
    HikerRule rule, {
    required bool created,
    bool imported = false,
  }) {
    if (created) {
      if (imported) {
        publishImported(rule);
      } else {
        publishCreated(rule);
      }
      return;
    }
    publishUpdated(rule);
  }

  HikerResultBarNotice? takePending() {
    final notice = pending.value;
    if (notice != null) pending.value = null;
    return notice;
  }

  void clear() {
    pending.value = null;
  }
}
