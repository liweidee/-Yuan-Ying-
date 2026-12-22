# 源影底部留白与安全区全局规范

本文对整个应用生效，覆盖所有模块的页面、滚动列表、内嵌 WebView、底部弹窗和固定底栏，不限于 Hiker 小程序。任何涉及底部 padding、`SafeArea`、系统安全区、主底栏避让或键盘 `viewInsets` 的新增与修改，都必须在编码前完整阅读本文。

## 1. 核心原则

1. 先归类页面，再选择唯一对应的 inset API。
2. 系统安全区、主底栏高度和视觉间距是三份不同数据，禁止混写。
3. 同一份底部遮挡只允许处理一次，禁止外层和内层重复叠加。
4. 所有高度必须来自实际布局或全局共享组件，禁止按整屏高度硬猜。
5. 桌面端没有移动底栏和 iOS Home Indicator 时，不得套用移动端底栏高度或固定移动间距。
6. 悬浮底栏不占固定内容高度，不得按固定底栏处理。
7. 弹窗、键盘、列表、WebView 各有统一入口，禁止在业务页面复制局部 helper。

## 2. 全局共享入口

| 场景 | 唯一入口 |
|---|---|
| 独立设置/管理/帮助路由（非主路由 `/`） | `MainBottomBarInsets.standaloneContentPadding` |
| 主路由上的浮层或页面需要读取真实底栏遮挡 | `MainBottomBarInsets.of(context)` |
| 主 Shell 内自带第二级底部栏的模块（Emby、Jellyfin、LX、WebDAV 等） | `BottomBarContentInsets(style: ..., child: ...)` 包裹正文，列表用 `BottomBarContentInsets.addToPadding` |
| Hiker 主壳内嵌页面 | `HikerPageInsets.scrollBottom(context)` / `addToPadding` |
| Hiker 内嵌网页视口 | `hikerPageViewportHeight(...)` |
| 小程序短内容底部弹窗 | `showHikerAdaptiveBottomSheet` / `HikerAdaptiveSheet` |
| 小程序可拖拽底部弹窗 | `showHikerDraggableBottomSheet` / `HikerDraggableSheet` |
| 通用弹窗容器 | `lib/common/widgets/` 下现有 dialog/bottom sheet 公共组件 |

禁止为同一语义再新增第二套私有 padding helper。

## 3. 页面分类规则

### 3.1 独立路由页面

由 `Get.to` / `Get.toNamed` 打开的设置、关于、帮助、管理、记录等页面，`ModalRoute.settings.name` 不是主路由 `/`。

滚动内容底部统一使用不依赖路由判断的固定常量：

```dart
MainBottomBarInsets.standaloneContentPadding
```

结果为标准 `12dp`：桌面端和移动端一致，不再叠加 iOS Home Indicator，也不读取主底栏高度。设置、关于、备份恢复、主题管理、开发者手册等均属于本类。

独立页面禁止使用 `MainBottomBarInsets.contentPadding(context)`。该入口用于主 Shell 栏目并依赖路由与底栏状态判断；匿名跳转或嵌套路由可能让独立页面被误识别为主页面，从而在桌面端或移动端额外叠加底栏高度和 `16dp` 间距。

该 `12dp` 是最后一项内容到可滚动区域底部的最终可见距离。列表不再在最后一个子项后追加 `SizedBox`、卡片底部 margin 或列表项底 padding；项目间距只能加在“非最后一项”，或由 `ListView.separated` 的 `separatorBuilder` 在项目之间生成。禁止用“列表 padding + 尾部子项间距”叠出 `20dp`、`32dp` 等不一致结果。

页面自带全宽固定操作栏时：

- 操作栏外层使用 `SafeArea`；
- 滚动列表避让“操作栏高度 + 系统底部安全区 + 12dp”。

### 3.2 应用主 Shell 内的模块页面

应用主 Shell 由 `MainPage` 管理全局底栏。模块内部不得再创建第二套全局底部导航。

- 仅需读取全局底栏遮挡：`MainBottomBarInsets.of(context)`；
- 浮在内容之上的操作条、FAB、Toast 等：使用同一实测值，不自行估算；
- 页面内容滚动到末尾：按“固定底栏实测高度 + 规范视觉间距”处理；
- 悬浮底栏：不追加固定底栏高度；
- Windows/macOS 桌面主壳：不追加移动底栏高度。

模块若确实拥有自己的二级底部控制栏，必须用 `BottomBarContentInsets` 包裹正文并通过 `BottomBarContentInsets.addToPadding` 计算滚动底部；悬浮样式由该组件统一返回 0 遮挡，禁止各页面再次读取 `MediaQuery.padding.bottom` 叠加。

### 3.3 Hiker 主壳内嵌页面

Hiker 页面位于 `MainPage → Workspace → HikerContentPage`，统一使用：

```dart
HikerPageInsets.scrollBottom(context)
```

固定操作栏：

```dart
HikerPageInsets.scrollBottom(
  context,
  fixedBarHeight: 68,
)
```

| Hiker 场景 | 底部留白 |
|---|---|
| iOS/Android 固定全局底栏 | 实测底栏高度（含系统安全区）+ 12dp |
| iOS/Android 悬浮全局底栏 | 仅系统底部安全区，不追加 12dp |
| 小程序二级页/详情页隐藏全局底栏 | 仅系统底部安全区，不追加 12dp；桌面端为 0 |
| Windows/macOS 桌面主壳 | 0 |
| Hiker 固定操作栏且 `extendBody: true` | 操作栏高度 + 系统安全区 + 12dp |
| Hiker 独立非主路由 | 与设置页一致，固定 12dp |

二级页/详情页隐藏全局底栏后，普通列表由 `HikerPageInsets.scrollBottom`
只保留系统底部安全区；整页 `x5_webview_single(auto)` 也必须按同一规则
扣除系统底部安全区，不能只扣除已归零的主底栏高度。固定主底栏仍按其
实测高度（已含系统安全区）+ 12dp 处理，禁止再叠加一次系统安全区。

### 3.4 内嵌 WebView

WebView 高度必须取当前布局器给出的真实可用高度，禁止直接使用整屏高度。

- 固定底栏：视口高度扣除底栏高度与尾部视觉间距；
- 悬浮底栏/仅系统安全区：只扣除系统安全区；
- 桌面端：按真实约束计算，无额外移动间距；
- `auto` 整页 WebView、普通滚动容器中的 `screen-N`、`100%&&float` WebView 都必须保证滚到内部最大滚动位置时最后一项完整可见；
- 不要同时依赖外层 Flutter 滚动和 iOS 平台视图内部滚动来“凑”最后一段，iOS 平台视图会优先消费手势。

## 4. 底部弹窗规范

### 4.1 拖拽条与标题间距

所有带手柄的底部弹窗统一复用 `BottomSheetDragHandle` 和 `BottomSheetLayout`，禁止在业务模块自绘拖拽条。

- 拖拽条宽 `40dp`、高 `4dp`、圆角 `2dp`；
- 颜色使用当前主题 `outline.withValues(alpha: 0.3)`；
- 顶部标准外边距 `12dp`；
- 拖拽条底部到弹窗标题布局顶部的标准距离为 `12dp`（`BottomSheetLayout.contentGap`）；
- 标题自身含文字行高偏移时，可在弹窗容器层做不超过 `3dp` 的视觉补偿，但不得改变全局 `contentGap` 令牌或让业务页面各自补偿；
- 关闭按钮使用全局 `HikerSheetCloseButton` 或现有公共关闭组件：30dp 视觉圆底 + 44dp 触控区；
- 圆角默认使用 `Style.bottomSheetRadius`（顶部 18dp）；已明确设计为紧凑全高管理/搜索面板的弹窗可沿用 `Style.mdRadius`（10dp），但同一弹窗族必须统一；
- 禁止使用 Flutter 默认 `showDragHandle: true` 后再叠加自定义手柄。
- 拖拽条首先是底部弹窗的统一视觉识别和下滑关闭提示，**固定高度、短内容自适应弹窗都可以正常保留拖拽条**；是否允许拖动改变高度是独立能力，不应因为高度固定就强制删除拖拽条。

### 4.2 短内容/普通选项弹窗

统一入口：

- `showHikerAdaptiveBottomSheet` / `HikerAdaptiveSheet`；
- 其他模块复用 `AdaptiveBottomSheetSize`，不得另写“先测量再设置高度”的私有实现。

高度规则：

- 内容自然高度不足屏幕 `65%`：按内容收缩，底部不制造空白；
- 内容自然高度达到或超过屏幕 `65%`：固定封顶为 `65%`，由内部滚动组件消费超出高度；
- 初始首帧测量期间不得闪烁或先闪现 `85%` 大面板；
- 底部系统安全区由弹窗容器统一处理，内容区不得再次累加主页面底栏高度；
- 弹窗内列表一般不再重复添加 `HikerPageInsets.scrollBottom`、主底栏高度或 `12dp` 双份间距。

### 4.3 可拖拽高度弹窗

统一入口：

- `showHikerDraggableBottomSheet` / `HikerDraggableSheet`；
- 通用模块使用 `ResizableSheetDragHandle` + `DraggableScrollableSheet`；拖拽条仍必须使用 `BottomSheetDragHandle`。

高度比例按“整个面板高度 / 当前屏幕高度”计算：

- 默认初始高度：`0.65`；
- 最小高度：`0.40`；
- 最大高度：`0.85`；
- 默认高度、最小值、最大值必须显式配置，且实际高度同时受当前路由可用高度限制；
- 只有当配置的范围确实可变化（最小高度 < 最大高度）时，顶部手柄才绑定“拖动改变高度”手势；
- 固定高度或短内容自适应弹窗保留拖拽条时，手柄不改变高度，只承担统一外观和下滑关闭提示；不得额外限制拖拽条存在；
- 拖动区域必须是顶部手柄或明确的专用拖拽区，不能与内部列表滚动冲突；
- 键盘弹出时，外层用 `AnimatedPadding(viewInsets.bottom)` 移动整个面板，并同步从内容子树移除底部 `viewInsets`；
- 聚焦输入框后，标题、输入框、确认/取消操作必须仍完整可见，不得出现空白、双重收缩或操作区被键盘遮挡；
- 可拖拽到最小时，核心输入框、模式切换和确认流程仍必须可用。

### 4.4 底部弹窗通用限制

- 底部弹窗内部不得再次创建主应用底部导航或追加主底栏高度；
- 底部弹窗不得使用 `SnackBar` 等无关组件充当操作反馈；
- 长内容、分组、类型、样式等选项列表必须可滚动，不允许 RenderFlex overflow；
- 两/三个底部操作按钮优先保持同一行；窄屏使用紧凑 padding、可伸缩布局，不能默认拆成右对齐竖排。

### 4.5 固定底部按钮与移动端安全距离

底部弹窗如果使用固定在底部的操作按钮栏，必须同时处理“按钮栏高度”和“设备底部安全区”，不能被 iPhone Home Indicator、Android 手势条或系统底部拖拽条遮挡。

- 按钮栏位于普通 `Column` 底部时，按钮栏外层使用 `SafeArea(top: false)`，或在内部显式增加 `MediaQuery.viewPaddingOf(context).bottom` 底部 padding；
- 按钮栏通过 `Stack + Positioned(bottom: 0)` 覆盖在滚动内容上方时，按钮栏背景必须延伸到底部，但按钮内容必须位于系统底部安全区上方；
- 内部滚动列表的底部 padding 必须至少预留“固定按钮栏总高度（含系统安全区）+ 标准间距（固定操作栏为 12dp）”，确保最后一项可以完整滚动到按钮栏上方；
- 不得只给按钮加一点 padding 而不调整滚动列表尾部，否则长内容最后一项会被按钮栏覆盖；
- 当按钮栏与列表在同一个 `Column` 中且列表是 `Expanded` 时，列表视口已经被按钮栏压缩，不再重复增加整份按钮栏高度；只需按设计保留正常列表尾距；
- 键盘弹出时，按钮栏随外层键盘避让整体上移；键盘已覆盖系统底部安全区时不得再额外叠加一份无效空白；
- 底部弹窗本身已有 `SafeArea` 时，固定按钮栏不得再次叠加同一系统安全区；必须确认安全区只由最靠近系统底部的责任层消费一次。

## 4A. 中央弹窗规范

### 4A.1 使用范围

需要用户立即处理、会阻断当前上下文的确认、输入、单选、冲突处理使用中央弹窗；长列表、复杂选择、无需阻断的操作优先底部弹窗。

统一优先使用 `AlertDialog`、`SimpleDialog`、`Dialog` 或 `lib/common/widgets/dialog/` 已有公共能力；禁止另造全屏遮罩模拟中央弹窗。

### 4A.2 桌面端最大宽度与移动端约束

标准中央确认/输入/单选弹窗必须使用：

```dart
constraints: Style.dialogMaxWidthConstraints
```

- 最小宽度 `280dp`；
- **桌面端最大宽度 `460dp`**；
- 移动端由屏幕宽度和 `Dialog` 安全边距约束，不得超出可视区域；
- 不允许普通确认框在桌面端无限拉宽或随长文本铺满屏幕。

固定表单/导入导出类弹窗可使用 `Style.dialogFixedConstraints`（`420dp`）；移动端仍受屏幕宽度约束。

多列选择网格等确认需要更宽内容的中央弹窗，最大宽度可提升到 `560dp`，但必须：

- 在组件处显式声明 `maxWidth: 560`；
- 高度同时限制（例如 `screenHeight * 0.78`）；
- 内容超出时内部滚动；
- 不得把 `560dp` 当作普通确认框默认宽度。

其他大型备份、恢复、日志详情面板已有 `400dp` 上限时保持现有收敛，不得为了“统一”反而扩大。

### 4A.3 高度、滚动与内部布局

- 普通中央弹窗高度随内容收缩，同时不得超过屏幕可用高度与安全边距；
- 正文可能较长时必须 `scrollable: true` 或使用受限高度的滚动容器；
- 操作区必须始终可见，长正文不能把确认/取消按钮挤出屏幕；
- 屏幕键盘弹出时，输入框和确认/取消按钮必须位于键盘上方；不得在外层已避让 `viewInsets` 后让内部 `Scaffold` 再收缩一次；
- 移动端三个操作按钮必须优先同排；使用紧凑按钮样式，避免 `OverflowBar` 因默认 padding 过大逐行右对齐；
- 动作超过三个或文案过长时，应先简化为“更多”或底部动作面板，不得无限堆叠纵向按钮。

### 4A.4 视觉与交互

- 标题、正文、操作按钮颜色跟随 `Theme.of(context)` 与 `ColorScheme`，禁止写死亮色/暗色；
- 标准 `AlertDialog` 使用全局 dialog theme；
- 自定义 `Dialog` 使用 `Style.lgRadius`（16dp）并显式限制最大宽度/高度；
- 主操作使用 `FilledButton` 并放在动作行最右侧；取消使用 `TextButton`；
- 危险操作需要明确文案和二次确认，确认按钮可使用错误色，但不得只靠颜色表达风险；
- 输入框优先 `ClearableTextField`；自动聚焦、提交动作、取消返回值和键盘 `TextInputAction` 必须明确；
- 点击遮罩关闭、系统返回键和取消按钮的语义必须一致；正在进行不可中断操作时应禁用误关闭路径。

## 5. 禁止写法

- 新增页面直接写死 `bottom: 12` 来冒充固定底栏避让；
- 对所有平台统一追加 `+12`；
- 桌面端或悬浮底栏读取固定底栏高度；
- 在独立设置子页使用主栏目动态 `MainBottomBarInsets.contentPadding(context)`；
- 已经使用 `MainBottomBarInsets.of` / `BottomBarContentInsets.of` 后又叠加 `MediaQuery.padding.bottom`；
- 弹窗内部再次加上主页面底栏高度；
- 外层已避让键盘后，内部 `Scaffold` 再按同一 `viewInsets` 收缩；
- 自绘底部拖拽条或另写一套拖拽条尺寸/颜色；
- 短内容弹窗为了凑高度制造空白，或长内容弹窗不封顶、不滚动；
- 可拖拽改高度弹窗不声明 `0.40 / 0.65 / 0.85` 范围，或用拖动手势改变固定高度弹窗高度；
- 误以为固定高度/自适应弹窗不能有拖拽条，强行删除统一手柄；
- 底部弹窗固定按钮被 Home Indicator/系统手势条遮挡，或滚动列表尾部没有避让固定按钮栏；
- 底部弹窗外层已处理底部安全区后，按钮栏或列表再次叠加同一安全区；
- 普通中央确认框在桌面端超过 `460dp` 或铺满窗口；
- 中央弹窗正文溢出、操作按钮被挤出屏幕，或移动端三按钮默认竖排右对齐；
- 底部/中央弹窗内部再次叠加主底栏高度或系统底部安全区；
- 用整屏 `MediaQuery.size.height` 作为内嵌 WebView 高度；
- 为单个页面复制一套局部 inset 常量或 helper。

## 6. 新增/修改页面强制检查清单

- [ ] 页面归类正确：独立路由 / 主 Shell / Hiker 内嵌 / 模块二级底部栏；
- [ ] 使用了表中对应的唯一共享 API；
- [ ] iOS 固定底栏：最后一项完整位于底栏上方；
- [ ] iOS 悬浮底栏：未按固定底栏追加高度；
- [ ] Windows/macOS 桌面端：没有移动底栏高度或多余固定间距；
- [ ] 独立设置路由：桌面与移动端均为标准 12dp；
- [ ] 独立设置页最后一项到列表底部总距离为 12dp，末尾没有额外的 `SizedBox` 或列表项底边距；
- [ ] 固定操作栏页面：内容不会被操作栏或 Home Indicator 遮挡；
- [ ] 内嵌 WebView：可滚到真正底部，末尾无隐藏区域；
- [ ] 底部弹窗拖拽条：复用公共组件，40×4dp、顶部 12dp、手柄到标题 12dp；
- [ ] 底部弹窗：短内容不足 65% 自适应、足够时封顶 65% 并内部滚动；
- [ ] 可拖拽弹窗：初始 0.65、最小 0.40、最大 0.85；可调整高度时拖动手柄才能改变高度；
- [ ] 固定高度/自适应弹窗如保留拖拽条，手柄仅作视觉与下滑关闭提示，不改变高度；
- [ ] 底部固定按钮栏完整位于系统底部安全区上方，不被 Home Indicator/手势条遮挡；
- [ ] 固定按钮覆盖内容时，列表尾部已预留按钮栏总高度 + 标准间距；同一安全区只消费一次；
- [ ] 底部弹窗内部没有重复追加主底栏高度或系统底部安全区；
- [ ] 中央弹窗：标准桌面最大宽度 460dp；固定表单 420dp；多列选择特殊上限 560dp 有明确理由；
- [ ] 中央弹窗：长正文可滚动、操作区始终可见、移动端三按钮同排；
- [ ] 弹窗输入框：键盘弹出后不空白、不二次收缩、操作区可见；
- [ ] 已补对应 Widget/单元测试，或明确列出人工验收步骤。

## 7. 验证与代码入口

全局共享实现：

- `lib/common/widgets/main_bottom_bar_insets.dart`
- `lib/common/widgets/bottom_bar_content_insets.dart`
- `lib/common/widgets/bottom_sheet_drag_handle.dart`
- `lib/common/widgets/adaptive_bottom_sheet_size.dart`
- `lib/common/widgets/resizable_sheet_drag_handle.dart`
- `lib/common/widgets/dialog/`
- `lib/core/theme/style.dart`

Hiker 适配实现：

- `lib/modules/hiker/widgets/hiker_page_insets.dart`
- `lib/modules/hiker/widgets/hiker_list_renderer.dart`
- `lib/modules/hiker/views/hiker_content_page.dart`
- `lib/modules/hiker/widgets/hiker_bottom_sheet.dart`

参考测试：

- `test/modules/hiker/hiker_page_insets_test.dart`
- `test/modules/hiker/hiker_workspace_ui_test.dart`
- `test/modules/hiker/hiker_manual_test.dart`
- `test/modules/hiker/hiker_bottom_sheet_test.dart`
- `test/modules/hiker/hiker_renderer_test.dart`

如果新增页面不属于现有分类，必须先更新本规范，再实现页面；不得绕过规范临时写入局部 padding。
