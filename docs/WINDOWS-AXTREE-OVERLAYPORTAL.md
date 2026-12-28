# AXTree / OverlayPortal / Material Slider 条件性故障与使用规范

本文说明 Flutter 3.44.1 中 `Failed to update ui::AXTree` 的触发条件、影响范围、
平台差异和项目使用规范。文件名沿用 Windows 排查记录，但该问题**不是 Windows
专属问题，也不是原生 Material `Slider` 一律不能使用**。

核心结论：

1. 原生 Material `Slider`、Material `Tooltip` 等会通过 `OverlayPortal` 建立
   traversal parent / child 语义关系；控件本身并非禁用项。
2. 只有无障碍语义桥激活，并且某次语义更新跳过了 traversal parent、仍单独序列化
   OverlayPortal child 时，才会产生孤立节点并报错。
3. 该错误通常不会直接导致界面渲染、播放、路由或业务逻辑崩溃；但它会破坏
   **无障碍语义树**，可能导致屏幕阅读器读到旧页面、UI 自动化读取失效，iOS 上还可能
   清空无障碍树。不能按普通日志噪声处理。
4. 上游确认该缺陷影响 Windows、macOS 和 iOS；不是仅桌面端，也不能据“Android/Web
   没有这条日志”推断所有场景绝对安全。
5. 项目规范是**按条件决定是否可用**：稳定可见语义环境可继续使用原生 Slider；
   处于高风险转场、排除语义或持久 Overlay 环境时改用 `StableSlider` 或延迟构建。

## 1. 平台范围

| 平台 | 上游是否确认受此缺陷影响 | 典型表现 |
| --- | --- | --- |
| Windows | 是 | `ui::AXTree` 拒绝更新，控制台输出本文所列日志；语义树可能冻结在旧页面 |
| macOS | 是 | 同一套 traversal parent / child 语义更新缺陷可导致 AXTree 更新被拒绝 |
| iOS | 是 | 悬空 child ID 可使无障碍根节点被空节点覆盖，VoiceOver 无障碍树失效，可能持续到应用重启 |
| Android / Web / Linux | 该上游问题的影响列表未列出 | 本项目未做跨平台真机复现，不能仅凭“未看到日志”断言永不出现类似无障碍异常 |

因此：

- 控制台里的 `Failed to update ui::AXTree` 是 Windows accessibility bridge 的日志；
  没有这条 Windows 日志，不等于框架侧一定没有生成孤立语义更新。
- 移动端 iOS 同样受上游影响，只是表现可能是无障碍树被清空而不是输出 Windows 日志。
- 项目当前真机验收环境是 Windows，但代码规范必须考虑上述跨平台风险。

## 2. 错误表现与稳定性影响

### 2.1 错误输出

```text
[ERROR:flutter/shell/platform/common/accessibility_bridge.cc(114)]
Failed to update ui::AXTree, error: 425 will not be in the tree and is not the new root

[ERROR:flutter/shell/platform/common/accessibility_bridge.cc(114)]
Failed to update ui::AXTree, error: 426 will not be in the tree and is not the new root
```

节点 ID 常连续递增。该日志与 Hiker 规则、网络响应、业务数据、音频解码或页面路由
是否成功无关。

### 2.2 是否影响应用稳定性

要区分“应用视觉/业务稳定性”和“无障碍/自动化稳定性”：

| 维度 | 是否受影响 | 说明 |
| --- | --- | --- |
| 界面渲染、点击操作、路由切换 | 通常不直接受影响 | 错误发生在无障碍语义数据序列化阶段，不会直接改动 Widget 树或业务状态 |
| 播放、下载、数据存储、网络 | 不直接受影响 | 与这些业务链路无关 |
| 普通无屏幕阅读器的用户 | 通常无感知 | 控制台有错误，但视觉和交互仍可正常使用 |
| Narrator / NVDA / VoiceOver 用户 | **受严重影响** | 第一次更新被拒绝后，Windows/macOS 无障碍树可能冻结在旧页面；iOS 可能清空无障碍树，页面看似正常但读屏无法导航 |
| UI Automation / 自动化测试 | **受影响** | 依赖语义树的工具可能读到旧控件、找不到新控件或操作失效 |
| 应用进程崩溃 | 日志本身不等于必然崩溃 | 上游说明该缺陷会贡献原生无障碍桥崩溃风险；即使不崩溃，也已经破坏无障碍稳定性 |

结论：**对普通视觉用户，它通常不是“应用闪退级”问题；对无障碍用户和自动化，它
是实质性稳定性故障。** 项目验收仍要求完整日志中该错误数量为 0，不能以“界面看着
正常”忽略。

## 3. 触发链

必须同时满足以下条件才会产生该孤立语义节点：

1. **无障碍语义桥处于激活状态**
   - Windows：Narrator、NVDA、UI Automation 客户端或能读取控件树的自动化工具；
   - iOS：VoiceOver 等启用无障碍树时。
   没有客户端时通常不会发送语义更新，因此不会出现该日志；但这只是“没被观测到”，
   不代表结构对读屏安全。
2. **组件建立了 traversal parent / child 关系**
   - Flutter 3.44.1 的 Material `Slider` 内部固定使用 `OverlayPortal` 承载数值提示；
   - 即使没有拖动、没有设置 `divisions`，或设置 `showValueIndicator` 为 never，
     Slider 仍会创建该 `OverlayPortal`；
   - Material `Tooltip` 同样通过 `OverlayPortal` 建立该关系。
3. **某次语义更新跳过 traversal parent，却仍单独序列化 child**
   常见来源：
   - 被 push 的路由或对话框入场动画从 `opacity: 0.0` 开始，透明度为 0 时父语义
     节点被跳过；
   - 控件位于 `ExcludeSemantics` / `StableControlSemantics` 排除子树中；
   - 所在语义子树被 `AnimatedOpacity(0)`、`Offstage`、隐藏/折叠状态跳过；
   - Overlay、Dialog、Tooltip 显示、切换或关闭时 anchor 暂时不在语义树中；
   - 可滚动/虚拟化区域中 anchor 被移除，而 OverlayPortal child 仍被访问；
   - 多个 OverlayPortal anchor 被合并到同一个语义节点，只保留了一个 traversal
     parent 标识。
4. **语义桥拒绝本次更新**
   child 在本次更新中没有任何父节点引用，形成孤立节点，因而被拒绝。

## 4. 什么情况下不能直接用原生 Material Slider

### 4.1 禁止直接使用原生 Slider 的条件

满足以下**任意一条**时，不得在该位置直接使用原生 Material `Slider`：

1. **Slider 会在 pushed route / Dialog / Overlay 的首帧创建，且其语义父节点在
   入场或退场期间可能被跳过。**
   典型包括 `FadeTransition`、由 0 透明度开始的页面过渡、全屏播放层等。
2. **Slider 默认隐藏，但只是通过 `Transform` / `AnimatedContainer(transform: ...)`
   移出屏幕，组件仍处于 build 和语义更新中。**
   隐藏栏位必须真正不构建或使用能确保脱离语义更新的方式，不能只做位移。
3. **Slider 位于 `ExcludeSemantics`、`StableControlSemantics` 等排除语义的子树中。**
4. **Slider 位于 `AnimatedOpacity(0)`、`Offstage`、Visibility 隐藏等会被跳过语义的
   容器中，同时又有可能被单独序列化。**
5. **Slider 位于持久全局 Overlay、悬浮播放条、跨路由播放层等长期存在且会经历
   路由/覆盖层语义切换的区域。**
6. **Slider 位于可滚动、虚拟化或动态 Overlay 中，anchor 可能被移除或与另一个
   OverlayPortal anchor 合并。**
7. **该页面真机日志已经出现过一次 `Failed to update ui::AXTree`，直到完成修复并
   回归日志归零之前不得继续保留该高风险结构。**

以上条件命中时，推荐处理顺序：

1. 延迟到路由/对话框转场完成、区域可见后再创建 Slider；
2. 若 Slider 必须存在于高风险语义环境，改用
   `lib/common/widgets/stable_slider.dart` 的 `StableSlider`；
3. 不要只包一层 `ExcludeSemantics`，原生 Slider 的 `OverlayPortal` 仍然存在；
4. 不要只设置 `showValueIndicator: ShowValueIndicator.never`，它不会移除
   Slider 内部的 `OverlayPortal`。

### 4.2 可以直接使用原生 Slider 的条件

同时满足以下条件时，可以保留原生 Material `Slider`：

- Slider 处于普通、已稳定显示的可见页面或设置面板中，语义父节点正常参与每次更新；
- Slider 所在页面/弹窗在路由与覆盖层转场结束后才创建，且不在排除语义或持久
  Overlay 子树中；
- 在启用无障碍桥的真实设备上，覆盖进入、操作、返回、弹窗开关全过程，日志中
  `Failed to update ui::AXTree` 为 0。

“本次测试没报错”只能说明该次运行没有命中触发条件，不能自动推导为任何调用方式都
安全。高风险结构仍按 4.1 处理。

## 5. 漫画页为什么不报错，小说页为什么触发

### 5.1 漫画页

漫画阅读器当前仍保留原生 Material `Slider`，用户实测不报错。这符合条件性结论：

- Slider 存在并不等于一定制造孤立语义节点；
- 该次运行可能未激活 UIA/无障碍桥，或 Slider 所在语义父节点在该更新时没有
  被跳过，因此没有形成“parent 缺失、child 仍序列化”的组合；
- 不能据此断言漫画页 Slider 在所有平台、所有转场和所有读屏环境下绝对安全，也
  不需要因为本次问题把漫画页所有 Slider 批量替换。

### 5.2 小说阅读页

通用小说阅读页底部控制栏中有一个“章节进度” Material `Slider`。该控制栏默认收起
时只是通过 `AnimatedContainer` 的 `Transform` 移出屏幕，Slider 仍在页面首帧被
创建。进入阅读页时出现过：

- 阅读页经 `Get.toNamed` / `Navigator.push` 打开；
- 首帧已经存在 Material `Slider` 及其 `OverlayPortal`；
- Windows UI Automation 激活了无障碍桥；
- 入场语义更新期间 traversal parent 被跳过，child 被单独序列化。

因此该页面进入时连续出现 AXTree 报错。项目的修复是把小说阅读页 8 处 Slider
替换为 `StableSlider`，属于对已命中高风险条件场景的规避，不是全仓禁用原生 Slider。

## 6. 与 Tooltip 规范的关系

Material `Tooltip` 使用同一套 traversal parent / child 机制，但业务表现相同：

- 普通、稳定语义区域中的 `IconButton(tooltip: '...')` 可以保留；
- 不要在 `ExcludeSemantics` / `StableControlSemantics` / 持久全局 Overlay 的排除
  子树中创建 Material Tooltip；
- `Tooltip(excludeFromSemantics: true)` 仍会保留 OverlayPortal，不是规避方案；
- 需要无风险鼠标提示时，使用不创建 OverlayPortal 的本地绘制方案。

## 7. 真机验收方法

涉及 Slider、Tooltip、OverlayPortal、全局播放层或相关语义边界时，必须执行：

1. 关闭旧进程，使用 `flutter run -d windows --debug --no-pub` 启动全新 debug 进程，
   将完整输出保存到日志文件；
2. 激活无障碍桥（Narrator、NVDA 或 UI Automation 工具）。未激活时日志为 0 不能
   证明语义更新合法；
3. 覆盖以下路径：
   - 进入、返回被 push 的页面，覆盖入场与退场转场；
   - 打开、关闭阅读设置、听书、搜索、目录等底部弹窗；
   - 拖动、点击 Slider，并用键盘方向键调整；
   - 进入、退出全屏播放层并切换播放状态；
   - Tooltip 场景下依次悬停相邻按钮并完成显示、切换、关闭；
4. 检索完整日志：

```powershell
Select-String -Path $log -Pattern 'Failed to update ui::AXTree' -SimpleMatch
```

5. 通过标准：
   - `Failed to update ui::AXTree` 数量为 **0**；
   - 无 Flutter/Dart 未捕获异常、布局溢出、闪退或路由异常；
   - 读屏或 UI Automation 能读取当前新页面，而不是停留在旧页面语义树。

## 8. 相关代码与资料

- 稳定滑条实现：`lib/common/widgets/stable_slider.dart`
- 小说阅读页：`lib/modules/novel/views/novel_reader_page.dart`
- 音乐全屏播放页：`lib/modules/music/widgets/player_card.dart`
- 指定验收准则：`docs/ACCEPTANCE-CRITERIA.md` 第 1 节
- Flutter 原生 Slider + pushed route 语义问题：
  [flutter/flutter#190357](https://github.com/flutter/flutter/issues/190357)
- 跨平台影响与框架修复说明（Windows、macOS、iOS）：
  [flutter/flutter#198077](https://github.com/flutter/flutter/pull/198077)
- OverlayPortal anchor 被排除或合并导致孤立语义节点：
  [flutter/flutter#197102](https://github.com/flutter/flutter/issues/197102)
- ListView + Tooltip 语义切换问题：
  [flutter/flutter#182444](https://github.com/flutter/flutter/issues/182444)
- 两个 Tooltip 合并后第二个浮层成为孤儿节点：
  [flutter/flutter#197194](https://github.com/flutter/flutter/issues/197194)
