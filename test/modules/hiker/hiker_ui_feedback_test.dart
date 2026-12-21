import 'package:flutter_test/flutter_test.dart';
import 'package:yuanying/modules/hiker/services/hiker_ui_feedback.dart';

void main() {
  setUp(resetHikerLoadingOwnerForTest);

  test('切换 Tab 只关闭旧小程序拥有的 loading', () async {
    final oldOwner = hikerRuleLoadingOwner('歌词适配');
    final currentOwner = hikerRuleLoadingOwner('青豆');
    showOwnedHikerLoading('版本检测中', owner: oldOwner);
    expect(debugHikerLoadingOwner, oldOwner);

    await dismissHikerLoadingForOwner(currentOwner);
    expect(debugHikerLoadingOwner, oldOwner);

    await dismissHikerLoadingForOwner(oldOwner);
    expect(debugHikerLoadingOwner, isNull);
  });

  test('旧异步任务完成后不会关闭新小程序正在显示的 loading', () async {
    final oldOwner = hikerRuleLoadingOwner('歌词适配');
    final currentOwner = hikerRuleLoadingOwner('青豆');
    showOwnedHikerLoading('旧任务', owner: oldOwner);
    showOwnedHikerLoading('新任务', owner: currentOwner);

    await hideHikerLoading(owner: oldOwner);
    expect(debugHikerLoadingOwner, currentOwner);

    await hideHikerLoading(owner: currentOwner);
    expect(debugHikerLoadingOwner, isNull);
  });

  test('不可见会话不能重新显示跨 Tab loading', () {
    final owner = hikerRuleLoadingOwner('歌词适配');
    showOwnedHikerLoading('版本检测中', owner: owner, canShow: false);
    expect(debugHikerLoadingOwner, isNull);
  });
}
