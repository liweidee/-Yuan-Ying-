# Windows 桌面托盘

## 行为

- 设置入口：设置 → 关于 → 关闭窗口时最小化到托盘。
- 默认关闭，保持原有“点击关闭即退出”的行为。
- 开启后点击窗口 X 或 Alt+F4 仅隐藏窗口。
- 窗口已经隐藏时再次收到 Alt+F4/WM_CLOSE 会直接忽略，不重复执行隐藏或显示首次提示。
- 托盘左键显示或隐藏主窗口。
- 托盘右键菜单提供“显示主窗口 / 退出源影”。
- 彻底退出后停止手机推送、Node、媒体代理、沙盒和插件中心服务。

## 安全边界

- 仅 Windows 初始化托盘，其他平台不改变关闭行为。
- 托盘初始化失败时开关不落盘，关闭窗口仍执行完整退出。
- 关闭决策集中在 `DesktopCloseDecision`，避免多个监听器各自判断。
- 真正退出只经过 `DesktopExitCoordinator`，通过 `_started` 保证幂等。
- 隐藏窗口不设置 `skipTaskbar`；恢复窗口时显式执行
  `setSkipTaskbar(false) + show + focus`。

## Windows 二次启动

应用使用唯一窗口类：

```text
YUANYING_FLUTTER_RUNNER_WIN32_WINDOW
```

第二次启动时 `main.cpp` 按窗口类查找已有隐藏窗口，并执行：

```text
ShowWindow(hwnd, SW_RESTORE)
SetForegroundWindow(hwnd)
```

随后新进程正常退出，用户看到原实例被恢复，而不会出现“点击快捷方式无反应”。

## 关键代码

- `lib/services/desktop/desktop_close_decision.dart`
- `lib/services/desktop/desktop_close_coordinator.dart`
- `lib/services/desktop/desktop_tray_service.dart`
- `lib/services/desktop/desktop_exit_coordinator.dart`
- `windows/runner/main.cpp`
- `windows/runner/win32_window.cpp`

## 回归

- 开关关闭：X / Alt+F4 完整退出。
- 开关开启：X / Alt+F4 隐藏，手机推送继续可用。
- 托盘左键恢复和隐藏。
- 托盘菜单退出只执行一次并释放端口。
- 托盘初始化失败时自动回退普通退出。
- 隐藏后再次启动应用可恢复原窗口。
- 从终端启动并隐藏后，Alt+F4 会关闭当前活动的终端，属于 Windows 正常语义；
  不应安装全局键盘钩子干预其他窗口。
- Android、iOS、macOS 生命周期不受影响。
