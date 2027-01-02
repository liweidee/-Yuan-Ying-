/// 宿主页面向 Wenxi 网盘组件同步源影的壁纸显示状态。
///
/// Wenxi 上游页面使用 `backgroundSurface()` 统一读取卡片底色；该桥接值
/// 让这些页面在源影开启壁纸时改用半透明面层，而不必让上游 UI 直接依赖
/// 源影的设置模块。
abstract final class NetCloudVisualPolicy {
  static bool wallpaperActive = false;
}
