# 源影海阔小程序接入方案

> 状态：Windows 主链路已实现并通过真实 debug/integration 回归；Apple 后端尚未实机验收。  
> 目标：新增独立「小程序」Tab，完整承接海阔视界标准小程序常用功能，并隔离 T4、播放器、Web Tab 和文件模块的既有行为。  
> 非目标：复刻 Android 私有 Java/.dex/.so、`JavaAdapter`、Chaquopy、X5 像素级视觉和改造包专有 HTML UI。

## 1. 冻结决策

1. 新增独立 Hiker 领域，不复用 T4 的视频源模型和 `ISpiderService`。
2. Android/Windows 使用 `qjs_ultra`，iOS/macOS 使用 `flutter_js` 的 JavaScriptCore 后端。
3. 标准 Hiker 模块系统保持 CommonJS；真实 ES Module 只在需要时通过模块图转换适配 Apple 平台。
4. JS 执行放在专用 worker isolate，Dart 宿主状态长生命周期，每次脚本求值使用干净 JS 全局作用域。
5. 同步海阔 API 通过 worker isolate 到主 isolate 的本地宿主 RPC 实现，不使用普通异步 Future 直接返回。
6. 小程序列表使用 60 单位栅格和独立 Hiker 渲染器，不复用固定三列的 T4 首页。
7. 播放器、图片查看器、WebView、媒体代理和下载服务只通过明确适配层复用，不让 Hiker 页面直接依赖具体实现。
8. 所有新增存储键、路由、Hive 数据与普通 T4 数据隔离。

## 2. 影响边界

### 2.1 只新增，不修改

- T4 的站点、解析器、源切换和缓存模型。
- 首页、分类页、详情页、搜索页的视频数据结构。
- Web Tab 的 DS/WebHome 运行时。
- 现有播放器引擎接口和具体播放器选择。
- 现有网盘、远程媒体、直播和音乐模块。

### 2.2 必要共享改动

只允许以下共享改动，并逐项补测试：

| 位置 | 改动 | 风险 |
|---|---|---|
| `NavigationBarType` | 在枚举末尾追加「小程序」 | 持久化索引迁移 |
| 导航显示顺序 | 将「小程序」默认放在 Web/Browser 附近 | 用户自定义排序合并 |
| `MainController` | 增加 Hiker 全屏状态与 Hiker 返回处理 | Tab 切换、系统返回 |
| `AppPages` | 增加 Hiker 子页面路由 | 路由冲突 |
| `storage_keys.dart` | 增加 Hiker 专属键和 Box 名 | 裸字符串、备份兼容 |
| 媒体代理适配 | 将 Hiker 播放头转为现有数据源 | Header/Cookie 丢失 |

## 3. 用户信息架构

「小程序」Tab 包含四层：

1. 工作区：选择、搜索和切换小程序。
2. 小程序页面：首页、分类、搜索、二级页和普通网页。
3. 专用内容页：视频播放、音乐、文章阅读、图片/漫画查看、内嵌 WebView。
4. 管理页：导入、导出、分组、更新、删除、规则测试和运行诊断。

### 3.1 页面清单

| 页面 | 用途 |
|---|---|
| `HikerWorkspacePage` | Tab 根页面，容纳工作区和小程序内部导航 |
| `HikerAppSwitcherSheet` | 移动端小程序选择器 |
| `HikerLibraryPanel` | 桌面端小程序库 |
| `HikerManagePage` | 全部小程序与分组管理 |
| `HikerImportSheet` | 剪贴板、文件、链接和文本导入 |
| `HikerImportPreviewPage` | 导入前预览、选择、冲突和依赖摘要 |
| `HikerListPage` | 60 栅格主页面和二级页 |
| `HikerArticleReaderPage` | `autoReader`、长文和正文续读 |
| `HikerWebPage` | `webview://`、`x5://`、内嵌网页 |
| `HikerRuleDiagnosticsPage` | 规则测试、日志、能力检测和受限 API 提示 |

## 4. UI 设计

### 4.1 移动端布局

```text
┌─────────────────────────────────────┐
│ [返回] 当前小程序名 / 页面标题  🔍 ↻ ⋮ │
│ 分类 | 地区 | 年份 | 排序 | 更多      │
├─────────────────────────────────────┤
│                                     │
│         Hiker 60 栅格内容            │
│                                     │
│  文本 / 影视卡 / 图片 / 图标 / 按钮   │
│  输入框 / 富文本 / WebView / 视频     │
│                                     │
├─────────────────────────────────────┤
│           源影全局底栏               │
└─────────────────────────────────────┘
```

规则：

- 全局底栏仍由 `MainPage` 管理。
- Hiker 内部页面不使用第二个底部导航。
- 有内部页面时，左上角显示返回。
- 根页面点击小程序名称区域打开 `HikerAppSwitcherSheet`。
- 顶栏下方根据 `header` Item 动态生成筛选标签。
- 内容底部统一扣除全局底栏安全区。
- 加载使用顶部细进度条或内容骨架，不在页面中央制造大幅跳动。

### 4.2 桌面宽屏布局

```text
┌────────源影导航────────┬──────────小程序工作区──────────────┐
│                         │ ┌──────────┬─────────────────────┐ │
│       首页              │ │ 搜索      │ 当前页面标题   🔍 ↻ ⋮ │ │
│       小程序            │ │ 最近/全部 │ 分类标签             │ │
│       直播              │ │ 分组      ├─────────────────────┤ │
│       Web               │ │ 小程序 A  │                     │ │
│       浏览              │ │ 小程序 B  │     60 栅格内容      │ │
│       文件              │ │ 小程序 C  │                     │ │
│       设置              │ │ [+ 导入]  │                     │ │
│                         │ └──────────┴─────────────────────┘ │
└─────────────────────────┴─────────────────────────────────────┘
```

- 宽度 `>= 1000` 时显示左侧 240-280 像素小程序库。
- 宽度不足时退化为单页内容，通过 AppBar 打开小程序选择器。
- 桌面端不使用悬浮大卡片遮挡内容；工作区背景与现有 Material 主题一致。

### 4.3 空状态

无小程序时显示：

- 标题「还没有小程序」。
- 简短说明：支持剪贴板口令、文件、链接和 `.hk小程序.zip`。
- 主按钮「从剪贴板导入」。
- 次按钮「选择文件」「输入链接」。
- 最近使用的小程序为空时不显示。

### 4.4 小程序选择器

移动端底部面板、桌面端左侧库共用同一数据与组件。

结构：

```text
搜索小程序
[最近] [全部] [收藏] [视频] [音乐] [小说] [漫画] [工具]
分组：默认 / 道长 / 自用 / ...
────────────────────────────
[图标] 名称             类型  ★ ⋮
       作者 · 版本 · 分组
────────────────────────────
[导入小程序]
```

交互：

- 单击切换小程序。
- 长按或更多菜单：收藏、移动分组、重命名、导出、分享、更新、删除。
- 下拉刷新订阅。
- 搜索结果高亮标题、作者和分组。

### 4.5 小程序管理页

管理页采用现有列表管理风格：

- 顶栏：搜索、刷新、添加、更多。
- 筛选 Chip：全部、视频、音乐、小说、漫画、工具、其他。
- 分组 Chip：支持横向滚动。
- 列表行：图标、标题、作者、版本、类型、最近使用时间。
- 批量模式：移动分组、导出、分享、更新、删除。
- 删除进入回收站或二次确认，不直接永久删除依赖文件。

更多菜单：

- 从剪贴板导入
- 从文件导入
- 从链接添加
- 新增空规则
- 导出全部
- 备份与恢复
- 运行诊断

### 4.6 导入界面

入口为统一添加面板：

```text
添加小程序
[剪贴板] [文件] [链接] [手动输入]
```

导入预览必须显示：

- 识别类型：单规则、规则数组、订阅、单包、合集包或无法识别。
- 小程序数量。
- 标题列表和类型。
- 同名/同标题冲突。
- 依赖文件、data、data2 文件数量。
- 需要更新、覆盖、跳过或另存为副本的选择。
- 安全告警：路径穿越、超大文件、动态 Java/dex/so。

进度状态：

- 识别。
- 解包。
- 校验。
- 写入规则。
- 恢复依赖。
- 完成/失败摘要。

导入失败不能留下半成品；依赖文件先写入临时目录，全部验证后再原子移动。

### 4.7 内容页

内容页由 `HikerListPage` 渲染：

- 顶栏标题来自 `setPageTitle`、页面名或规则标题。
- 页面图片通过 `setPagePicUrl` 更新。
- `header` 筛选标签固定在列表顶部，可横向滚动。
- 内容主体采用 60 栅格。
- 分页加载显示底部状态，不插入虚假 Item。
- 刷新保留滚动位置，除非 `refreshPage(true)` 明确要求回顶。
- 空结果与解析错误区分展示。

### 4.8 长按菜单

普通条目固定项：

1. 打开链接。
2. 打开网站首页。
3. 下载资源。
4. 批量下载。
5. 连续投屏。
6. 批量投屏。
7. 查看调试数据。
8. 复制链接。

之后追加 `extra.longClick` 中的 Hiker 自定义操作。

`rich_text` 与 `long_text` 使用：

- 自由复制。
- 查看调试数据。

### 4.9 阅读、图片、视频和网页

| 内容 | 页面策略 |
|---|---|
| `rich_text` / `long_text` | 页内渲染；`autoReader` 进入专用阅读页 |
| `pics://` | 复用现有 `GalleryViewer` |
| 直链视频 | 进入现有视频播放器，headers 通过媒体代理传递 |
| `x5_webview_single` | 页内 WebView 槽位；一页最多一个 |
| `video` | 页内视频槽位；与单网页槽位互斥 |
| `webview://` / `x5://` | 独立 Hiker Web 页面 |
| 小说章节流 | 阅读页支持自动续读、滚动追加和返回恢复 |

### 4.10 全屏和返回

- 新增 `isHikerFullscreen`，不和 Web Tab、浏览器全屏状态混用。
- 阅读、漫画和页内视频可进入全屏。
- 系统返回顺序：

```text
退出全屏
→ 关闭 Hiker 弹层
→ Hiker 内部上一页
→ 切回首页
→ 执行全局返回策略
```

- Hiker 内部导航通过 `HikerChrome.backHandler` 暴露给 `MainPage`，避免修改浏览器和 Web Tab 的返回逻辑。

## 5. 60 栅格与 Item 渲染

### 5.1 基础规则

- 总宽固定为 60 单位。
- 竖屏和横屏分别使用对应 span。
- 未知、空、非法 `col_type` 回落 `movie_3`。
- `pic == "*"` 时按 `text_1` 处理。
- 相邻 `flex_button`、`scroll_button` 聚合成按钮组。
- 连续两个 `card_pic_2_2` / `card_pic_2_2_left` 聚合。
- 连续四个以上 `icon_small_3` 使用紧凑样式，span 不变。

### 5.2 视图族

| 族 | col_type |
|---|---|
| 文本 | `text_1`、`text_2`、`text_3`、`text_4`、`text_5`、`text_center_1`、`long_text`、`rich_text`、`avatar`、`text_icon` |
| 影视 | `movie_1`、`movie_2`、`movie_3`、`movie_1_left_pic`、`movie_1_vertical_pic`、`movie_1_vertical_pic_blur`、`movie_3_marquee` |
| 图片 | `pic_1`、`pic_1_full`、`pic_1_center`、`pic_1_card`、`pic_2`、`pic_2_card`、`pic_3`、`pic_3_square` |
| 图标 | 所有 `icon_*` |
| 卡片 | 所有 `card_pic_*` |
| 交互/装饰 | `flex_button`、`scroll_button`、`input`、`line`、`line_blank`、空白块、`header`、`footer` |
| 内嵌 | `x5_webview_single`、`video` |

全部 57 个正式 `col_type` 都必须注册。首版允许视觉细节与海阔不同，但不允许布局错位、点击失效或数据丢失。

### 5.3 文本标记

支持：

- Hiker 中文引号颜色/样式标记。
- 基础 HTML 富文本。
- `<br>`、`<b>`、`<font color>`、`<small>` 和常用内联样式。
- 无法解析的 HTML 回落为纯文本。

## 6. 运行架构

```text
HikerPageController
  → HikerExecutionService
  → HikerRuntimeWorker
       → qjs_ultra 或 flutter_js/JSC
       → 每次执行新建干净全局作用域
       → Hikerurl.js + plugin.js
       → 用户页规则
  → HikerHostBridge
       → HTTP / 文件 / WebView / 存储 / 图标 / 分享
  → HikerExecutionResult
  → HikerPageRenderer
```

### 6.1 Worker 生命周期

- 每个活动 Hiker 工作区最多一个长期 worker。
- Worker 持有宿主会话、任务、监听器、模块缓存和代理注册。
- 每次页面求值、懒解析、代理请求和任务回调创建新的 JS 全局。
- Worker 销毁时清理定时器、监听器、代理、WebView 请求和临时文件。

### 6.2 同步宿主桥

```text
JS 同步 API
  → worker isolate 内注册的宿主函数
  → RawSynchronousSocket
  → 主 isolate 本地 host server
  → Dio/文件/WebView/UI
  → 同步响应
```

要求：

- 仅监听 `127.0.0.1`。
- 使用随机 token 和请求 ID。
- 设置连接、响应和脚本执行超时。
- 页面取消后旧响应不得写回新页面。
- 不把 token、Cookie、鉴权头写日志。

### 6.3 脚本装配

保留海阔前导语义：

- `MY_PRE_LINE`
- `MY_RULE`
- `MY_TICKET`
- `MY_TYPE`
- `MY_URL`
- `MY_HOME`
- `MY_PAGE`
- `MY_PARAMS`
- `CALLBACK_KEY`
- `input`
- 分类、地区、年份、排序变量
- UA 有关变量

执行顺序：

```text
规则前导
→ Hikerurl.js
→ plugin.js
→ 类型和 URL 注入
→ 用户规则
```

API 绑定、注入变量和 plugin 改写必须位于同一作用域对象上，不能放进会遮蔽 `windows.X` 改写的块级词法作用域。

### 6.4 Hikerurl 兼容

内置 `Hikerurl.js` 原件的 `require.eval` 存在参数和局部变量同名问题。发布资产使用带哈希校验的 `hikerurl.compat.js`，仅修复：

```js
id = id || md5(code);
```

禁止顺便重写模块系统。

### 6.5 模块系统

| 形式 | 处理 |
|---|---|
| `requirejs(name)` | Hiker CommonJS 加载器 |
| `require('name')` | `plugin.js` 转 CommonJS 或 URL 模块 |
| `$.require(path, importParam)` | 官方 Hikerurl CommonJS 兼容层 |
| 原生 ESM | Android/Windows 交给 qjs_ultra 模块加载器 |
| Apple ESM | JSC 前进行静态模块图转换 |

Apple ESM 转换要求：

- 识别静态 `import`、`export default`、命名导出和 re-export。
- 解析相对路径。
- 每个模块只执行一次。
- 保留默认导出对象。
- 支持依赖环。
- 转换错误给出模块路径和源码位置。
- 不把对象方法 `import(...)` 误判为 ES Module。

## 7. API 接入范围

所有 159 个 Java 方法及其 175 个可见名都要注册，不能因平台受限而缺失名字。

### 7.1 完整实现

- 结果回传：9 个。
- 列表项操作：7 个。
- URL 与参数：5 个。
- DOM 解析：9 个。
- 存储变量：15 个。
- 加密编码：15 个。
- 文本与文档：5 个。
- JS 环境：2 个。
- 文件能力中不依赖 Android Activity 的部分。
- 网络请求中不依赖 WebView 的部分。

### 7.2 宿主适配实现

- `fetchCodeByWebView`
- `executeWebRule`
- `startProxyServer`
- `registerTask`
- `unRegisterTask`
- `addListener`
- `showLoading`
- `hideLoading`
- `confirm`
- `showSelectOptions`
- `copy`
- `sharePaste`
- `downloadFile`
- `saveImage`
- 二维码与文件分享

### 7.3 可降级实现

- `getIP`：桌面和移动端返回当前 loopback 地址。
- `startProxyServer`：保证本机播放器可访问，不保证其他局域网设备访问。
- `openAppIntent`：只映射到明确的跨平台分享/打开能力。
- `shareDirectory`：用系统文件分享等价实现。
- `buildWebDav`：复用现有 WebDAV 服务。
- `getCurrentActivity`：返回受限宿主对象，不暴露 Android Activity。
- `registerDNS`：登记域名，但 DoH 行为按宿主策略。

### 7.4 明确不支持

- `loadJavaClass`
- `findJavaClass`
- Android `.dex` / `.jar` / `.so`
- Java 小程序源码编译
- `initChaquopy`
- 任意 Java 反射和 `JavaAdapter`
- Android 私有 Activity
- 改造包 `h5`

不支持 API 必须出现在诊断页，并返回用户可以理解的错误，不允许静默成功。

### 7.5 非 JSON-RPC API

以下 API 必须在 JS 兼容层完成：

- `batchExecute`
- `syncExecute`
- `evalPrivateJS`
- `require`
- 所有接收 JS 函数、代码字符串或监听器的 API

它们不能仅通过普通 JSON RPC 传递函数。

## 8. 数据与存储

新增独立 Hive Box：

```text
hiker_rules
hiker_groups
hiker_history
hiker_favorites
hiker_tickets
hiker_subscriptions
hiker_settings
```

规则模型保留原始 JSON：

- 已识别字段提供强类型 getter。
- 未知字段保留在 `raw`，导入导出不能丢失。
- `pages` 保持字符串与解析结果双视图。
- `MY_TICKET` 使用 UUID 到标题的稳定映射。

文件目录：

```text
<app-support>/hiker/
  rules/
  libs/
  data/
  data2/
  cache/
  downloads/
  imports/
  exports/
  temp/
```

所有 Hiker 文件路径和 Android 绝对路径都通过 `HikerPathResolver` 映射；禁止 `..` 穿越沙盒。

## 9. 导入与导出

### 9.1 导入识别顺序

1. 裸规则 JSON。
2. 规则 JSON 数组。
3. `￥home_rule￥` 与 `$home_rule$` 口令。
4. `home_rule_v2`。
5. `rule://`。
6. `.hiker`：先 JSON，后口令。
7. `.hk小程序.zip` / `.hkzip`。
8. `.hk合集.zip` / `.hkpkg`，递归处理。
9. `home_rule_url`。
10. `home_sub` 和 JS 订阅。

### 9.2 单包恢复

```text
rule.json
require.json
libs.zip
data.zip
data2.zip
```

在临时目录完成解包、路径校验、大小限制和 JSON 校验后原子提交。

### 9.3 导出

- 单个 `.hiker`。
- `home_rule_v2` 分享口令。
- 单包 zip。
- 合集 zip。
- 导出字段过滤。
- 依赖和 data 可选打包。

导出后立即重新导入一次作为自动回归。

### 9.4 剪贴板

默认流程：

```text
识别
→ 预览
→ 用户确认
→ 导入
```

设置中可开启「自动识别剪贴板」；关闭时不得后台读取剪贴板。

## 10. 网络、播放和网页

### 10.1 网络

- 复用源影 HTTP 基础设施和证书策略。
- 支持 headers、Cookie、重定向、超时、GBK、gzip/br、二进制响应。
- 记录每个规则的代理映射。
- `withHeaders` 返回 `{body, headers, url, statusCode, error}`。
- 请求取消不能写入旧页面。

### 10.2 播放

```text
Hiker 播放 URL
→ 分离 headers 和修饰符
→ 媒体类型判定
→ 必要时本地代理
→ 源影 DataSource
→ PlPlayerController
```

页面和 Hiker 运行时都不直接依赖具体播放引擎。

### 10.3 WebView

支持：

- 独立网页。
- 单页内嵌网页。
- 执行网页脚本。
- 读取渲染后源码。
- `webview://`、`x5://`、`x5Rule://`、`webRule://`。

不支持 X5 专有对象和 Java 桥；需要时在诊断页标记。

## 11. 生命周期、安全和容错

- JS 单次执行有超时。
- 同步 RPC 有连接和总时长超时。
- 取消页面后 worker 请求带 generation 校验。
- 页面关闭时释放控制器、滚动监听、WebView 和代理。
- 规则标题、分组和文件名校验非法字符。
- zip 解包限制总文件数、单文件大小和总大小。
- 日志不得输出 Cookie、token、密码和完整鉴权头。
- 规则执行失败显示页面级错误，不弹出无限 loading。
- 受限 API 有稳定错误码，UI 可定位到诊断页。

## 12. 实施步骤

每一步完成并通过门禁后才能进入下一步。

### 步骤 0：契约与样本

- [x] 建立 Hiker 规则、页面、Item、执行上下文模型。
- [x] 建立真实模板、订阅和备份规则的只读扫描工具并执行样本回归。
- [x] 识别 Hikerurl 重复 `id` 声明、CommonJS 与 DrpyHiker ESM 语料。
- [x] 引入 Hikerurl 兼容资产与 plugin.js，并建立 SHA-256 哈希门禁。
- [x] 运行 Windows 可执行的模型、口令和样本解析回归。

完成标准：

- 规则字段与页面字段无丢失。
- 导入格式识别覆盖真实样本。
- 两套 DOM 解析器有独立测试计划。

当前验证记录：

- Hiker 模型与导入识别定向测试 17 个，全部通过。
- 内置脚本资产哈希测试 2 个，全部通过。
- 目标文件静态分析无问题。
- 导航、规则存储、导入导出和 Hiker 文件备份定向测试通过。
- 全量 Flutter 测试 103 个通过。
- `tools/ai_check.ps1 -Mode quick` 通过。
- 模板、教学样本、备份规则和 DrpyHiker 扫描：590 个文本文件、5 个 zip、642 条规则、548 个页面、624 条 JS 规则、13 个 ESM import、13 个 ESM export、318 个 require 调用，无解析错误。
- 用户 APK 扫描：225 个文本资源、13 条内嵌规则、40 个页面，检测到 Hikerurl.js 重复 `id` 声明；与既有源码结论一致。
- Hiker 存储初始化失败不会阻断主 App；小程序 Tab 会显示可恢复错误。
- 分享导出已过滤 `storage`、`displayName`、`selected` 等本机字段。
- 2026-12-07 实测 `getPastes` 仅应暴露 3 家：云剪贴板2（NetCut）、云剪贴板6（Bailan）、云剪贴板5（Cmd）。
- NetCut、Bailan、Cmd 三家均完成“最小无害载荷上传 → 云口令生成 → 回读一致”真实验证；NetCut 保持默认。
- 真实 Bailan 样例 `云6oooole/xxxxxx/qx8uq1m5anulgolq` 回读成功并解码为 `道长壁纸` 规则。
- 本地 `teaching/模板小程序` 下 5 个真实 `.hkzip` 已完成导入链路验证。
- Windows 自动化测试 `test/hiker_windows_automation_test.dart` 已覆盖真实模板、备份 JSON/Hiker 文件、模拟剪贴板、10 条云口令和 NetCut 导出回读；测试通过，口令由 `HIKER_CLOUD_TOKENS` 环境变量注入，不落库到产品代码。
- Notes、TxtPad、Hastebin 和 Pastebin 不作为默认可分享目标，避免用户选择到已知失效端点。

Windows 构建补充说明：

- `FormatException: Missing extension byte` 的根因不是目标路径丢扩展，而是 Codex 注入的 `pwsh 7.7` 被 Flutter 批处理优先选中；`shared.bat` 的 `Unblock-File` 输出中文 GBK 错误字节，而 `tool_backend.dart` 强制按 UTF-8 解码。
- 从子进程 PATH 中排除 Codex 自带 PowerShell、让 Flutter 使用系统 `powershell.exe` 后，Windows debug 构建、启动和 integration test 均正常。
- 已实际启动 Windows debug bundle；Dart 代码位于 `data/flutter_assets/kernel_blob.bin`，该文件为 2026-12-07 新版。`yuanying.exe` 的 C++ runner 未改动，因此其时间戳仍可能保持旧值，不能单独用 exe 时间判断业务代码是否更新。

2026-12-07 Windows 真实 integration 验收：

- Windows 系统剪贴板整段多口令预览并一次导入通过。
- 5 个真实本地 `.hkzip` 包导入通过。
- NetCut、Bailan、Cmd 三家云剪贴板均完成“上传 → 云口令 → 回读一致”。
- 用户 10 条云口令去重后 9 个唯一小程序，9/9 首页执行并返回可渲染条目。
- 6 个配置了搜索入口的云端小程序均执行搜索脚本；其中 5 个返回条目，电影先生对测试词正常返回空结果、无执行错误。
- 5 个含 `hiker://page` 二级入口的云端小程序完成二级页执行并返回内容。
- qjs_ultra 最小 JS、同步 HTTP、Hiker 选择器、`setPreResult + setResult`、静态 ESM import/export、内容页渲染、库点击进入均通过。
- 57 个 `col_type` 容器测试通过；175 个 JS API 名注册与唯一性测试通过。
- 主导航“小程序”Tab 的真实 Windows MainPage 集成测试通过。
- `flutter build windows --debug --no-pub` 已通过，debug bundle 和 integration 使用的为同一批 2026-12-07 代码。
- `flutter test --no-pub`：114 项全部通过。
- `tools/ai_check.ps1 -Mode quick`：通过。

### 步骤 1：导航、存储和导入导出

- [x] 追加「小程序」Tab。
- [x] 导航排序、默认页和旧索引迁移测试。
- [x] 新增独立 Hive Box 和存储键。
- [x] 将 Hiker `libs/data/data2` 纳入源影备份与恢复。
- [x] 实现规则库、分组和最近使用。
- [x] 实现剪贴板、文件、链接、zip、合集导入。
- [x] 实现单规则、口令、单包和合集导出后端。

完成标准：

- 新旧导航配置均可启动。
- 导入失败不留半成品。
- 导出后重新导入字段一致。

### 步骤 2：JS 核心

- [x] qjs_ultra worker。
- [ ] JSC 后端接口。
- [x] 同步 host bridge（固定帧协议，不依赖本地 HTTP）。
- [x] Hikerurl/plugin 注入。
- [x] CommonJS、Hiker 页面模块和静态 ESM 转换适配。
- [x] 结果回传、存储、URL、基础网络、基础文件、常用编码和 DOM API。
- [x] 175 个 JS 可见 API 名全部注册；未实现项返回结构化警告，Java/dex/so 明确受限。

完成标准：

- 最小规则可从 `js:` 生成 Item。
- `setPreResult + setResult` 顺序正确。
- 同步 `request` 不阻塞 UI。
- worker 销毁无遗留端口和定时器。

### 步骤 3：内容和页面路由

- [x] 60 栅格布局。
- [x] 57 种 `col_type` 注册。
- [x] 连续按钮组、空值和未知类型兜底。
- [x] header 筛选、搜索、刷新、分页和页面栈。
- [x] 点击、基础长按、`@rule`/`@lazyRule`/`hiker://page` 分发。
- [ ] `extra.longClick` 全量自定义菜单。

完成标准：

- 模板小程序首页可用。
- 分类和搜索可用。
- 二次解析、懒解析和普通子页面可用。

### 步骤 4：常用扩展能力

- [x] 确认、选择、输入、Toast、Loading。
- [x] 图片查看。
- [x] 直链视频/音乐跳转到现有详情播放器，headers 通过媒体代理。
- [x] 长文和富文本。
- [x] 普通 WebView 跳转。
- [ ] WebView 取码和网页规则执行仍受限。
- [x] 下载、复制、文件选择、云分享。
- [ ] 二维码和历史/书签 UI 尚未完整接齐。

完成标准：

- 视频、音乐、小说、漫画、文章和 WebView 主路径均至少一条真实规则通过。

### 步骤 5：Apple 后端与 ESM

- [ ] JSC 专用 worker。
- [ ] 同步 JSC 宿主桥。
- [ ] Apple ESM 模块图转换。
- [ ] macOS 实机编译和运行验证。

完成标准：

- 标准 CommonJS 小程序与 Windows 结果一致。
- Drpy2 静态 ESM 可加载。
- JSC 无模块语法错误导致的整页失败。

### 步骤 6：诊断和可选兼容

- [ ] 规则运行日志。
- [ ] 能力/受限 API 检测。
- [ ] 单页试跑。
- [ ] DrpyHiker 纯 JS 部分评估。
- [ ] Java/.dex/.so 明确阻断。

### 步骤 7：完整回归与交付

- [x] 定向测试。
- [x] 全量单元/组件测试（114 项）。
- [x] Windows debug 运行与 integration test。
- [x] analyzer 棘轮 quick 门禁。
- [x] 双规则文件镜像。
- [ ] Apple 真机回归。
- [ ] 版本发布号变更（未进入 release）。

## 13. 回归测试矩阵

### 13.1 纯逻辑

| 模块 | 覆盖 |
|---|---|
| 导航 | 新枚举追加、排序合并、默认页、旧数据 |
| 存储 | 默认值、旧数据、清空、备份恢复 |
| 导入 | 21 种分享前缀中的小程序相关类型 |
| 导出 | 字段过滤、标题清洗、zip 结构 |
| 路径 | hiker://、file://、Android 绝对路径、穿越攻击 |
| 路由 | scheme 顺序、标签剥离、`@rule`、`#autoPage#` |
| 解析 | CommonParser 与 HtmlParser 分离 |
| 结果 | `setResult` 一次生效、pre/after、错误行号 |
| 模块 | CommonJS、重复加载、ESM 默认/命名/循环依赖 |

### 13.2 原生和运行态

| 能力 | Windows | Android | iOS/macOS |
|---|---|---|---|
| Tab 显示和导航 | debug 验收 | 真机验收 | 真机验收 |
| qjs_ultra | 必测 | 真机必测 | 不适用 |
| flutter_js JSC | 不作为正式后端 | 不适用 | 必测 |
| 同步 HTTP | 必测 | 必测 | 必测 |
| 文件沙盒 | 必测 | 必测 | 必测 |
| WebView | 必测 | 必测 | 必测 |
| 视频 headers | 至少直链 | 必测 | 必测 |
| Gallery | 必测 | 必测 | 必测 |
| 剪贴板 | 必测 | 必测 | 必测 |

### 13.3 真实规则回归

至少准备以下样本：

1. 纯选择器视频小程序。
2. `js:` 首页和二级页。
3. 使用 `require` 的 CommonJS 小程序。
4. 使用 `libs/data/data2` 的 zip 小程序。
5. 使用 `autoPage` 的小程序。
6. 小说或文章阅读小程序。
7. 漫画/图片小程序。
8. 音乐或直播小程序。
9. 使用内嵌 WebView 的小程序。
10. 使用 `startProxyServer` 的播放小程序。

每个样本记录：

- 首页成功。
- 搜索成功。
- 二级页成功。
- 播放/阅读/图片打开成功。
- 无控制台未捕获异常。
- 无无限 loading。

## 14. 对现有功能的回归保护

实现期间必须持续运行：

```powershell
flutter analyze --no-pub <本次改动文件>
flutter test --no-pub <对应测试>
flutter test --no-pub
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode quick
git diff --check
git status --short
```

交付前运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/ai_check.ps1 -Mode full
flutter build windows --debug --no-pub
```

特别关注：

- T4 首页、详情、搜索和播放源切换。
- Web Tab 全屏和返回。
- Browser 返回处理器。
- 全局底栏样式和排序。
- 媒体代理和远程媒体 token。
- 备份与恢复。

## 15. 最终验收标准

满足以下条件才可宣告「海阔小程序常用功能完整接入」：

1. 用户可新增「小程序」Tab，旧导航配置不丢。
2. 可导入、更新、分组、搜索、导出和删除小程序。
3. 剪贴板、文件和链接导入有预览和失败恢复。
4. 标准规则、模板和 zip 包可以完整往返。
5. 首页、分类、搜索、二级页和页面返回闭环。
6. 57 个 `col_type` 均能渲染或安全降级。
7. 结果回传、存储、URL、网络、文件、加密常用 API 可用。
8. 视频、音乐、小说、漫画、图片和 WebView 主路径可用。
9. Windows qjs_ultra 链路实际运行通过。
10. iOS/macOS 未验证前不得宣称 Apple 平台已完成。
11. Java/.dex/.so 等限制有明确 UI 提示和诊断记录。
12. T4、Web Tab、Browser 和播放器现有测试无回退。

## 16. 已知风险

- Apple JSC 的真实同步宿主行为和 worker 生命周期只能在 macOS 验证。
- DrpyHiker 的 Java QuickJS 包装器不能仅靠 ESM 转换解决。
- Hiker 两套 HTML 解析器是最大兼容风险，需要真实样本持续回归。
- `executeWebRule` 和网页取码可能受站点反爬、WebView 内核和 Cookie 行为影响。
- 局域网代理的跨设备访问会受权限、防火墙和平台策略影响。
- 任意第三方规则会持续变化，必须保留规则测试和运行日志。
