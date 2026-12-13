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

## 6. 双引擎兼容门禁

任何涉及以下内容的修改，提交前必须同时验证 `qjs_ultra` 和 `flutter_js`：

- Java shim、CryptoJS、E4X、Web 兼容层
- ESM/CommonJS 转换和脚本预处理
- `setResult`、动作 URL、`require`、`eval`、监听器执行顺序
- Runtime、Host Bridge、解析结果解码

固定契约测试至少覆盖：

- 同一 ES6 语法在两种引擎产生相同结果。
- HTML 选择器 JSON 在两种引擎完全一致。
- `preRule -> home -> detail -> action/listener` 的调用顺序一致。
- 脚本异常、超时和取消不会改变页面状态回滚语义。

Windows 本地执行 Flutter JS 测试时需要把 Debug 目录加入 DLL 搜索路径：

```powershell
$env:PATH = (Resolve-Path build\windows\x64\runner\Debug).Path + ';' + $env:PATH
```

纯 Widget 拆分可以只跑渲染与 Hiker 全量测试，但一旦迁移 Runtime 或 Host Bridge，
双引擎门禁为硬要求。

## 7. 每阶段门禁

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

## 8. 首批建议任务

第一个可执行小批次：

1. 给 `hiker_list_renderer` 增加 `part` 拆分骨架。
2. 迁移 `icon_*`、`line*`、`text_*` 三类组件。
3. 不改 `col_type` 顺序、span、边距、颜色和动作。
4. 跑现有 87 项 renderer 回归和全量 Hiker 测试。

该批次改动可观察、可回滚，并能把渲染器中最常用的组件从巨型文件中剥离出来。

### 当前进度

- `icon_*`、`text_icon` 和 `hiker://images` 内置图标资源已迁至
  `hiker_icon_items.dart`。
- `text_*`、`line`、`line_blank` 和 `lineVisible` 底边已迁至
  `hiker_text_line_items.dart`。
- 两个文件使用 `part` 保持原 library 的私有作用域，调用方、组件顺序和作用域未变。
- `movie_*` 已迁至 `hiker_movie_items.dart`，`picture/card_pic` 已迁至
  `hiker_picture_items.dart`，同样保持原私有作用域。
- 详情头部、可展开简介、浮动分类、轮播等 Native 组件已迁至
  `hiker_native_items.dart`；内嵌 WebView 及其状态类已迁至
  `hiker_web_items.dart`，仍未改变组件构造顺序和运行时入口。
- 通用图片、点击表面、头像和双卡容器已迁至 `hiker_shared_items.dart`；
  按钮组、颜色解析和输入组件已迁至 `hiker_form_items.dart`。
- 单条组件派发、富文本链接提取和长按菜单已迁至 `hiker_grid_item.dart`。
- 新增固定尺寸、固定字体、无网络依赖的 Widget 截图回归：
  `test/modules/hiker/hiker_visual_regression_test.dart`。
- `hiker_list_renderer.dart` 已从约 4,600 行降至 374 行，剩余职责主要为
  类型注册、公共入口和分组策略。
- 当前 renderer 定向测试 87 项、固定截图 2 项、QJS/Flutter JS 双引擎
  契约 17 项均通过；完整 AI 门禁的 344 项全量测试通过。
- Host Bridge 的 MD2/MD5/SHA 摘要、HMAC、PBKDF2 和缓存键纯函数已迁至
  `hiker_host_digest.dart`；`HikerHostBridge` 继续统一负责参数解包和 Hiker
  方法派发，方法名、Base64 协议及错误文本未变。
- 新增 `hiker_host_digest_test.dart`，使用 MD5、SHA、HMAC-SHA256 和
  PBKDF2-SHA1 标准向量固定兼容契约。
- RSA 私钥模型和 DER 读取器已迁至 `hiker_host_crypto.dart`，继续通过
  `part` 保持原私有作用域。
- AES/DES 的 ECB、CBC、CFB、OFB、CTR、GCM、密钥归一化和填充逻辑已迁至
  `HikerHostCryptoTransform`；Bridge 继续负责参数解包和 RSA 分支，当前为
  2,404 行。
- 新增 `hiker_host_crypto_test.dart`，固定 AES-CBC PKCS7、AES-ECB NIST、
  AES-GCM、DES 别名和非法输入错误契约。
- Hiker 百分号/GKB/GB18030 编解码、旧版 DR URL 迁移和首页标题解码已迁至
  `HikerHostStringCodec`，由 `hiker_host_encoding.dart` 承载。
- `hiker://files`、相对路径、Android 公共存储映射、沙盒越界和外部授权
  检查已迁至 `HikerHostPathResolver`。
- 文本/Base64/二进制/Hex 读写、复制、重命名、文件元数据和列表已迁至
  `HikerHostFileService`；下载、图片保存和系统 UI 仍保留在 Bridge。
- Item、临时变量、全局 Map 和 Cookie 状态已迁至 `HikerHostStateStore`，
  静态共享生命周期和 Hive Box 持久化语义保持不变。
- Referer、Header、超时、TLS 握手识别和响应编码解码已迁至
  `HikerHostNetworkCodec`；实际 Dio 请求、重试和网络错误映射未移动。
- 为编码、路径、文件、状态和网络纯函数新增独立回归测试，覆盖正常输入、
  异常输入、沙盒越界、外部授权和编码回退。
- 详情布局标志改为在新页面结果成功应用后切换，加载旧页期间保留原顶部栏，
  避免详情结果返回前提前透明。
- `#gameTheme#` 固定右上角按钮继续只在游戏主题显示，点击改为弹出仅包含
  “退出页面”的海阔式菜单，不再直接退出。

### 后续必要优化实施路线（v2）

优化不以“文件行数下降”为目标。只有同时满足以下至少一项，才进入代码结构调整：

- 同一能力近期需要连续修改两个以上入口，或已经出现重复补丁。
- 当前缺少可靠测试，必须抽离后才能覆盖正常、异常、取消和回退路径。
- 生命周期、协议兼容或安全边界混在一起，导致问题无法局部定位。
- 同类实现已经出现两份以上，继续复制会产生行为漂移。

#### 步骤 0：稳定真机测试基线（已完成）

- 统一 Hive、规则目录和 QJS DLL 的环境发现，减少手工参数和机器差异。
- 修复测试资产漂移，例如把 eval 字符串返回断言改为显式 `setResult`。
- 将外部实时规则检查与确定性行为契约分开报告，避免把网络波动误判为代码回退。
- 风险：低。只改测试支撑和断言，不改产品逻辑。
- 已新增 `integration_test/hiker_real_test_support.dart`，并提供给问题回归、
  加解密工具、用户反馈和 WebView 真机测试复用。
- 验收：Windows 测试可自动定位数据目录，JSON 文件读取链路通过，定向静态
  分析和全量门禁通过。

#### 步骤 1：Host 派发契约清单（已完成）

- 为 `HikerHostBridge` 建立方法名、参数数量、返回值类型和异常语义清单。
- 只增加契约测试，不移动实际网络、UI、下载和媒体实现。
- 风险：低。
- 已新增 `hiker_host_dispatch_contract_test.dart`，通过真实 Socket 帧验证
  状态读写、文件读写、Crypto、动作 URL、未知方法与错误 token。
- 验收：QJS/Flutter JS 双引擎结果一致，Host Socket 派发契约通过。

#### 步骤 2：Host 网络 I/O 边界（已完成）

- 将实际 Dio 请求、Cookie 注入、超时和 TLS 回退组合成独立网络客户端。
- `HikerHostBridge` 继续负责 Hiker 参数解包和结果编码。
- 风险：中。必须用本地 HTTP 服务验证 Referer、UA、Cookie、超时、取消、
  非 2xx、TLS 回退和失败重试。
- 未满足契约测试前，不迁移下载、代理、WebView 和播放能力。
- 已新增 `HikerHostNetworkService`，集中 Dio 请求、Cookie、TLS 回退、虚拟
  URI、响应解码、二进制/Hex 和封装结果；Bridge 当前为 1,803 行。
- 新增本地 HTTP 服务回归，验证请求头、UA、Cookie 回写、响应封装、二进制、
  Hex、虚拟文件、POST 编码和响应正文快照。
- 验收：373 项全量测试通过，QJS/Flutter JS 17 项通过，Windows 核心契约
  18 项通过。

#### 步骤 3：WebView 生命周期分层

- 分离加载状态、Bridge 注入、资源记录、URL 拦截和媒体嗅探。
- 不改变 `InAppWebView` 的身份 key、重建条件、回调顺序和页面 URL 更新顺序。
- 风险：中高。
- 验收：WebView 加载、blockRules、`$$$` Bridge、about:blank、媒体嗅探和
  Windows 截图全部通过；任何顺序变化立即停止。

#### 步骤 4：Runtime 管线

- 仅在源码加载、脚本预处理、执行器和结果解码已经出现重复修改时实施。
- 保留 `HikerRuntimeService.execute/emitListeners` 对外契约。
- 风险：高。每拆一层都必须跑 QJS、Flutter JS、preRule、require、listener、
  输入事件顺序和失败回滚测试。
- 禁止同时修改内容页 Controller。

#### 步骤 5：Content Controller 协作层

- 仅在分页、导航、播放和交互已经出现跨职责修改时实施。
- 先抽纯协调函数，再引入组合对象；Facade 属性和方法保持兼容。
- 风险：高。必须先有页面状态、历史、分页竞态和播放跳转回归。

#### 步骤 6：清理与交付

- 删除已确认无调用的兼容包装和调试遗留，保留行为说明与所有权映射。
- 执行完整全量门禁、Windows debug 构建、真实应用启动和可用真机集成测试。
- 未连接 Android 设备时，必须明确列出 Android WebView、文件权限和路径映射
  仍未覆盖，不能宣称全平台完全通过。

#### 每阶段固定门禁

1. 修改前保存当前定向测试和 `git diff` 基线。
2. 一次只迁移一个行为边界，保持公开 API 和 Facade 不变。
3. 运行格式化和定向 analyzer。
4. 运行对应单测、Renderer/截图、QJS 与 Flutter JS 契约。
5. 运行 `ai_check.ps1 -Mode full` 和 `git diff --check`。
6. 涉及 WebView、启动或平台能力时追加 Windows debug 构建和真机测试。

停止条件：任何 JS 执行顺序、事件队列、Hiker 方法名、动作 URL、组件 key、
InAppWebView 生命周期、页面历史或条目顺序发生变化时，立即停止该阶段并修复，
不继续拆下一层。

### Windows 真机验收记录

- `flutter build windows --debug --no-pub` 和 `flutter run -d windows --no-pub`
  均成功；应用完成 Hiker 站点请求（HTTP 200）、站点切换和媒体代理启动。
- `hiker_visual_fixes_windows_test.dart` 通过，并生成两张视觉截图完成人工检查。
- `hiker_contract_windows_test.dart` 18 项通过，覆盖 QJS、CryptoJS、文件 API、
  WebView Bridge、全局状态、跨规则模块和音频路由。
- `hiker_webview_blocker_windows_test.dart` 3 项通过；为 WebView 加载完成态补充
  零尺寸、忽略指针的状态标记，不参与布局和命中测试。
- 全量门禁 371 项通过。真实规则回归使用自动环境发现后，JSON 文件选择、
  保存、返回和重新读取均已通过；后续失败点变为外部“高清影视”规则当前
  返回空首页。加解密工具测试依赖的“对称加密”分类在当前规则数据中不存在。
  这些记录属于实时规则数据漂移，不再用于判断架构变更有无回退。
