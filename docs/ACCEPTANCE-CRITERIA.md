# 源影验收准则

本文记录必须通过运行态验收的高风险规则。涉及对应改动的任务，交付前必须逐项执行，
不能只以静态分析、Widget 测试或“其他页面没报错”代替。

## 1. Windows 语义树与 Tooltip 稳定性

### 1.1 适用范围

修改以下任一结构时，必须检查本准则：

- `Tooltip`、`IconButton.tooltip`、非空消息的 `PopupMenuButton.tooltip`；
- `NavigationDestination.tooltip` 或其他会内部创建 Material Tooltip 的组件；
- `StableControlSemantics`、`ExcludeSemantics`、`Semantics`；
- `OverlayPortal`、`GlobalPlayerOverlayHost`、`GlobalPlayerOverlayPortal`；
- Material `Slider`、`StableSlider`，以及其它内部使用 `OverlayPortal` 的控件；
- 跨路由持久 Overlay、全屏播放层及底部播放条。

### 1.2 禁止结构

在当前 Flutter 3.44.1 基线下，禁止把会创建 Material Tooltip 的控件放进被
`ExcludeSemantics` 排除的语义子树。典型错误结构：

```text
StableControlSemantics
  └─ ExcludeSemantics             // StableControlSemantics 默认行为
      └─ Tooltip / OverlayPortal
          └─ IconButton(tooltip: '...')
```

也包括：

```text
ExcludeSemantics
  └─ IconButton(tooltip: '...')

ExcludeSemantics
  └─ PopupMenuButton(tooltip: '非空文案')
```

音乐悬浮播放条外层属于持久排除语义区域，禁止在其 `ExcludeSemantics` 内新增
Material Tooltip。`StableControlSemantics` 已提供固定的无障碍标签和按钮语义；
它不等于鼠标悬停视觉 Tooltip。

`tooltip: ''` 不会创建 Tooltip 浮层，可以作为无悬浮提示的显式关闭方式。

### 1.3 根因

Material `Tooltip` 通过 `RawTooltip` 创建 `OverlayPortal`：

- 目标子树一侧添加 `Semantics(traversalParentIdentifier: ...)`；
- Tooltip 浮层一侧添加 `traversalChildIdentifier`；
- 两侧在语义树中通过 traversal parent/child 关系重新嫁接。

`ExcludeSemantics` 会跳过目标子树中的 traversal parent，但 `RenderTheater` 仍会
单独访问 `OverlayPortal` 添加的浮层节点。Windows 无障碍桥收到缺少逻辑父节点的
孤立更新后，`AXTree` 会报：

```text
Failed to update ui::AXTree, error: N will not be in the tree and is not the new root
```

这是 Windows 语义桥的稳定性问题，与洛雪音乐业务、页面类型或按钮点击逻辑无关。
普通按钮不在 `ExcludeSemantics` 内通常不触发；被排除子树中的 OverlayPortal 才会
形成该错误结构。

`Tooltip(excludeFromSemantics: true)` 不是解决方案。它只清除 Tooltip 的语义文案，
仍然保留 OverlayPortal 和 traversal parent/child 关系，真机悬停仍会触发 AXTree
报错。

### 1.4 允许方案

- 普通语义区域中的 `IconButton(tooltip: '...')` 可以保留。
- `StableControlSemantics`、`ExcludeSemantics` 或持久全局 Overlay 内，优先不加
  视觉 Tooltip，只保留稳定的 `Semantics.label`。
- 如果产品明确需要鼠标提示，使用不创建 OverlayPortal、不向 AXTree 新增节点的
  本地绘制提示；或将 Tooltip/OverlayPortal 结构移到 `ExcludeSemantics` 外层，
  并重新完成本节真机验收。
- 不得通过删除 `StableControlSemantics`、取消整体 `ExcludeSemantics` 来绕过问题，
  除非同时评估并回归无障碍语义、覆盖层 AXTree 和跨路由生命周期。

### 1.5 Windows 真机验收步骤

任何涉及本节结构的改动，至少执行：

1. 使用 `flutter run -d windows --no-pub` 启动全新 debug 进程并保留完整日志。
2. 不点击按钮，只让鼠标进入、停留、离开每个新增或修改的 Tooltip 触发区域。
3. 依次悬停相邻按钮，覆盖 Tooltip 首次显示、切换和关闭。
4. 涉及路由或全局 Overlay 时，再覆盖进入页面、返回、打开/关闭底部弹窗、进入/退出
   全屏播放，以及播放状态切换。
5. 检索运行日志：

   ```powershell
   Select-String -Path $log -Pattern 'Failed to update ui::AXTree' -SimpleMatch
   ```

6. 验收必须同时满足：
   - `Failed to update ui::AXTree` 数量为 **0**；
   - 无 RenderFlex 溢出、Dart/Flutter 框架异常；
   - 无应用闪退、音频中断或路由异常。

静态 analyzer 和普通 Widget 测试不能替代该步骤，它们不会经过 Windows
`AccessibilityBridge`，无法验证 AXTree 增量更新是否合法。

### 1.6 失败处理

只要真机日志出现一次 AXTree 错误，就不允许以“偶发”“不影响界面显示”或
“其他按钮也有 Tooltip”为理由通过验收。应先撤回触发结构，确认日志归零；
确需保留视觉提示时，再采用无 OverlayPortal 方案或调整语义边界后重新验证。

### 1.7 Material Slider 的条件性规则

不得笼统认定原生 Material `Slider` 不能使用。Flutter 3.44.1 中 Slider 内部固定
使用 `OverlayPortal`，但只有在无障碍语义桥激活，并且某次语义更新跳过了
traversal parent、仍单独序列化 OverlayPortal 子节点时，才会产生
`N will not be in the tree and is not the new root`。

该问题并非 Windows 专属：上游确认 Windows、macOS、iOS 均受影响。Windows/macOS
表现为 AXTree 更新被拒绝、语义树可能冻结；iOS 可能清空无障碍树并影响 VoiceOver。
对普通视觉用户通常不直接造成闪退或业务中断，但对屏幕阅读器、UI Automation 和
自动化测试是实质性稳定性故障，不能按普通日志噪声忽略。Android/Web/Linux 未列入
该上游问题影响范围，但项目未做跨平台复现，不作绝对安全承诺。

漫画阅读页已有原生 Slider 且实测不报错，说明是否触发取决于所在语义状态，而不是
控件名称。普通已稳定显示、语义父节点正常存在的 Slider 可以继续使用；转场结束后
才打开的弹窗内 Slider 也可按真机日志结果决定，不应无差别全仓替换。

以下任一情况禁止直接使用原生 Slider（必须延迟创建、真正移出语义构建或改用
`StableSlider`）：

- Slider 会在被 push 路由的首帧被创建，包括默认隐藏但仅通过 `Transform` /
  `AnimatedContainer(transform: ...)` 移出屏幕、仍处于 build 状态的栏位；
- Slider 位于 `ExcludeSemantics`、`StableControlSemantics`、`AnimatedOpacity(0)`、
- `Offstage`、隐藏/折叠状态或被合并的 OverlayPortal 语义子树中；
- Slider 位于持久全局 Overlay、跨路由播放层、悬浮播放条或频繁参与转场的覆盖层中；
- Slider 位于可滚动/虚拟化/动态 Overlay 中，anchor 可能被移除或合并；
- 真机日志已经出现过一次 AXTree 错误。

处理优先级：先让控件在转场或交互结束后再创建；必须首帧存在或处于上述语义环境时，
改用不创建 `OverlayPortal` 的 `StableSlider`。`ExcludeSemantics` 包裹原生 Slider
不是通用方案；`showValueIndicator: ShowValueIndicator.never` 也不会移除其内部
`OverlayPortal`。

真机验收除本节第 1.5 步外，涉及 Slider 时还必须覆盖：进入 pushed 路由首帧、
返回、打开/关闭设置弹窗、拖动与键盘调整 Slider。验收硬标准仍为完整日志中
`Failed to update ui::AXTree` 数量为 0，且读屏/UI Automation 能读取到当前新页面。
详细原理、平台差异、稳定性影响、漫画与小说差异及排查案例见
`docs/WINDOWS-AXTREE-OVERLAYPORTAL.md`。
