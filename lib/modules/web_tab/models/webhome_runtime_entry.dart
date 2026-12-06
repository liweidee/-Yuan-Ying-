import 'package:yuanying/modules/web_tab/models/webhome_extension.dart';
import 'package:yuanying/modules/web_tab/models/webhome_site.dart';

class WebHomeRuntimeEntry {
  final WebHomeSite site;
  final String loadUrl;
  final String startCode;
  final String endCode;
  final String idleCode;
  final List<WebHomePreparedExtension> extensions;
  final String? error;

  const WebHomeRuntimeEntry({
    required this.site,
    required this.loadUrl,
    required this.startCode,
    required this.endCode,
    required this.idleCode,
    required this.extensions,
    this.error,
  });

  bool get hasIdle => idleCode.isNotEmpty;
}
