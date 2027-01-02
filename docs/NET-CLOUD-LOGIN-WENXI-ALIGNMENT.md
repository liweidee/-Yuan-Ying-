# 网盘网页登录与 Wenxi 对齐说明

## 基线

- 登录页面、登录方式编排、Cookie/Token 提取和凭证校验以 Wenxi 源码为唯一行为基线。
- `flutter_inappwebview_windows` 使用 Wenxi 的 `0.6.0` 版本作为基线。
- 包配置、平台接口版本以及与登录有关的 Wenxi 修复直接跟随 Wenxi，不再从旧
  Fushi fork 回抄整文件。
- Wenxi 中没有的 Windows 崩溃与原生输出修复作为源影补丁保留，清单见
  `third_party/flutter_inappwebview_windows/YUANYING_CHANGES.md`。

## Windows 网页登录生命周期兼容

Windows 上焦点进入内嵌 WebView 时，Flutter 会把宿主应用标记为
`AppLifecycleState.inactive`，但此时网页和登录页仍然完整可见。

原先只允许 `resumed` 状态触发自动轮询，会导致：

- 页面跳转和 `onLoadStop` 正常发生；
- 自动轮询在入口被 `visible == false` 拦截；
- 用户重新点击 Flutter 页面（例如“检测登录”）后恢复焦点，才立即检测成功。

`WebLoginPage` 因此在 Windows 上对 `inactive` 保持轮询，`hidden`、`paused`
和 `detached` 仍停止轮询；其他平台行为不变。回归测试位于
`test/modules/net_cloud/login_web_capture_contract_test.dart`。

## 诊断日志

`CloudDriveService` 初始化时启用 Wenxi 的 `DiagnosticLog`。网页登录事件写入：

```text
<应用支持目录>/cloud-drive/diagnostics
```

日志只记录阶段、计数、时长和状态，不记录 URL、Cookie、Token、密码或页面内容。
一次成功的 Windows 网页登录应依次出现 `page_loaded`、`poll_started`、
`validation_started`、`validation_succeeded` 和 `close_requested`。
