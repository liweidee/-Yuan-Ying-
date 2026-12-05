import 'package:flutter_test/flutter_test.dart';

import 'package:yuanying/main.dart' as app;
import 'package:yuanying/modules/download/views/cache_manager_page.dart';
import 'package:yuanying/modules/plugin_center/controllers/plugin_center_controller.dart';
import 'package:yuanying/modules/plugin_center/widgets/magnet_settings_dialog.dart';
import 'package:yuanying/modules/push/views/push_dialog.dart';
import 'package:yuanying/modules/video/controllers/video_controller.dart';

void main() {
  test('magnet integration files compile together', () {
    expect(app.main, isNotNull);
    expect(PushDialog, isNotNull);
    expect(DetailController, isNotNull);
    expect(CacheManagerPage, isNotNull);
    expect(PluginCenterController, isNotNull);
    expect(showMagnetSettingsDialog, isNotNull);
  });
}
