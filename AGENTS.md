# 源影（YuanYing）AI 开发铁律

> **双文件约定**：本文件与 `AGENTS.md` 内容逐字一致，`CLAUDE.md` 是唯一源文件。
> 修改规则时只改 `CLAUDE.md`；`.githooks/pre-commit` 会在提交时自动同步 `AGENTS.md`。
> 新环境 clone 后执行一次：`git config core.hooksPath .githooks`。
>
> 本规则移植自 OpenDsPlayer 的 AI 开发铁律，并按源影的真实技术栈、目录和风险面重构。
> DsPlayer 的 `material_ui`、T4 插件、红名单等专属条款不原样套用；应迁移的是
> **单一真源、先读后改、根因修复、渐进验证、机器门禁、禁止回退**这套工作方式。

## 0. 最高原则

1. **先理解，再修改**。先读当前请求涉及的代码、测试、路由、文档和 `git status`，
   不凭文件名猜实现，不凭记忆猜 API。
2. **用户现有改动优先保护**。工作区可能已有未提交改动；不得覆盖、回滚、重排或顺手重构
   与本任务无关的内容。发现冲突时先绕开，必要时向用户说明。
3. **修根因，不修调用点表象**。同一问题出现在多个页面时，优先修共享服务、模型、
   控制器或解析层；禁止在每个调用点复制补丁。
4. **小步实施，从快到慢验证**。静态分析 → 定向测试 → 全量测试 → 运行态验证。
   没有执行过的验证不得写成“已通过”。
5. **行为变化必须有证据**。新增或修改行为要补测试；无法自动测试的 UI、原生、网络或
   设备能力，必须列出明确的人工验收步骤和未覆盖项。
6. **保持现有架构方向**。新代码放在对应领域目录，共享逻辑下沉到共享层；禁止为了省事
   把业务、网络、导航、存储和 UI 混进一个大文件。

## 1. 项目基线

源影是 Flutter 跨平台媒体聚合应用，核心能力包括 T4 源接入、视频/音乐/直播/阅读、
内置浏览器、网盘与远程媒体、多播放内核、手机推送、沙盒与插件中心。

- Flutter 版本：**3.44.1**。`pubspec.yaml` 与环境均按此版本耦合，禁止擅自升级。
- UI 体系：**标准 `package:flutter/material.dart` + Flutter Localizations**。
- 状态与路由：GetX fork；Hive CE；media_kit / FVP / video_player 多内核。
- 主要交付平台：Windows、Android、iOS、macOS。
- 版本唯一来源：`pubspec.yaml` 的 `version`；CI 在构建号上叠加运行号。
- 回复与提交信息默认使用中文；代码标识符、协议字段和日志可保持英文。

不要把 DsPlayer 的 `material_ui` 规则误移植到本项目。源影的 UI 依赖仍是标准 Material；
真正需要遵守的是“统一主题入口、统一设计令牌、不要在页面里另造主题体系”。

## 2. 常用命令

```powershell
# 环境确认
flutter --version

# 只有依赖变化时才解析依赖
flutter pub get

# 格式化本次修改的 Dart 文件
dart format lib/path/file.dart test/path/file_test.dart

# 定向静态门禁：本次改动的 Dart 文件不得新增问题
flutter analyze --no-pub lib/path/file.dart test/path/file_test.dart

# 运行单个定向测试
flutter test --no-pub test/path/file_test.dart

# 全量测试
flutter test --no-pub

# AI 改动面门禁：规则镜像 + analyzer 棘轮 + 受影响测试
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode quick

# 门禁自身自检：绝对路径识别等静态规则
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -SelfTest

# 交付/提交前完整门禁：规则镜像 + 全仓 analyzer 棘轮 + 全量测试
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode full

# 差异卫生
git diff --check
git status --short
```

执行纪律：

- `analyze/test/build` 默认加 `--no-pub`，避免工具偷偷联网解析依赖。
- 依赖确实变化时才显式跑一次 `flutter pub get`，然后重新 analyze/test。
- 仓库存在历史 analyzer 债务，因此门禁采用**只降不升的基线棘轮**：
  `tools/analyzer_baseline.json` 记录当前问题数；新文件必须为零，既有文件不得增加问题。
- 不要为了“一次性清零”而修改无关文件；触碰某文件时只修与任务相关的问题，并优先减少债务。
- 不把 `flutter clean` 当万能排障；它会扩大恢复时间。先看完整错误和依赖方向。
- 不运行 `flutter pub upgrade` 做无关升级；版本变化必须有明确任务理由和回归。
- release 构建不是日常调试手段。只做 UI/逻辑迭代时优先定向测试与 debug 运行。
- 原生、签名、R8、资源压缩、平台生命周期相关问题，才把 release/profile 构建纳入验证。

## 3. AI 标准工作流

### 第一步：建立事实基线

```powershell
git status --short
git diff --stat
git diff -- <相关文件>
```

- 记录已有修改，之后只触达任务需要的文件。
- 阅读与目标直接相关的页面、控制器、服务、模型、路由和测试。
- 复杂功能先读 `docs/` 中对应设计；没有文档时，先确认现有边界再实现。
- 搜索优先使用 `rg` / `rg --files`，不要全仓盲扫构建产物或 `third_party`。

### 第二步：定义最小闭环

在动手前明确四件事：

1. 用户可见结果是什么；
2. 入口、状态流和最终出口在哪里；
3. 哪个共享层是正确修复点；
4. 用什么测试或操作证明修好且没有回退。

如果实现会改变产品行为但需求含糊，先说明假设；若不同选择会造成明显不同的产品或架构结果，
暂停并请用户确认，不要一边猜一边大改。

### 第三步：实现与自测

- 先做最小可验证改动，再补必要抽象。
- 修改共享逻辑时同步检查全部调用方和现有测试。
- 修复并发/生命周期/存储/导航问题时，同时处理失败、取消、重复触发和销毁路径。
- 新增日志只记录排障所需信息，禁止记录 token、密码、Cookie、API Key 或完整鉴权头。
- 非平凡逻辑留下最小可运行测试；测试断言输入输出或状态迁移，不要只断言“没有抛异常”。

### 第四步：渐进验证

按以下顺序执行，失败就当场定位并修复：

1. `dart format` 本次修改文件；
2. 对本次改动的 Dart 文件运行 `flutter analyze --no-pub <files...>`；
3. 定向测试；
4. 改动面测试；
5. 全量测试；
6. 必要时启动 debug 应用做真实交互验证。

### 第五步：交付自审

- 查看 `git diff`，确认没有混入无关格式化、依赖升级、生成文件或用户改动。
- 查看 `git diff --check`，确认没有尾随空格和冲突标记。
- 确认文档、测试、版本和 changelog 是否随行为变化同步。
- 最终回复必须说明改了什么、验证了什么、还剩什么风险；不能只说“已完成”。

## 4. 目录与放置规则

```text
lib/
├── core/          # 常量、路由、主题等全局基础定义
├── modules/       # 按业务域拆分的页面、控制器、服务、模型、组件
├── services/      # 跨模块共享的基础设施与领域服务
├── t4/            # T4 协议、源管理、解析器与运行时适配
├── plugin/        # 播放器及其内部组件
├── common/        # 跨业务复用组件、扩展、类型
├── http/          # HTTP 客户端与拦截器
├── utils/         # 无业务归属的纯工具
└── models/        # 跨模块共享模型
```

- 页面功能：`lib/modules/<域>/views/`
- 状态与业务编排：`lib/modules/<域>/controllers/`
- 域内服务：`lib/modules/<域>/services/`
- 域内模型：`lib/modules/<域>/models/`
- 可复用业务组件：`lib/modules/<域>/widgets/`
- 跨模块共享基础设施：`lib/services/<域>/`
- 可复用纯 UI：`lib/common/widgets/`
- 新路由常量：`lib/core/routes/app_pages.dart`
- 新存储键：`lib/core/constants/storage_keys.dart` 或对应领域键类
- 播放引擎：`lib/plugin/pl_player/engine/`

禁止把新页面直接塞进 `main.dart`、把业务请求塞进 Widget、把 UI 弹窗塞进共享 Service，
也禁止为了绕过循环依赖继续扩大万能工具类。

### 文件体量

- 新 Dart 文件原则上不超过 **1,500 行**；超过时应拆分。
- 既有大文件不加剧：只触达任务相关区域，不借机整体搬移。
- 拆分优先保持公开 API 稳定；先抽组件、模型、纯函数，再动状态边界。
- 禁止用大段复制粘贴“拆文件”；拆分必须让依赖方向更清楚。

## 5. 架构铁律

### 5.1 路由与导航

- 全部命名路由集中在 `AppPages`。
- 新页面必须同时登记路由常量与 `AppPages.routes`，并补最少一条路由/页面冒烟测试。
- 业务控制器和 Service 不应散落硬编码路由字符串；统一引用 `AppPages`。
- 页面返回、替换和清栈要明确语义，避免重复详情页和返回栈污染。

### 5.2 GetX 与状态

- 控制器按页面/业务域负责状态与动作；UI 只订阅展示所需状态。
- 多实例详情按 `tag` 隔离；新增 tag 时保证 `Get.put/find/delete` 生命周期一致。
- `Obx` builder 必须在同步执行段读取一个以上真实 Rx 依赖。
- `ListView.builder` 的 itemBuilder 是惰性回调，不能在回调内部才首次注册依赖；
  在 `Obx` 同步段取快照，再让闭包使用局部值。
- 同一 Rx 对象赋同值可能被相等判断短路；确实需要广播时显式 `refresh()`。
- `ever/once/debounce` worker 必须由创建者保存并在 `dispose` 中释放。
- 禁止新增 `Get.forceAppUpdate()` 或 `performReassemble()`；其全树强制重建会引发卡顿、
  闪烁和低端设备 ANR。需要刷新时使用局部响应式状态或 `Get.appUpdate()`。

### 5.3 播放器

- 页面依赖 `PlPlayerController` / `IPlayerEngine` 抽象，不直接 `is/as` 某个具体引擎做分支。
- 新引擎能力先扩接口和状态契约，再接具体实现；禁止在多个页面分别判断
  FVP / media_kit / video_player。
- 切源、换集、换内核必须清理旧监听、定时器、字幕轨道和临时文件。
- `video_player` 后台播放场景使用 `VideoPlayerOptions(allowBackgroundPlayback: true)`；
  锁屏自动暂停往往不是业务开关问题。
- 全屏进出统一走 `lib/plugin/pl_player/utils/fullscreen.dart` 的封装，
  不散落裸调 `SystemChrome`，避免系统栏状态无法恢复。
- 媒体头、Cookie、Referer 等通过既有数据源机制传递；日志中必须脱敏。

### 5.4 T4、解析与网络

- 源协议差异优先收敛在 `lib/t4/services/`、模型和统一解析层，不在每个页面打补丁。
- 保持对 `ISpiderService`、`SourceManager` 和 T4 数据结构现有契约的兼容。
- 修改 URL 时显式保留原有 query；添加参数前先检查现有 `pwd`、token、UA 等字段。
- 请求失败必须有可理解的错误状态和超时；不要把无限 loading 留给调用方。
- 新增 HTTP 能力优先复用 `lib/http/` 的客户端与拦截器，禁止每个模块另造一套认证和重试。
- 并发请求必须处理竞态：旧请求不得覆盖新站点、新剧集或新搜索词。

### 5.5 手机推送与桌面端

- `PhonePushServer` 只处理 HTTP、静态资源和 token，不依赖 GetX/UI。
- `PushRoutePlanner` 保持同步、无网络、无 UI、无全局可变状态。
- `PushRouteExecutor` 是唯一执行推送导航的位置。
- 手机推送 token、二维码地址和鉴权信息不得写入日志或持久化。
- 桌面真正退出统一走 `DesktopExitCoordinator`；新增常驻服务必须登记清理，
  确保 Node、媒体代理、推送、沙盒、插件中心等子进程释放端口。
- 关闭窗口与“隐藏到托盘”是两个动作；不要绕过 `DesktopCloseCoordinator` 自行 `exit()`。

### 5.6 初始化与生命周期

- `main()` 的初始化顺序是有约束的：桌面单实例锁 → Hive/存储初始化 →
  UI binding → 播放器/窗口/主题 → 路由启动。
- 新增初始化依赖时先确认前置条件，再插入，不把异步初始化塞进 Widget build。
- `StatefulWidget.initState` 启动的定时器、worker、监听器和控制器都必须在 dispose 释放。
- App 生命周期切后台/断开时，需要停止短连接服务、保存进度并释放独占资源；
  常驻播放/下载是否继续必须由现有设置明确控制。

## 6. 数据、安全与兼容

### 6.1 Hive 与设置

- 新存储键一律使用常量，不新增裸字符串；现有散落字面量不得复制扩散。
- 明确数据所属 Box、类型、默认值、清理语义和跨平台 Web 行为。
- Hive 不保留泛型参数；读取 `List`、`Map` 时做受控转换，失败回落默认值。
- 清空功能必须完整删除对应 key；不能让清空后的旧数据在下次启动复活。
- 高频写数据或关键配置变化，必须考虑进程被杀、写盘中断和备份恢复。
- 导入/导出保持版本兼容；新增字段要给旧数据默认值，不因缺字段崩溃。

### 6.2 JSON

- 解析外部响应前先检查类型；`jsonDecode` 失败要捕获 `FormatException` 并有回退。
- 不把 `dynamic` 直接强转成深层业务对象；逐层验证 Map/List/字段类型。
- 同一格式在三个以上位置重复解析时，抽成模型或共享解析函数。
- 序列化敏感字段前先确认用途；导出/日志不得包含密码、token、API Key。

### 6.3 依赖与第三方代码

- 依赖版本变更、`dependency_overrides`、native 工程改动必须有明确任务理由。
- Git 依赖优先钉 tag 或 commit；不要新增浮动分支引用。现有未固定项不顺手改动，
  但新增依赖必须可复现。
- `third_party/` 默认为外部代码；只做任务必需的最小补丁，并在对应变更说明中记录原因。
- 不把本机路径、密钥、签名文件、构建产物、崩溃符号或用户数据提交进仓库。
- 不新增来源不明的 GPL/复制代码；引入代码前确认许可证与仓库政策。

## 7. UI 铁律

- 主题只从 `ThemeUtils` / `Theme.of(context)` 获取；页面不得另造全局 ThemeData。
- 颜色、间距、圆角、动画时长优先复用 `Style`、主题 `ColorScheme` 和现有设计令牌。
- 任何涉及页面布局、滚动列表、底部留白、底栏、系统安全区、内嵌 WebView、底部弹窗、可拖拽弹窗、中央弹窗或键盘避让的改动，开始前必须完整阅读 `docs/BOTTOM-INSET-SPEC.md`，按规范选择唯一对应 API、拖拽条样式、高度比例与中央弹窗最大宽度，并在交付说明中确认检查清单。该规范全局生效，不限于 Hiker 小程序。
- 亮色与暗色、手机与桌面、窄窗与宽屏都要有合理布局，不假设固定宽度。
- 对话框优先复用 `lib/common/widgets/dialog/` 的公共能力；底部面板使用
  `showModalBottomSheet`，不要凭空调用 GetX fork 不支持的 `Get.dialog`。
- 搜索、编辑、可清空输入优先使用 `ClearableTextField`；普通表单输入沿用项目已有风格。
- 禁止新增自写的方向键焦点逃逸逻辑；复用现有 focus/shortcuts 组件。
- `showDialog` 返回的 controller 不得在 `await` 返回后立即强制 dispose 而动画仍在引用；
  此类生命周期问题需补回归测试或明确注释。
- 多色 `Gradient.linear` 必须显式给出匹配数量的 `stops`，避免整帧透明/空白。
- 用户可见文案使用中文；错误提示说明用户下一步能做什么，不暴露堆栈和密钥。
- Flutter 3.44.1 Windows 下，禁止在 `ExcludeSemantics` 子树中创建 Material
  Tooltip，或其它会建立 traversal parent/child 关系的 OverlayPortal，包括
  `StableControlSemantics` 默认排除的子树、音乐悬浮播放条和持久全局 Overlay。
  `Tooltip(excludeFromSemantics: true)` 仍会创建 OverlayPortal，不能规避 AXTree
  报错。`StableControlSemantics` 的固定标签不是视觉 Tooltip。确需悬停提示时，
  必须使用不创建 OverlayPortal 的方案，或将 Tooltip 移到排除边界之外。修改任何
  Tooltip、Semantics、ExcludeSemantics、OverlayPortal 或全局播放覆盖层前，必须完整阅读
  `docs/ACCEPTANCE-CRITERIA.md` 第 1 节。
- Flutter 3.44.1 下不要笼统禁用 Material `Slider`/`OverlayPortal`，也不要把该问题
  当成仅 Windows 或必然闪退：只有无障碍语义桥激活，且 traversal parent 被临时跳过
  而 overlay child 仍被序列化时才产生孤立节点。它对普通视觉操作通常不直接造成
  业务崩溃，但会冻结/清空无障碍语义树，严重影响读屏与 UI Automation，验收仍要求
  错误数为 0。上游确认 Windows、macOS、iOS 受影响；Android/Web/Linux 未列入该
  问题影响范围，但不得宣称绝对安全。以下任一情况禁止直接使用原生 Slider：被 push
  路由/Dialog/Overlay 首帧创建（包括仅用 `Transform` 移出屏幕但仍 build 的隐藏栏）；
  位于 `ExcludeSemantics`/`StableControlSemantics`/`AnimatedOpacity(0)`/`Offstage`/
  隐藏折叠语义子树；位于持久全局 Overlay、悬浮播放条、跨路由播放层或 anchor 可能被
  移除/合并的滚动与动态区域；真机日志已报错。命中时必须延迟构建、真正移出语义构建
  或改用 `StableSlider`；普通稳定语义页面及转场结束后才打开的弹窗可继续使用原生
  Slider，不要全仓替换。漫画页原生 Slider 实测不报错只说明本次未命中触发条件，
  不能据此否定小说页触发点或推广为全局安全。修改或排查前完整阅读
  `docs/ACCEPTANCE-CRITERIA.md` 第 1 节与 `docs/WINDOWS-AXTREE-OVERLAYPORTAL.md`。

## 8. 验证与测试

### 8.1 测试要求

- 新增/修改业务行为必须有测试，放在与代码域对应的 `test/modules/...`、
  `test/services/...`、`test/t4/...` 等目录。
- 测试优先覆盖：正常输入、空输入、异常输入、取消/超时、重复触发、状态回退。
- 存储/文件测试必须使用临时目录并在结束清理；测试不得依赖真实账号、网络或固定端口。
- 流式/异步测试必须等待确定信号，禁止用长时间 `sleep` 掩盖竞态。
- 修复 bug 先尽量补能复现的失败测试，再改实现。
- 不允许删除、跳过或弱化现有测试来换取“通过”。确实失效的测试必须解释原因并替换。

### 8.2 改动面验证

`tools/ai_check.ps1 -Mode quick` 会：

- 校验 `CLAUDE.md` 与 `AGENTS.md` 完全一致；
- 校验 Flutter 版本为 3.44.1；
- 检查新增文件的体量与新增代码中的明确禁用项；
- 对改动文件运行 analyzer，并与 `tools/analyzer_baseline.json` 比较，
  禁止新增问题；
- 根据改动路径优先运行对应模块测试。

改动面测试是最低保护，不等于全量覆盖。跨层公共模块、主题、路由、存储或全局初始化改动，
最终仍应以 `-Mode full` 的全仓 analyzer 棘轮 + 全量测试为准。

### 8.3 运行态验收

- 纯逻辑：定向测试足够。
- UI 交互：至少启动 Windows debug 或目标设备 debug 验证主路径、返回路径和空态。
- 热重载可用于文案/方法体；改 `State` 树结构、初始化、路由、全局状态后使用 hot restart。
- 改 pubspec、原生插件、Manifest/Plist、Gradle/CMake 后热重载无效，必须重新构建运行。
- 多设备时所有 `adb` 命令显式 `-s <serial>`。
- 视频解码、后台播放、画中画、投屏、手机推送、桌面托盘等平台能力，模拟器通过不等于真机通过。
- 涉及 Tooltip、`StableControlSemantics`、`ExcludeSemantics`、OverlayPortal、
  全局播放覆盖层或跨路由持久 Overlay 时，必须在全新 Windows debug 进程中实际
  执行鼠标进入/停留/离开及相邻按钮切换，并检索完整日志。验收硬标准为
  `Failed to update ui::AXTree` 数量为 0；出现一次即失败，不能以静态分析通过、
  Widget 测试通过或其他页面没有报错代替。具体步骤见
  `docs/ACCEPTANCE-CRITERIA.md` 第 1.5 节。
- Windows 上涉及 `flutter_js` / CatVod 的测试需要 `quickjs_c_bridge.dll`。
  `tools/ai_check.ps1` 会自动把 `build/windows/x64/runner/Debug` 加入 DLL 搜索路径；
  干净环境先执行一次 `flutter build windows --debug --no-pub`。

## 9. 门禁与提交

### 9.1 双文件镜像

- `CLAUDE.md` 是唯一真源，`AGENTS.md` 必须逐字一致。
- 禁止直接修改 `AGENTS.md`。
- 启用钩子后，提交会拒绝“只改 AGENTS 未改 CLAUDE”的情况，并自动从 CLAUDE 同步镜像。
- 任何工具或代理发现两文件不一致，都应先恢复镜像再继续交付。

### 9.2 提交前门禁

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode full
git diff --check
git status --short
git diff --stat
```

硬要求：

- 本次新增代码必须零 analyzer 问题；既有文件不得高于棘轮基线；
- `-Mode full` 必须确认全仓 analyzer 基线没有上升；
- 全量测试必须通过，且不能通过删除/跳过测试减少测试面；
- 双文件镜像必须一致；
- 差异中不得含密钥、本机路径、构建产物或无关用户改动；
- 未执行的门禁不能声称通过。

`git commit --no-verify` 仅限钩子自身故障或 analyzer 工具误报等极端情况，并必须在结果中说明。

### 9.3 Git 操作

- 用户未要求提交时，AI 默认只修改工作区，不自行 commit/push。
- 提交信息使用中文，清楚表达用户可见变化；禁止 `update`、`fix bug` 等空泛信息。
- 分批提交前先看暂存区；`git commit -- <path>` 不会排除其他已暂存文件。
- 禁止 `git reset --hard`、强制回滚用户改动或用 `checkout --` 清理未知差异。

## 10. 禁止清单

- 不读代码就直接大范围改写。
- 为过测试删除断言、跳过测试或吞掉异常。
- 在页面/调用点复制补丁，而绕过共享层根因。
- 新增 `Get.forceAppUpdate()`、`performReassemble()`。
- 新代码散落裸 Hive key、硬编码路由或本机绝对路径。
- Service 层直接弹窗、导航或依赖具体页面。
- 页面直接依赖具体播放器引擎实现。
- 日志输出 token、密码、Cookie、API Key、完整鉴权头。
- 无理由升级 Flutter/依赖或修改 `pubspec.lock`。
- 改 `android/`、`ios/`、`macos/`、`windows/`、`third_party/` 而不说明原因和验证方式。
- 直接改 `AGENTS.md` 作为规则真源。
- 未验证就宣称完成，或把用户已有改动算作本次成果。

## 11. 完成定义

一个 AI 开发任务只有同时满足以下条件才算完成：

1. 用户目标已落地，主入口、错误路径和返回路径闭合；
2. 修改位于正确层级，没有无关扩散；
3. 新增/修改行为有对应测试或清晰的人工验收说明；
4. 改动文件和新增文件未使 analyzer 棘轮上升；
5. 定向测试通过，交付前全量测试通过；
6. `CLAUDE.md` / `AGENTS.md` 一致；
7. 文档随行为更新，版本随发布更新；
8. 最终说明列出实际执行的命令、结果和剩余风险。
