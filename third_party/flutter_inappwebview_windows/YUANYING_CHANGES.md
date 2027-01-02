# 元影 Windows WebView 本地修改说明

本文件面向后续维护本项目的 AI 和开发者。修改本目录前必须先阅读本文件，
再阅读同目录的 `PATCHES.md`。

## 1. 当前结论

本目录不是普通的上游依赖副本，而是元影固定使用的 Windows WebView 补丁版。

**在完成完整 Windows 回归前，不要删除以下依赖覆盖：**

```yaml
# YuanYing/pubspec.yaml
dependency_overrides:
  flutter_inappwebview_windows:
    path: third_party/flutter_inappwebview_windows
```

实际 A/B 测试已经确认：恢复 pub.dev 官方
`flutter_inappwebview_windows 0.6.0` 后，原有 Windows 崩溃可以再次出现。

## 2. 为什么不能直接使用官方 0.6.0

官方稳定版目前仍是 `0.6.0`。元影实际遇到了以下 Windows 问题：

### 2.1 原生 DLL 崩溃

已观察到的典型签名：

```text
错误模块: flutter_inappwebview_windows_plugin.dll
异常代码: 0xC0000005
错误偏移: 0x79a1b
```

该问题不是网页搜索业务本身产生的。浏览器地址栏弹层、菜单或 WebView
生命周期变化都可能触发，崩溃发生在 Windows 原生插件内部。

### 2.2 平台视图异步生命周期错误

栈中的关键文件均为：

```text
flutter_inappwebview_windows/src/in_app_webview/custom_platform_view.dart
```

已实际复现并修复：

- `setState()` called after dispose / `_lifecycleState != defunct`
- 异步平台视图创建回调在 Element 销毁后执行
- 光标事件流在 Element 进入 `defunct` 后调用 `setState`
- `dispose()` 首次访问惰性 Ticker，触发已停用祖先查找
- Web Tab 切换 Web 源时销毁旧 WebView、创建新 WebView 可稳定触发上述路径

官方仓库中存在 Windows 原生崩溃和 `custom_platform_view.dart` 生命周期问题的
公开 issue：

```text
https://github.com/pichillilorenzo/flutter_inappwebview/issues/2840
```

稳定版尚未合并这些修复。DsPlayer 使用官方 Windows 包不崩，
只能说明其调用路径没有命中，不能证明官方包对元影路径安全。

## 3. 基线与保留范围

本目录以 Wenxi 使用的 `vendor_plugins/flutter_inappwebview_windows` 为基线：
插件版本为 `0.6.0`，平台接口为 `1.3.0+1`，与 Wenxi 完全一致。没有源影修复
的文件必须保持与 Wenxi 逐字一致；不要再从旧的 Fushi fork 回抄文件覆盖
Wenxi 已经修复的版本。

早期导入快照来自 Fushi
`packages/flutter_inappwebview_windows` 的 commit
`1c438cd3eeb9a68176bdb22ace8e48699c159f6c`。以下修复 Wenxi 当前基线
没有覆盖，因此作为源影最小补丁保留：

- `in_app_webview.cpp`：WebView2 异步回调存活标记、事件解绑及 deferral 生命周期修复
- `in_app_webview_manager.*`：平台视图宿主窗口与焦点行为修复
- `webview_channel_delegate.cpp`：Dart 返回 null 时避免空指针解码
- `custom_platform_view.dart`：异步创建、尺寸、位置、光标和 Ticker 生命周期修复
- `texture_bridge*`：WebView 纹理容量、帧池和帧时钟修复
- `cookie_manager.cpp` / `.h`：环境隐藏 WebView 为空时的防崩溃保护
- `webview_environment.cpp`：`get_CoreWebView2(webView_.put())` 空接口修复
- `in_app_webview_controller.dart`：WebView2 证书错误枚举映射修复
- `in_app_webview.dart`：WebView 创建失败向 Dart 层回传的恢复路径
- `in_app_webview_settings.*` / `headless_in_app_webview.cpp`：后台音频静音控制

其余 Wenxi 已有修复，包括 `JavaScriptReply`、脚本结果安全解析、CDP 空返回、
`user_content_controller` 执行上下文存活处理、`WebViewEnvironment` channel
修正和插件析构顺序，全部直接使用 Wenxi 实现，不再维护第二份。

## 4. 元影在导入快照上的额外修改

### 4.0 网盘网页登录读取当前 InPrivate WebView Cookie

Wenxi 的 `lib/src/cookie_manager.dart` 已经实现从传入的
`webViewController` 通过 `Network.getCookies` 读取 InPrivate/HttpOnly
Cookie。基线同步后本文件直接与 Wenxi 保持一致，禁止改回只按
`webViewEnvironmentId` 查询环境隐藏 WebView。

### 4.0.1 网页登录 JavaScript 回调必须必定返回

Wenxi 的 Windows 插件为主 WebView 的 `evaluateJavascript` 与
`callAsyncJavaScript` 增加了 `JavaScriptReply` 一次性回包闸门：WebView2 在
页面跳转、文档替换或 controller 关闭时可能直接丢弃尚未执行的脚本回调。
如果像原 Fushi 基线那样只在原生回调里调用 `MethodResult::Success`，Dart
Future 会一直悬挂，登录轮询停留在 `checking`，只能刷新页面重建 WebView 后
再次检测。`JavaScriptReply` 在回调对象被丢弃析构时会补发一次 `null`，保证
Flutter 方法调用必定结束，同时用一次性交换保证成功响应不会重复回包。

同一组补丁还恢复了 Wenxi 已有的 CDP 空返回保护：
`callDevToolsProtocolMethod` 在导航或页面关闭导致 `returnObjectAsJson`
为空时返回空值，不再把空指针传入 `wide_to_utf8`。这两处直接决定网页登录
的页面存储读取和当前 WebView Cookie 检测能否在导航期间稳定重试。

### 4.1 Dart 插件声明

`pubspec.yaml` 的版本、SDK 约束和依赖约束与 Wenxi 使用的插件声明保持一致。
不要再引入仅旧 Fushi fork 使用的 `material_ui` 依赖。修改依赖约束前必须运行
`flutter pub get`，并确认 lock 中的 `flutter_inappwebview_platform_interface`
仍是主项目兼容版本。

### 4.2 `custom_platform_view.dart`

该文件是 Windows Web Tab 生命周期崩溃的主要修复点。

#### 平台视图创建完成

不要在异步创建完成回调中直接 `setState`。当前实现：

- 使用 `_disposed` 作为显式销毁闸门。
- 通过 `CustomPlatformViewController` 自身的 `ValueNotifier` 驱动重建。
- 销毁后不再访问 `widget` 或调用 `setState`。

#### 光标事件流

不要从 `_controller._cursor.listen(...)` 直接调用 `setState`。

Flutter 销毁 Element 时，可能先进入 `defunct`，之后才把
`State.mounted` 置为 false，因此仅检查 `mounted` 不足以保证可以 `setState`。

当前实现：

- 光标由 `ValueNotifier<MouseCursor> _cursorNotifier` 驱动。
- 仅使用 `ValueListenableBuilder` 重建鼠标指针区域。
- `_disposed` 为 true 后丢弃所有光标事件。

#### Ticker

`_trackpadFlingTicker` 必须在 `initState()` 中创建，不能保留为首次在
`dispose()` 中访问的惰性字段。否则 `createTicker()` 会在 Element 已停用后
查找 `TickerMode`，产生：

```text
Looking up a deactivated widget's ancestor is unsafe
```

#### 销毁顺序

`dispose()` 应遵循：

1. 设置 `_disposed = true`。
2. 取消光标事件订阅。
3. 销毁 Ticker 和 ValueNotifier。
4. 调用 `super.dispose()`。
5. 销毁 controller 和 FocusNode。

不要恢复异步回调中的裸 `setState`。

### 4.3 Cookie 读取的原生空指针（鸽子网盘登录页）

`WebViewEnvironment::create` 曾经把 `wil::com_ptr` 的地址直接传给
`get_CoreWebView2(&webView_)`。该 API 要求 `ICoreWebView2**`，结果默认环境
创建成功但保存的 `webView_` 仍为空。海阔规则每 500ms 调用
`fy_bridge_app.getCookie()` 时，`collectCookiesForUrl` 在
`cookie_manager.cpp` 直接解引用空接口，Windows 原生崩溃签名为：

```text
flutter_inappwebview_windows_plugin.dll + 0x26806A
ICoreWebView2::CallDevToolsProtocolMethod(Storage.getCookies)
异常代码 0xC0000005
```

当前修复：

- 使用 `get_CoreWebView2(webView_.put())`，并记录失败的 HRESULT。
- `collectCookiesForUrl` 在调用 CDP 前检查 WebView 接口；尚未就绪时返回空
  Cookie 列表，禁止解引用空指针。

这个修复必须保留；它决定所有依赖 `fba.getCookie` 的网盘登录规则能否在
Windows 上存活。

## 5. 元影项目侧的配套配置

以下配置位于元影主项目，不在本插件目录：

- `windows/CMakeLists.txt` 定义：

```cmake
add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)
add_compile_options(/utf-8)
```

原因：

- 插件仍使用 MSVC 实验性协程头；VS 2026 会将其升级为硬错误。
- 补丁源码含 UTF-8 中文注释；中文 Windows 代码页 936 下必须启用 `/utf-8`，
  否则 MSVC 可能错误分词并报语法错误。

## 6. 平台影响范围

本目录只实现 Windows：

```yaml
flutter:
  plugin:
    platforms:
      windows:
        pluginClass: FlutterInappwebviewWindowsPluginCApi
        dartPluginClass: WindowsInAppWebViewPlatform
```

- Android、iOS、macOS 不受本目录修改影响。
- 不要为了修 Windows 问题修改主 `flutter_inappwebview` 的公共业务调用。
- Android 仍使用元影原有的 Android fork override。

## 7. 已验证的回归场景

当前修复已覆盖并实测：

- 浏览器加载网页
- 地址栏弹层
- 底部菜单和标签面板
- 浏览器搜索
- 页内查找
- Web Tab 打开
- Web Tab 连续切换 6 次 Web 源
- 快速进入/离开浏览页面
- 等待异步创建、销毁、光标事件和 Ticker 回调完成

验证标准：

- 进程持续响应
- stderr 不含以下内容：
  - `ElementLifecycle.defunct`
  - `setState() called after dispose`
  - `Looking up a deactivated widget's ancestor`
  - `TickerMode.getValuesNotifier`
  - `Unhandled Exception`
- Windows Application 日志没有新的
  `flutter_inappwebview_windows_plugin.dll` / `0xC0000005` 事件

## 8. 后续修改流程

### 第一步：先定位，不要先猜

必须保存完整 Dart 栈和 Windows Application Error 事件。重点区分：

- Dart 生命周期错误：栈会指向 `custom_platform_view.dart`
- 原生崩溃：事件日志会给出插件 DLL 和偏移

行号会随格式化变化，应搜索符号，例如：

```text
onPlatformViewCreated
_cursorSubscription
_trackpadFlingTicker
decodeResult
alive_
remove_WebResourceRequested
```

### 第二步：确认问题属于哪一层

- 业务页面反复销毁 WebView：先检查页面 `ValueKey`、切源和导航生命周期
- 插件异步回调访问已销毁 State：修本目录 Dart 层
- 原生 DLL `0xC0000005`：检查 Native callback、deferral、WebView2 事件生命周期
- 只是某个页面布局问题：不要改本目录

### 第三步：修改纪律

- 异步回调中优先使用 `ValueNotifier` / `Listenable`，不要直接 `setState`
- Ticker、订阅和 controller 的资源创建与销毁必须成对
- 原生异步回调必须检查对象存活并解绑 WebView2 event token
- 可选回调收到 null 时必须转成 `std::nullopt`，不能构造“有值但为空”的 optional
- 不要盲目升级整个 Fushi fork；先比较上游、当前版本和实际崩溃栈

### 第四步：验证

从元影仓库根目录执行：

```powershell
flutter pub get
flutter analyze --no-pub lib/modules/browser lib/modules/web_tab test/browser
flutter test --no-pub test/browser
flutter build windows --debug --no-pub
```

Windows 实机至少复测：

1. 浏览器加载网页并打开地址栏、菜单、标签面板。
2. 浏览器搜索和页内查找。
3. Web Tab 连续切换不同源。
4. 底部页面快速切换，覆盖 WebView 创建与销毁竞态。
5. 查看 stderr 和 Windows Application 日志。

## 9. 禁止事项

- 不要只因“DsPlayer 使用官方包不崩”就删除覆盖。
- 不要只凭一次页面加载正常就判断 Windows 原生崩溃已解决。
- 不要把 Android/iOS/macOS 的构建问题引入本 Windows fork。
- 不要在本目录中手工删除 Fushi 修复来“简化”代码，除非有逐项回归证据。
- 不要提交未经实际 Windows 构建验证的 Native 修改。
- 不要执行不可恢复的清理命令删除当前构建或移植备份。

## 10. 相关文件

- `PATCHES.md`：Fushi 基线补丁目录
- `CLAUDE.md`：导入基线的模块说明
- `lib/src/in_app_webview/custom_platform_view.dart`：Dart 平台视图生命周期主修复点
- `windows/in_app_webview/in_app_webview.cpp`：WebView2 原生事件与异步回调
- `windows/in_app_webview/webview_channel_delegate.cpp`：Dart/原生方法回调解码
- `windows/types/base_callback_result.h`：回调结果 optional 基础类型

## 11. 本地测试目录

本目录的 `test/` 不纳入源影 Git 跟踪，也不属于项目默认 CI：

- 它是 Fushi 插件的维护测试集，部分测试依赖“当前目录必须是插件包根目录”。
- 其中 `flutter_inappwebview_windows_test.dart` 是上游模板，没有 `main()`，
  不能作为有效测试文件。
- 源影根目录的 `flutter test --no-pub` 默认只运行根 `test/`，不会自动执行这里。

需要维护插件时可手动运行：

```powershell
Set-Location third_party/flutter_inappwebview_windows
flutter test --no-pub test
```

测试生成的 `third_party/flutter_inappwebview_windows/build/` 是本地缓存，
同样不纳入 Git 跟踪。

`example/test/widget_test.dart` 是只有换行符的模板文件，既没有测试内容，
也不参与插件构建，同样不纳入 Git 跟踪。`windows/test/` 则不能忽略：
它被 Windows CMake 的测试目标实际引用。

与元影业务行为相关、需要进入 CI 的回归测试应放在源影自己的 `test/` 下，
而不是直接依赖这个 vendored 测试目录。
