# 海阔小程序兼容层架构优化方案

## 1. 目标与约束

目标不是重写 Hiker 运行时，而是在保持现有规则兼容性和用户可见行为不变的前提下，
降低以下核心模块的耦合和单文件体量：

- 列表组件渲染
- JavaScript 执行管线
- Java/Web/网络能力桥接
- 内容页状态、导航、分页和播放编排

硬约束：

1. 不改变 Hiker 规则协议、URL 格式和已支持的 API 语义。
2. 不在同一阶段同时重构 QuickJS 执行、Java shim 和 UI 渲染。
3. 每次只迁移一个边界，迁移前先有行为测试，迁移后跑 Hiker 定向回归和全量门禁。
4. 优先保留公开类和方法签名，通过 Facade 委托逐步替换内部实现。
5. 不把私有实现直接提升为公共 API；新增内部边界必须有明确职责和调用方向。

## 2. 当前主要风险

### 2.1 超大文件

- `hiker_list_renderer.dart` 约 4,600 行。
- `hiker_host_bridge.dart` 约 2,500 行。
- `hiker_runtime_service.dart` 约 2,470 行。
- `hiker_content_controller.dart` 约 2,280 行。

这些文件同时包含数据结构适配、平台调用、动作派发、状态转换和 Widget 布局，
修改一个组件时容易影响无关能力。

### 2.2 隐式共享状态

页面控制器同时负责历史栈、分页、筛选、输入事件、脚本动作、WebView 和播放跳转。
运行时服务同时负责脚本预处理、上下文注入、API 桥接和结果解析。

### 2.3 本地测试未形成稳定版本资产

当前 `test/` 被 `.gitignore` 整体忽略，单元回归只存在本机。长期维护应另行确认
“稳定测试是否入库”的策略；在策略确认前，不应直接移除该忽略规则。

### 2.4 一次性调试工具污染主仓库

真实 Hive 审计、截图、探针和规则遍历依赖本机环境，不属于长期门禁。此类产物
应只写 `build/` 或系统临时目录，并有明确忽略规则。

## 3. 目标分层

```text
views
  -> controllers
    -> navigation / paging / playback coordinators
      -> runtime facade
        -> source loader
        -> script preprocessor
        -> script executor
        -> result decoder / session registry
          -> host bridge facade
            -> storage / network / file / crypto / web / ui capabilities

widgets facade
  -> component registry
    -> text / image / icon / button / native / web / media item renderers
      -> models + style tokens + generic interactions
```

依赖方向必须单向。组件文件不能反向依赖 Controller；Host capability 不能依赖页面
导航或弹窗。

## 4. 分阶段实施

### 阶段 0：清理与门禁基线

- 删除一次性 probe、diagnostic、screenshot、audit 工具和截图目录。
- 所有截图输出统一写入 `build/hiker-screenshots/`。
- 在 `.gitignore` 增加本地截图目录规则。
- 保留稳定回归集成测试，不删除 `hiker_issue_regression`、WebView、
  rule-edit、management UI 等行为测试。

验收：`git status` 中不再出现本地截图和一次性调试脚本；现有 Hiker 测试保持通过。

### 阶段 1：行为冻结与依赖测绘

- 为每个 Hiker `col_type` 建立渲染契约测试：类型、span、边距、关键子节点和动作。
- 为 URL flags、结果解码、分页、导航和播放动作补特征测试。
- 生成“文件 -> 类 -> 对外调用方”清单，标出可移动的私有类。

建议先只测行为，不改实现。该阶段是后续所有拆分的回滚保护网。

风险：低。  
回滚：删除新增测试即可恢复原状。

### 阶段 2：拆分列表渲染器

第一阶段建议优先做这一项，因为体量最大且边界最容易观察。

建议目录：

```text
lib/modules/hiker/widgets/renderer/
├── hiker_list_renderer.dart        # 公共 Facade 和分组策略
├── component_registry.dart         # col_type -> builder
├── render_context.dart             # onOpen/onInput/navigation 依赖
├── text_items.dart
├── movie_items.dart
├── picture_items.dart
├── icon_items.dart
├── button_items.dart
├── native_items.dart
├── web_items.dart
└── shared/
    ├── hiker_image.dart
    ├── builtin_images.dart
    └── item_interactions.dart
```

为控制第一轮风险，可使用 Dart `part` 保持原有私有作用域不变；边界稳定后再逐步
提升必要的内部共享类型，而不是一开始大规模修改类名和公开 API。

每轮只迁一类组件，例如先迁 icon 与 text，再迁 movie/picture，最后迁 WebView 和
NativeView。组件顺序、span、边距和动作派发保持不变。

风险：中低。  
回滚：Facade 继续保留原入口，单文件迁移可独立回滚。

### 阶段 3：拆分 Host Bridge

保留 `HikerHostBridge` 作为统一派发 Facade，内部按能力拆分：

```text
host/
├── hiker_host_bridge.dart
└── capabilities/
    ├── storage_capability.dart
    ├── network_capability.dart
    ├── file_capability.dart
    ├── crypto_capability.dart
    ├── web_capability.dart
    ├── media_capability.dart
    └── ui_capability.dart
```

先迁纯函数和无状态能力，例如 Base64、摘要、URL 与文件路径；再迁网络、WebView 和
播放等带生命周期的能力。方法名和参数编解码仍由 Facade 统一处理。

风险：中。  
回滚：每个 capability 独立注入，Facade 可切回旧实现。

### 阶段 4：拆分 JavaScript 运行时管线

保留 `HikerRuntimeService` 对外契约，内部拆为：

- `HikerScriptSourceLoader`
- `HikerScriptPreprocessor`
- `HikerScriptExecutor`
- `HikerExecutionResultDecoder`
- `HikerSessionRegistry`

QuickJS/Flutter JS 的差异集中在 Executor 适配层，ESM/E4X/shim 预处理集中在
Preprocessor。禁止在页面 Controller 中加入引擎分支。

风险：中高。  
回滚：Runtime Facade 继续提供原 `execute/emitListeners` 接口，新旧管线可逐步切换。

### 阶段 5：拆分内容页 Controller

按职责拆为：

- `HikerPageStateController`：items、loading、error、title 等响应式状态。
- `HikerNavigationCoordinator`：history、close、back、page switch。
- `HikerPaginationCoordinator`：页码、追加、终止条件和竞态保护。
- `HikerPlaybackCoordinator`：线路、lazyRule、WebView 嗅探和播放跳转。
- `HikerInteractionDispatcher`：input、longClick、动作 URL 和事件串行队列。

HikerContentPage 只依赖 Controller Facade，不直接知道执行细节。

风险：高。  
回滚：先只做组合，不改变执行顺序；Facade 保持现有属性与方法。

## 5. 推荐执行顺序与边界

1. 阶段 0 立即完成。
2. 阶段 1 与阶段 2 的 icon/text 拆分一起做。
3. 每次只迁移一个渲染类别，跑定向测试后合并。
4. Renderer 拆完后再动 Host Bridge。
5. 最后才动 Runtime 和 Content Controller。

不建议先拆 Controller。它跨越异步执行、导航和播放，最容易出现“测试通过但运行态
顺序变化”的问题。

## 6. 每阶段门禁

```powershell
dart format <changed-files>
flutter analyze --no-pub <changed-files>
flutter test --no-pub test/modules/hiker
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode quick
```

跨共享层阶段在合并前执行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode full
git diff --check
```

## 7. 首批建议任务

第一个可执行小批次：

1. 给 `hiker_list_renderer` 增加 `part` 拆分骨架。
2. 迁移 `icon_*`、`line*`、`text_*` 三类组件。
3. 不改 `col_type` 顺序、span、边距、颜色和动作。
4. 跑现有 87 项 renderer 回归和全量 Hiker 测试。

该批次改动可观察、可回滚，并能把渲染器中最常用的组件从巨型文件中剥离出来。
