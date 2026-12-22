import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:yuanying/models/common/nav_bar_config.dart';
import 'package:yuanying/modules/main/controllers/main_controller.dart';
import 'package:yuanying/modules/main/views/main_page.dart';
import 'package:yuanying/utils/storage_manager.dart';

void main() {
  late Directory temp;

  setUp(() async {
    Get.testMode = true;
    temp = await Directory.systemTemp.createTemp('main_bottom_nav_');
    Hive.init(temp.path);
    await StorageManager.init();
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  test('小程序二级页隐藏主底栏但不影响其他主 Tab', () {
    expect(
      mainPageHidesBottomNavigation(
        webFullscreen: false,
        browserFullscreen: false,
        selectedBar: NavigationBarType.hiker,
        hikerSecondaryPageVisible: true,
      ),
      isTrue,
    );
    expect(
      mainPageHidesBottomNavigation(
        webFullscreen: false,
        browserFullscreen: false,
        selectedBar: NavigationBarType.setting,
        hikerSecondaryPageVisible: true,
      ),
      isFalse,
    );
    expect(
      mainPageHidesBottomNavigation(
        webFullscreen: false,
        browserFullscreen: false,
        selectedBar: NavigationBarType.hiker,
        hikerSecondaryPageVisible: false,
      ),
      isFalse,
    );
  });

  test('小程序二级页隐藏底栏后主底栏避让归零，返回根页恢复', () {
    final controller = Get.put(MainController());
    controller.selectedIndex.value = controller.indexOfNavigationBarType(
      NavigationBarType.hiker,
    );

    expect(controller.bottomContentInset, controller.bottomBarHeight.value);

    controller.setHikerSecondaryPageVisible(true);
    expect(controller.bottomContentInset, 0);

    controller.setHikerSecondaryPageVisible(false);
    expect(controller.bottomContentInset, controller.bottomBarHeight.value);
  });
}
