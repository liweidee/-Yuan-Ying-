# 源影底部留白与安全区全局规范

本文对整个应用生效，覆盖所有模块的页面、滚动列表、内嵌 WebView、底部弹窗和固定底栏，不限于 Hiker 小程序。任何涉及底部 padding、`SafeArea`、系统安全区、主底栏避让或键盘 `viewInsets` 的新增与修改，都必须在编码前完整阅读本文。

## 1. 核心原则

1. 先归类页面，再选择唯一对应的 inset API。
2. 系统安全区、主底栏高度和视觉间距是三份不同数据，禁止混写。
3. 同一份底部遮挡只允许处理一次，禁止外层和内层重复叠加。
4. 所有高度必须来自实际布局或全局共享组件，禁止按整屏高度硬猜。
5. 桌面端没有移动底栏和 iOS Home Indicator 时，不得套用移动端底栏高度或系统安全区；滚动列表仍保留 12dp 纯视觉呼吸间距。
6. 悬浮底栏不占固定内容高度，不得按固定底栏处理。
7. 弹窗、键盘、列表、WebView 各有统一入口，禁止在业务页面复制局部 helper。
8. 页面是否位于主 Tab 必须由主 Shell 的显式作用域声明，禁止通过路由名、`isFirst` 或控制器注册状态猜测。
9. 固定底栏已经覆盖系统底部安全区，安全区只能消费一次；无固定底栏的滚动内容取真实系统安全区与 `12dp` 视觉尾距的较大值，两者不相加。

## 1A. 安全遮挡与滚动视觉尾距

标准视觉间距统一使用 `Style.safeSpace` / `Style.bottomContentSpacing`，值为 `12dp`。

“实际遮挡高度”和“滚动列表尾部留白”是两份数据，禁止用列表尾距代替视口几何计算：

- 实际遮挡：固定底栏为实测总高度（已含系统安全区）；悬浮、隐藏和无固定底栏为真实系统安全区；桌面端为 0。WebView 视口、FAB 和覆盖层只读取该值。
- 滚动尾距：固定底栏为“实测总高度 + 12dp”；无固定底栏为 `max(系统安全区, 12dp)`。桌面端不会凭空增加移动底栏高度，但仍保留 12dp 视觉呼吸间距。

| 滚动内容场景 | Windows/macOS 桌面端 | iOS/Android 移动端 |
|---|---:|---:|
| 无固定底栏（含悬浮底栏、隐藏底栏、独立二级/三级路由） | 12dp | `max(系统底部安全区, 12dp)` |
| 主 Tab 固定底栏 | 按是否实际显示底栏处理 | 底栏实测总高度（已含系统安全区）+ 12dp |
| 模块自带固定底栏 | 底栏实测总高度 + 12dp | 底栏实测总高度（已含系统安全区）+ 12dp |
| `Scaffold.bottomNavigationBar` 固定操作栏 | 12dp | 12dp，操作栏自身消费系统安全区 |
| 覆盖式固定操作栏 | 操作栏基础高度 + 12dp | 操作栏基础高度 + 系统底部安全区 + 12dp |

典型结果：iOS Home Indicator 为 34dp 时最终仍为 34dp，不会变成 46dp；桌面端和系统安全区为 0 的设备为 12dp。

`MainBottomBarInsetsScope` 由 `MainPage` 显式包裹主 Tab 子树：固定底栏记录实测总高度，悬浮底栏和隐藏底栏记录为 0，同时单独提供真实系统底部安全区。独立路由不在该作用域中，因此不会误读主底栏。

## 2. 全局共享入口

| 场景 | 唯一入口 |
|---|---|
| 主 Shell 显式注入主 Tab 底部布局数据 | `MainBottomBarInsetsScope`（仅由 `MainPage` 创建） |
| 主 Tab 可滚动内容 | `MainBottomBarInsets.contentPadding(context)` |
| 独立设置/管理/帮助路由（非主 Shell 页面） | `MainBottomBarInsets.standaloneContentPadding(context)` |
| 主 Tab 中仅需避让底栏本体的 WebView / FAB | `MainBottomBarInsets.of(context)` |
| 需要读取真正固定底栏高度 | `MainBottomBarInsets.fixedBarHeightOf(context)` |
| 主 Shell 内自带第二级底部栏的模块（Emby、Jellyfin、LX、WebDAV 等） | `BottomBarContentInsets(style: ..., child: ...)` 包裹正文，列表用 `BottomBarContentInsets.addToPadding` |
| Hiker 主壳内嵌页面 | `HikerPageInsets.scrollBottom(context)` / `addToPadding` |
| Hiker 内嵌网页视口 | `hikerPageViewportHeight(...)` |
| 小程序短内容底部弹窗 | `showHikerAdaptiveBottomSheet` / `HikerAdaptiveSheet` |
| 小程序可拖拽底部弹窗 | `showHikerDraggableBottomSheet` / `HikerDraggableSheet` |
| 通用弹窗容器 | `lib/common/widgets/` 下现有 dialog/bottom sheet 公共组件 |

禁止为同一语义再新增第二套私有 padding helper。

## 3. 页面分类规则

### 3.1 独立路由页面

由 `Get.to` / `Get.toNamed` 打开、且不属于主 Shell 主 Tab 的设置、关于、帮助、管理、记录等页面，滚动内容底部统一使用：

```dart
MainBottomBarInsets.standaloneContentPadding(context)
```

结果为当前页面的系统底部安全区与 `12dp` 的较大值：

- iOS 通常为 Home Indicator 约 `34dp`，Android 为系统手势条/导航栏实际高度；
- 已有系统安全区时直接使用该值，不再加 `12dp`；
- 桌面端没有移动安全区时仍保留 `12dp` 视觉尾距，不模拟移动底栏遮挡；
- 不读取主底栏高度。

该方法不通过路由名或 `isFirst` 判断页面类型。独立路由没有主 Shell 的 `MainBottomBarInsetsScope`，所以自然只读取系统安全区；不要把 `MainBottomBarInsets.contentPadding(context)` 用在独立路由中，该入口用于存在显式主 Shell 作用域的主 Tab。

不可滚动、由 `Column`/`Wrap` 直接占满页面的独立路由可以使用 `SafeArea(top: false, child: ...)` 保留同一份系统底部安全区；页面主体不要再额外追加底部 padding。

网盘上游 `PageFrame` 默认继续使用底部 `SafeArea`，供登录、验证码、账号和表单等非滚动页面消费安全区。只有已确认由内部列表统一处理尾部 padding 的滚动页面，才允许显式开启 `extendBodyUnderBottomSafeArea: true`（当前用于网盘文件列表和网盘收藏），并由列表使用 `standaloneContentPadding(context)`。不得为了通栏效果全局关闭 `PageFrame` 的底部安全区。

`max(系统安全区, 12dp)` 是最后一项内容到可滚动区域底部的最终可见距离。列表不再在最后一个子项后追加 `SizedBox`、卡片底部 margin 或列表项底 padding；项目间距只能加在“非最后一项”，或由 `ListView.separated` 的 `separatorBuilder` 在项目之间生成。禁止用“列表 padding + 尾部子项间距”叠出多余空白。

页面自带覆盖式固定操作栏/FAB 时：

- 操作栏背景可延伸到底部，但按钮内容使用真实系统底部安全区；
- 滚动列表避让“操作栏基础高度 + 系统底部安全区 + 12dp”；
- 不允许再单独叠加一次 `padding.bottom`，否则会形成双份系统安全区。

若页面使用 `Scaffold.bottomNavigationBar` 布局自己的固定操作栏，Scaffold 已经把正文排到操作栏上方，操作栏自身再通过安全区 padding 覆盖 Home Indicator。此时正文只需 `Style.bottomContentSpacing`（12dp）与操作栏分隔，不得再调用 `standaloneContentPadding(context)`，否则会在操作栏上方重复出现一整份系统安全区。

### 3.2 应用主 Shell 内的模块页面

应用主 Shell 由 `MainPage` 管理全局底栏。模块内部不得再创建第二套全局底部导航。

- 仅需读取全局底栏遮挡：`MainBottomBarInsets.of(context)`；
- 浮在内容之上的操作条、FAB、Toast 等：使用同一实测值，不自行估算；
- 页面内容滚动到末尾：使用 `MainBottomBarInsets.contentPadding(context)`；
- 固定底栏：`固定底栏实测总高度 + 12dp`；
- 悬浮底栏、全屏或隐藏底栏：`max(系统底部安全区, 12dp)`，不再额外加 `12dp`；
- Windows/macOS 桌面主壳：没有实际底栏遮挡，但滚动内容保留 `12dp` 视觉尾距。

首页滚动收齐只属于首页：主 Shell 在首页开启收齐时把注入的固定底栏高度置为 0，滚动内容使用 `max(系统底部安全区, 12dp)`；其他主 Tab 不受该开关影响，仍按实际固定底栏避让。不要把收齐逻辑扩展到非首页。

模块若确实拥有自己的二级底部控制栏，必须用 `BottomBarContentInsets` 包裹正文并通过 `BottomBarContentInsets.addToPadding` 计算滚动底部。固定栏统一为“底栏总高度 + 12dp”；悬浮栏为 `max(系统底部安全区, 12dp)`。`addToPadding` 会替换页面传入的底部 padding，避免调用页再叠加局部尾距。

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

Hiker 页面必须从 `MainBottomBarInsets.systemBottomOf(context)` 读取系统安全区，不能直接使用 `MediaQuery.viewPaddingOf(context).bottom`。`MainPage` 的 `Scaffold` 存在 `bottomNavigationBar` 时会对 body 执行底部 padding 移除；Flutter 会同时把 `viewPadding.bottom` 扣除为 0，即使实际设备仍有 iOS Home Indicator。此时只依赖 `MediaQuery.viewPadding` 会把 iOS 悬浮底栏误算成 `max(0, 12dp) = 12dp`。

| Hiker 场景 | 底部留白 |
|---|---|
| iOS/Android 固定全局底栏 | 实测底栏高度（含系统安全区）+ 12dp |
| iOS/Android 悬浮全局底栏 | `max(系统底部安全区, 12dp)` |
| 小程序二级页/详情页隐藏全局底栏 | `max(系统底部安全区, 12dp)` |
| Windows/macOS 桌面主壳 | 12dp 视觉尾距，无移动安全区 |
| Hiker 固定操作栏且 `extendBody: true` | 操作栏高度 + 系统安全区 + 12dp |
| Hiker 独立非主路由 | `max(系统底部安全区, 12dp)` |

二级页/详情页隐藏全局底栏后，普通列表由 `HikerPageInsets.scrollBottom`
取系统底部安全区与 12dp 的较大值；整页 `x5_webview_single(auto)` 的几何
视口仍按实际遮挡计算，不能把视觉尾距当成系统遮挡。固定主底栏仍按其
实测高度（已含系统安全区）+ 12dp 处理，禁止再叠加一次系统安全区。

### 3.4 内嵌 WebView

WebView 高度必须取当前布局器给出的真实可用高度，禁止直接使用整屏高度。

- 固定底栏：视口高度扣除底栏高度与尾部视觉间距；
- 悬浮底栏/仅系统安全区：只扣除系统安全区；
- 桌面端：按真实约束计算，无额外移动间距；
- `auto` 整页 WebView、普通滚动容器中的 `screen-N`、`100%&&float` WebView 都必须保证滚到内部最大滚动位置时最后一项完整可见；
- 不要同时依赖外层 Flutter 滚动和 iOS 平台视图内部滚动来“凑”最后一段，iOS 平台视图会优先消费手势。

通用 `WebviewPage` 在 iOS 非全屏时需要让网页视口覆盖整个物理屏幕底部，允许页面从 Home Indicator 区域通栏滚动。此时只取消 Flutter 外层对 WebView 视口的底部安全区内缩，并把 `contentInsetAdjustmentBehavior` 显式固定为 `NEVER`，避免平台滚动视图再次自动追加安全区；页面内悬浮资源按钮等交互控件仍必须位于系统安全区上方。Android、桌面端和全屏切换前的既有底部行为不得随之改变。

通用 `WebviewPage` 不调用列表使用的 `contentPadding` / `standaloneContentPadding`，因此不会应用 12dp 最小视觉尾距：

| `WebviewPage` 非全屏 | Windows/macOS 桌面端 | Android | iOS |
|---|---:|---:|---:|
| WebView 视口底部内缩 | 0 | 实际系统底部安全区 | 0（按要求通栏滚到物理底部） |
| 资源 FAB / 覆盖按钮额外避让 | 0 | 实际系统底部安全区 | 实际系统底部安全区 |
| 列表 12dp 最小视觉尾距 | 不适用 | 不适用 | 不适用 |

也就是说，新增的 12dp 只用于 Flutter 原生列表/滚动内容的最后一项留白，不会改变 WebView 视口高度、FAB 定位或底栏背景的延伸范围。壁纸模式下的底栏毛玻璃仍由原 `extendBody`、背景透传和 `BackdropFilter` 负责，不由该视觉尾距控制。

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
- 对所有平台、所有页面类型统一追加 `+12`；
- 独立二级/三级路由固定写 `12dp` 来代替真实系统底部安全区；
- 桌面端或悬浮底栏读取固定底栏高度；
- 在独立设置子页使用主栏目动态 `MainBottomBarInsets.contentPadding(context)`；
- 通过路由名称、`isFirst` 或控制器是否注册来猜页面是否属于主 Shell；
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
- [ ] 主 Tab 固定底栏：最后一项位于底栏总高度 + 12dp 之上；
- [ ] 主 Tab 悬浮/隐藏底栏：滚动尾距为 `max(系统底部安全区, 12dp)`，未额外叠加 12dp；
- [ ] Windows/macOS 桌面端：没有移动底栏或安全区高度，但滚动列表保留 12dp 视觉尾距；
- [ ] 独立设置路由：滚动尾距为 `max(系统底部安全区, 12dp)`；
- [ ] 使用 `Scaffold.bottomNavigationBar` 固定操作栏的页面：正文只保留 12dp 分隔，操作栏自身消费系统安全区；
- [ ] 独立设置页末尾没有额外的 `SizedBox`、卡片 margin 或列表项底 padding；
- [ ] 同一份系统安全区没有被外层 `SafeArea`、`padding.bottom` 和内层 API 重复消费；
- [ ] 首页底栏收齐开关未影响非首页主 Tab；
- [ ] 模块自有底栏：固定样式为实测高度 + 12dp，悬浮样式为 `max(系统底部安全区, 12dp)`；
- [ ] WebView 视口、FAB 等几何避让没有误用列表的最小 12dp 视觉尾距；
- [ ] 固定操作栏页面：内容不会被操作栏或 Home Indicator 遮挡；
- [ ] 内嵌 WebView：可滚到真正底部，末尾无隐藏区域；
- [ ] 通用 `WebviewPage`：仅 iOS 非全屏让视口通栏到底，悬浮交互控件仍在安全区内；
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

- `test/common/widgets/bottom_bar_insets_test.dart`
- `test/modules/main/main_page_insets_test.dart`
- `test/modules/webview/webview_page_insets_test.dart`
- `test/modules/hiker/hiker_page_insets_test.dart`
- `test/modules/hiker/hiker_workspace_ui_test.dart`
- `test/modules/hiker/hiker_manual_test.dart`
- `test/modules/hiker/hiker_bottom_sheet_test.dart`
- `test/modules/hiker/hiker_renderer_test.dart`

如果新增页面不属于现有分类，必须先更新本规范，再实现页面；不得绕过规范临时写入局部 padding。
