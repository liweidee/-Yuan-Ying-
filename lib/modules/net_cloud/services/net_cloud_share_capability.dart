import 'package:yuanying/modules/net_cloud/upstream/domain/models.dart';

/// 将 pan-driver 驱动编号映射到内置网盘平台。
abstract final class NetCloudShareCapability {
  static CloudPlatform? platformForProvider(String provider) {
    return switch (provider.trim().toLowerCase()) {
      'quark' => CloudPlatform.quark,
      'uc' => CloudPlatform.uc,
      'aliyun' || 'ali' => CloudPlatform.aliyun,
      'baidu' => CloudPlatform.baidu,
      'xunlei' => CloudPlatform.xunlei,
      '123' || 'pan123' => CloudPlatform.pan123,
      '115' || 'pan115' => CloudPlatform.pan115,
      'tianyi' => CloudPlatform.tianyi,
      'c139' || 'yidong' || 'mobile' || '139' => CloudPlatform.c139,
      'guangya' => CloudPlatform.guangya,
      'pikpak' => CloudPlatform.pikpak,
      'weiyun' => CloudPlatform.weiyun,
      'feijipan' => CloudPlatform.feijipan,
      'wopan' => CloudPlatform.wopan,
      'lanzou' || 'lanzous' => CloudPlatform.lanzou,
      'ilanzou' => CloudPlatform.ilanzou,
      'ctfile' => CloudPlatform.ctfile,
      _ => null,
    };
  }

  static bool supportsShareParsing(String provider) {
    final platform = platformForProvider(provider);
    return platform != null && platform.supportsShareParsing;
  }
}
