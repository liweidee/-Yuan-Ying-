# 源影海阔小程序接入方案

> 状态：Windows 主链路已实现并通过真实 debug/integration 回归；Apple 后端尚未实机验收。  
> 目标：新增独立「小程序」Tab，完整承接海阔视界标准小程序常用功能，并隔离 T4、播放器、Web Tab 和文件模块的既有行为。  
> 非目标：复刻 Android 私有 Java/.dex/.so、`JavaAdapter`、Chaquopy、X5 像素级视觉和改造包专有 HTML UI。
> 兼容策略：为常见 Rhino 规则提供 `java`/`javax` 命名空间的宿主实现子集，不加载任意 Android Java 类。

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
- 内容底部留白统一遵循 `docs/BOTTOM-INSET-SPEC.md`：主壳内嵌页面按固定底栏/悬浮底栏/桌面端分类处理，独立设置类路由固定 `12dp`。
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
| 直链视频 / `x5Play://` | 支持多线路、逐线路 headers，并进入现有视频播放器 |
| `x5_webview_single` | 页内 WebView 槽位；注入 `fba` / `fy_bridge_app` 播放与导航桥 |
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
- 每条结果优先使用自身 `col_type`；缺失时继承当前 PageRule/Rule 的
  `col_type`，最后才回落 `movie_3`。
- 未知、非法 `col_type` 回落 `movie_3`。
- `pic == "*"` 时按 `text_1` 处理。
- `extra` 同时接受对象和 JSON 字符串。
- 图片字段优先级为 `img > pic > pic_url`。
- 每种组件应用官方 `leftRight` 左右边距。
- 相邻 `flex_button`、`scroll_button` 聚合成按钮组。
- 连续两个 `card_pic_2_2` / `card_pic_2_2_left` 聚合为一个半宽单元，
  单元内部上下排列两张卡片。
- 连续四个以上 `icon_small_3` 使用紧凑样式，span 不变。
- 不再根据“第1集”“线路1”等标题正则改写组件或列宽。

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

全部 57 个正式 `col_type` 都必须注册，并按照 883 的 Holder 结构、默认对齐、
图文方向、图片裁切方式、聚合规则和 Extra 语义渲染。

### 5.3 文本标记

普通 `title` / `desc` 遵循 883 的 `TextViewUtils.setSpanText`：

- 含 `““红字””` 时解析为红色 `#FF0000`。
- 含 `‘‘橙字’’` 时解析为橙色 `#F0983C`。
- 不含中文引号颜色标记时按纯文本直出，HTML 标签原样显示。
- `rich_text`、`long_text` 独立进行真正的 HTML 富文本解析。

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

所有 `JSEngine @JSAnnotation` 方法及当前 176 个可见名都要注册，不能因平台受限而缺失名字。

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
- `startProxyServer`：无脚本时直连/HLS 转发；有脚本时每个代理请求进入当前规则 JS 作用域，读取 `MY_PARAMS/input` 并支持 `{statusCode, headers, body}`。
- `registerTask`
- `unRegisterTask`
- `addListener`
- `onRefresh` / `onClose` 页面事件派发与页面关闭清理
- `showLoading`
- `hideLoading`
- `confirm`
- `showSelectOptions`
- `copy`
- `sharePaste`
- `downloadFile`
- `saveImage`
- `createQRCode` / `createQRCodeToFile`
- `getPrivateJS` / `evalPrivateJS`
- `fetchCache` / `requireCache` / `cacheM3u8` / `fixM3u8` / `deleteCache`
- `shareDirectory`：一级文件合集打包并调用系统分享
- `x5_webview_single`：在内容页内嵌 WebView，保留请求头和加载状态

### 7.3 可降级实现

- `getIP`：桌面和移动端返回当前 loopback 地址。
- `startProxyServer`：保证本机播放器可访问，不保证其他局域网设备访问。
- `openAppIntent`：只映射到明确的跨平台分享/打开能力。
- `shareDirectory`：用系统文件分享等价实现。
- `buildWebDav`：复用现有 WebDAV 服务。
- `getCurrentActivity`：返回受限宿主对象，不暴露 Android Activity。
- `registerDNS`：登记域名，但 DoH 行为按宿主策略。
- Rhino 风格 `java`/`javax`：提供 `MessageDigest`、`SecureRandom`、AES/RSA `Cipher`、`ByteArrayOutputStream`、`ByteBuffer`、`java.net.URL` 同步请求、`android.util.Base64` 和 UTF-8 `java.lang.String` 的兼容子集。加密与同步 HTTP 通过宿主桥完成，字节数组在 JS 中使用普通数字数组表示。

### 7.4 明确不支持

- `loadJavaClass`
- `findJavaClass`
- Android `.dex` / `.jar` / `.so`
- Java 小程序源码编译
- `initChaquopy`
- 任意 Java 反射和 `JavaAdapter`
- 加载任意 Android framework 类、Activity、Binder、第三方 Java 库或 Java 原生回调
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

`@lazyRule` 播放解析失败时按海阔 883 的行为继续网页嗅探，而不是直接停在网页：

```text
lazy 返回 toast
→ 从 extra.url / page params / hiker://...##http... 提取真实网页
→ 隐藏 WebView 拦截资源、XHR、Fetch，并扫描 video/source
→ 按 m3u8/mpd/mp4/flv 等优先级选择媒体
→ 合并请求头与 Referer
→ 进入源影播放器
→ 隐藏 WebView 未命中时保留可见 WebView，并继续在页面内嗅探
→ 可见 WebView 命中后自动进入播放器
```

本地隐藏 WebView 嗅探超时为 12 秒；超时或页面无媒体时显示原网页，不伪造
`target`、`undefined` 等地址。`fba.playVideos`、网页请求头和媒体地址仍经过现有
媒体代理与播放器适配层。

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
- 57 个 `col_type` 容器测试通过；176 个 JS API 名注册与唯一性测试通过。
- 主导航“小程序”Tab 的真实 Windows MainPage 集成测试通过。
- `flutter build windows --debug --no-pub` 已通过，debug bundle 和 integration 使用的为同一批 2026-12-07 代码。
- `flutter test --no-pub`：114 项全部通过。
- `tools/ai_check.ps1 -Mode quick`：通过。

2026-12-08 Windows 真实 integration 增补验收：

- `hiker_windows_real_test.dart` 共 29 项全部通过。
- 系统剪贴板整段 10 条口令预览、导入、9 个唯一规则落库通过。
- 5 个真实本地 `.hkzip`、三家云剪贴板上传回读继续通过。
- 9 个唯一云端小程序首页全部返回条目；6 个搜索入口无脚本错误；5 个 `hiker://page` 二级页返回内容。
- qjs_ultra 新能力通过：`saveImage`、二维码弹窗/文件、`getPrivateJS/evalPrivateJS`、`toCorrectJSONString`、结果回调、批处理、ESM。
- WebView 新能力通过：`fetchCodeByWebView`、同步 `executeWebRule`、`x5_webview_single` 页内加载，以及 `fba.playVideos` 返回播放器。
- 普通 WebView 类型通过点击进入并复用现有 `WebviewPage`，不是独立仿制页面。
- 2026-12-08 Windows 真机回归：隐藏 WebView 可从动态 `<video>` 页面嗅探 m3u8/请求头；可见兜底 WebView 命中媒体后会自动进入播放器路由，两条用例均通过。
- 2026-12-10 Windows debug 增补：内嵌 Hiker WebView 已建立会话级
  `url -> headers` 注册表，页面桥的 `getUrls/getHeaderUrl/getRequestHeaders0`、
  `requestAsync`、`getNetworkRecords` 已在真实 WebView 中贯通；自动嗅探播放会把
  逐线路 Headers 交给现有播放器。页面缓存、续读、历史和播放器标记仍未接入，
  边界见 `docs/HIKER-WEBVIEW-BRIDGE-FEATURE-MATRIX.md`。
- 本地 `type=news` 资讯规则完成首页、搜索、二级富文本正文全链路；多节点 DOM 解析正确。
- GBK 响应和“UTF-8 正文误报 GBK”均完成真实网络兼容测试；旧道长域名自动迁移到新镜像。
- CommonJS `module.exports` 远程依赖、`getResCode()` 自动预取和大响应同步帧通过。
- 缓存与播放链通过：`fetchCache`、`requireCache`、`cacheM3u8`、`fixM3u8`、`deleteCache`、直连代理和自定义 JS 代理。
- 页面会话能力通过：`addListener(onRefresh/onClose)`、`registerTask/unRegisterTask`、关闭后任务清理、`extra.longClick`。
- 原地交互通过：`refreshPage()` 重新执行当前详情规则，线路切换、筛选、收藏和简介展开不再错误返回首页。
- 详情播放通过：4K河豚、片帝4K、热播4K 均完成“首页 → 详情 → 选集 → 播放器”链路；红果后端取址失效时自动降级到原站网页播放。
- 采样全量审计通过：17 个实际导入规则、682 个首页条目、220 个代表性动作，210 个正常完成、7 个内嵌 WebView 实际加载、3 个分页正常终止，0 timeout、0 action error、0 WebView error。
- 2026-12-08 第二批增量导入通过：16 个入口新增 14 条规则，2 条同名规则按 `skip` 策略保持不变；规则库从 17 条增至 31 条。新增规则采样审计共 344 个首页条目、70 个代表动作，0 timeout、0 action error、0 WebView error。
- Windows 本地媒体兼容层通过：`FileScannerKt.loadMusicFiles/loadVideoFiles` 只扫描用户 Music、Videos、Downloads 与 Hiker 下载目录；无媒体时返回空文件夹而不是 JS 异常。
- 海阔 hash 查询参数通过：`hiker://page/er#immersiveTheme#?u=...` 的 `getParam("u")` 与本地生成规则详情页均可用。
- 详情布局通过真实截图验收：进入详情自动回到顶部，4K 头图使用暗色信息卡，红果详情封面限高并重排标题/简介/选集。
- `shareDirectory` 通过 JS API 生成 `.hk合集.zip` 并校验一级文件内容；自动化测试不弹出系统分享面板，系统分享调用由 `share_plus` 承接，桌面分享面板仍需人工验收。
- `flutter test --no-pub`：135 项全部通过。
- `app_hiker_tab_test.dart`：Windows 主导航小程序 Tab 集成测试通过。
- `tools/ai_check.ps1 -Mode full`：通过。
- `flutter build windows --debug --no-pub`：通过。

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
- [x] 二维码、私有脚本、缓存依赖、HLS 缓存、页面监听和周期任务。
- [x] 自定义 JS 代理、内嵌 WebView 和目录合集分享。
- [x] 176 个 JS 可见 API 名全部注册；未实现项返回结构化警告，Java/dex/so 明确受限。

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
- [x] 点击、长按菜单/`extra.longClick`、`@rule`/`@lazyRule`/`hiker://page` 分发。
- [x] `extra.longClick` 自定义动作菜单。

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
- [x] WebView 取码和同步网页规则执行。
- [x] 下载、复制、文件选择、云分享。
- [x] 二维码弹窗、二维码文件、内嵌 WebView 和目录合集分享。
- [ ] 独立小说自动续读页；当前长文可阅读和分页，但 `autoReader` 专用阅读体验尚未等价。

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
- [x] 全量单元/组件测试（123 项）。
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

### 13.4 本地全量审计（已退役）

开发阶段曾使用一次性的规则遍历、按钮动作和截图审计定位兼容差异。该类脚本
依赖本机 Hive、截图和调试入口，不适合作为长期仓库门禁，现已清理。长期保留的
是可在固定数据下重复运行的单元测试和定向 Windows 集成测试。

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
11. 常见 Rhino `java`/`javax` 子集可用；任意 Java/.dex/.so 的限制有明确 UI 提示和诊断记录。
12. T4、Web Tab、Browser 和播放器现有测试无回退。

## 16. 已知风险

- Apple JSC 的真实同步宿主行为和 worker 生命周期只能在 macOS 验证。
- DrpyHiker 的 Java QuickJS 包装器不能仅靠 ESM 转换解决。
- Hiker 两套 HTML 解析器是最大兼容风险，需要真实样本持续回归。
- `executeWebRule` 和网页取码可能受站点反爬、WebView 内核和 Cookie 行为影响。
- 局域网代理的跨设备访问会受权限、防火墙和平台策略影响。
- `shareDirectory` 最终系统分享面板属于平台 UI；自动化只验证 API 调用和合集包内容，桌面分享面板仍需人工点击验收。
- `x5_webview_single` 与 883 的 `video` 共用页内 WebView 槽位；Windows 使用
  WebView2 等价实现，不提供腾讯 X5 商业内核的逐字节相同行为。
- `autoReader` 专用分章阅读体验尚未等价实现；普通长文、富文本和手动分页可用。
- 本地资讯能力已由确定性 `type=news` 样本覆盖；旧备份「今日热榜」依赖早期 Drpy `preRule` 全局模板注入模型，迁移域名和编码兼容后仍会明确报模块缺失，不能当作普通内容脚本无条件执行。
- `startQRScanPage`、Android `openAppIntent`、任意 Java/.dex/.jar/.so、JavaAdapter 和 Android Activity 反射不支持；`java_shim.js` 只覆盖规则中常见的加密、同步 HTTP 和字节流模式。
- 任意第三方规则会持续变化，必须保留规则测试和运行日志。
- 带 WebView 兜底的书籍或播放解析可能经历站点超时后再嗅探，Windows 自动
  审计单项默认等待 120 秒；结果和耗时都会写入报告。
- Windows 测试 Hiker 时必须传入 qjs_ultra 插件的 `quickjs_bridge.dll`。
  `quickjs_c_bridge.dll` 是 `flutter_js`/CatVod 的动态库，不能传给
  `HIKER_QJS_LIB`；两者导出符号不同，用错会报缺少 `qjs_new_runtime`。

## 17. 8.83 组件/API 对齐补充（2026-12-08）

本轮按官方 `ArticleColTypeEnum`、`JSEngine`、`JsBridgeHolder` 和
`hiker-miniapp-spec-main/data` 再次对账，并补齐以下行为：

- 57 个 `col_type` 名称保持完整；`getColTypes()` 只返回官方 55 个可枚举项，
  排除 `header` / `footer`。
- `movie_3_marquee` 横屏跨度修正为 `10`。
- 增加 `card_pic_2_2` / `card_pic_2_2_left` 连续双项聚合，以及
  `icon_small_3` 连续至少 4 项时的高密度布局。
- `header` 超过 8 项时提供三列展开列表；普通筛选仍保留横向滚动。
- 补齐 `X5Extra`、`InputExtra`、富文本 `textSize/lineSpacing/tc` 和
  `BaseExtra` 常用字段的读取。
- 修正 `MY_UA` 为 `{mobileUa, pcUa}`，补齐 `MY_DIR`、`MY_NAME`、
  `MY_INDEX`、`FROM_HISTORY`；`MY_TICKET` 改为稳定 UUID 身份值。
- 修正 `refresh` 别名指向 `setPageReverse`，`fcbw`/`ewr` 分别路由到
  `fetchCodeByWebView`/`executeWebRule`。
- 补 `decodeStr`、`encodeStr`、AES/RSA 常用模式、XPath 常用表达式、
  EPUB 元数据/目录/正文、`png2Ts`、网络可达检测和 CryptoJS 兼容源码。
- `getVar/getMyVar` 改为进程内变量，符合官方“不持久化”语义。
- `fy_bridge_app`/`fba` 增加同步 `fetch/request`、变量、Cookie、DOM、
  懒解析、URL 收集、内部 JS、刷新、返回、日志和第三方打开等桥方法。
- `type=read` 只作为小程序分类标识，章节目录、正文和后续交互继续使用 Hiker
  自身详情组件与规则执行，不跳转源影通用小说详情。音频链接仍构造播放列表并
  进入现有音乐详情。
- 主运行时的 156 个 `@JSAnnotation` 公开方法全部覆盖，并额外保留 20 个官方
  兼容别名，共导出 176 个 API 名；补充 `isShorthand` 的类型安全行为。
- WebView 的 `fy_bridge_app` / `fba` 按 883 `VideoInterface` 完整注册 72 个
  方法。常用存储、复制、Base64、嗅探、提示和媒体识别直接实现，其余方法统一
  转发宿主并安全降级，避免网页脚本因方法缺失直接报 `not a function`。

仍明确属于平台限制的能力：任意 Java/.dex/.jar/.so、Android Activity/Intent
私有对象、Chaquopy、系统扫码页和完全等价的 X5 商业内核。其余未实现的宿主
事件返回类型安全结果，并通过警告记录，不再让规则因空桩直接抛错。

### 17.1 2026-12-09 渲染层完整对齐

渲染层已从“通用组件近似”改为按 `ArticleColTypeEnum` 和
`ArticleListAdapter` 逐类映射：

- 新增完整的 883 `itemType/span/landSpan/leftRight` 元数据表，并校验顺序与
  Java 枚举一致。
- 使用不等高 60 栅格，替代普通 `Wrap`，保持跨列和错列行为。
- 修正 `text_2`～`text_5` 的默认居中、单行和无 desc 结构。
- 修正 `movie_1` 与 `movie_1_left_pic` 的左右镜像，`movie_1_vertical_pic`
  使用 95×130 竖图；`movie_3_marquee` 提供横向滚动标题。
- `movie_2`/`movie_3` 使用固定图片高度、图片底部单行 desc 和下方单行居中
  标题；标题不再换行撑乱同一行卡片高度。
- 分离 `pic_1/full/center/card`、`pic_2/pic_2_card`、`pic_3/square` 的比例与
  标题规则。
- `card_pic_2_2` 改为半宽单元内上下双卡；`card_pic_2/1` 使用方形模糊背景；
  `card_pic_3_center` 标题居中。
- `icon_2/icon_2_round/icon_small_3/icon_3_fill/icon_3_round_fill` 改为左图右文；
  `text_icon` 改为左文右图；`avatar` 的 desc 移到最右侧；
  `icon_5` 圆裁，`icon_5_no_crop` 使用不裁切显示。
- `line_blank`、`blank_block`、`big_blank_block`、`big_big_blank_block`
  高度恢复为约 `12/1/5/50dp`。
- `lineVisible` 底边只用于 883 实际的 6 类单列 Holder，不再给卡片、图片、
  图标和按钮附加底边；独立 `line` 组件不增加上下留白。
- `input` 恢复 title 作为确认按钮文字，支持 `titleVisible`、实时 `onChange`、
  `textarea` 高度、密码/数字类型和 highlight 模式。
- 输入框 `onChange`、确认按钮、长按动作和小程序条目点击共享同一个串行
  交互队列；同一页面内的变量读写严格按用户事件顺序执行，避免旧输入事件在
  `refreshPage()` 之后覆盖新回填结果。
- `scroll_button` 保留滚动位置并提供右侧展开选择；按钮支持官方 `textAlign`
  与 `backgroundColor`。
- `x5_webview_single` 支持 `float&&255`、`video`、`screen`、`screen-100`、
  `top` 等高度语义，并接入正向 `blockRules`、`autoPlay`、`imgLongClick`、
  `showProgress`、UA、Referer、请求头和注入 JS。`!!` 反选/主域名拦截属于
  平台 WebView 内容拦截器的不等价能力，保留明确降级。
- 页内 WebView 不再额外绘制伪标题栏和横线，加载状态改为顶部细进度条覆盖。

### 17.2 2026-12-09 组件视觉细节对齐

- 60 栅格只保留列间间隔，不再让首列继承 `leftRight` 外缩进；标题、搜索、
  分类、按钮、分割线和首列卡片统一从内容区左边缘开始。
- `input` 使用 44dp 圆角搜索壳，搜索图标位于输入框内；图标左侧增加
  1×18dp 淡分割线，输入框自身不再绘制重复边框。
- `text_2`～`text_5` 使用 40dp 固定高度和 `Align.center` 垂直居中；默认文字
  使用 883 的次要灰，选中态使用 883 绿色，规则显式颜色与 `<font>` 等 HTML
  颜色继续优先。
- `movie_2/movie_3/pic_1_card` 图片仅在顶部保留圆角，图片和标题区域衔接处
  不再出现底部圆角割裂。
- 独立 `line` 只保留 1dp 线体，不添加上下或左右额外外边距。
- `flex_button/scroll_button` 聚合为 40dp 高按钮组，组上下各 10dp、横向
  5dp、换行 8dp；不再为每个按钮单独叠加 3dp 间距。
- 新增/修改小程序页的分组标题、字段卡片和字段内容使用同一左边界，内容卡片
  不再二次增加左右内边距。

### 17.3 QJS 插件启动门禁与 flutter_js 兼容验证

- Windows/Android 点击小程序、或在编辑器试跑首页/搜索时，先读取 qjs_ultra
  插件状态。未安装时引导到插件中心“市场”Tab；已安装但关闭时引导到“插件”
  Tab；从插件中心返回后重新检查，已就绪则继续打开原小程序。
- 插件门禁复用 DRPY2/DRPY3 的 `QjsPlatformHelper` 单一状态源，不在小程序页面
  重复判断插件 ID 或安装目录。
- 临时把 Windows Hiker 后端切换到 flutter_js 后，兼容探针、冻结模块加载、
  lazy 线路切换、内部搜索，以及 JSON编辑器重构版、免费小说、数字图书馆三个真实
  小程序的首页/搜索/分页/筛选审计均通过。
- flutter_js 不提供 qjs_ultra 的原生 `crypto.createHash` 和浏览器式
  `btoa/atob`；临时探针使用 CryptoJS 与 Base64 垫片后恢复到同一结果。未来接入
  iOS/macOS 时必须正式提供这两个兼容层。
- 本轮验证完成后已撤销 flutter_js 临时后端和探针，正式运行时继续使用
  Windows/Android 的 qjs_ultra。

### 17.3.1 Rhino 源码兼容层（2026-12-12）

- `HikerEsmAdapter` 统一处理 Rhino E4X 的 `for each`、`item.@attr`、
  `new XML(...)`、压缩模块行内 `export{...}` 和动态 `import()`。
- `e4x_shim.js` 提供可遍历的 XML/XMLList 兼容对象；`java_shim.js` 与
  `web_compat.js` 共同提供 JavaImporter、加密、TextEncoder/TextDecoder、
  URL/URLSearchParams、XMLHttpRequest 等常见宿主能力。
- 665 个本地真实脚本片段在 qjs_ultra 与 flutter_js 两侧编译审计均为
  665/665，不再因 Rhino 语法差异导致整段脚本编译失败。

### 17.4 弹窗、编辑器和开发助手交互审计（2026-12-09）

- Windows debug 已自动操作并验证小程序顶部“更多”中的分组管理、批量管理、
  拖拽排序、链接导入、开发者手册和刷新规则库。
- 分组管理验证新建、重命名、删除和完成；批量管理验证置顶、置底、移动分组、
  清理缓存和批量删除。
- 小程序长按菜单验证收藏/取消收藏、置顶/置底、重命名、移动分组、普通口令、
  云口令服务选择、规则信息、编辑、清理运行数据和删除。导出包继续由导出服务
  测试覆盖，系统保存文件面板属于平台原生 UI。
- 编辑器验证快捷跳转、分组选择、图标颜色、页面标记、版本 +1、子页面管理、
  模板、批量替换、测试首页/搜索、开发者手册、签名追加、全屏代码编辑和保存。
- 开发助手验证本地网页源码获取、列表规则截取、节点规则继续截取、源码搜索、
  上一个/下一个/清空搜索、复制网址和使用说明。
- 修复子页面预设或“新增页面”在编辑框点取消后仍留下空页面的问题；现在只有
  确认后才追加页面。
- 修复子页面 `params` 清空后旧 raw 参数仍残留的问题；保存时始终显式写回当前
  `params`。
- 长按菜单的云口令入口不再固定显示 NetCut，改为与其他云服务商一致的
  “上传云口令”。
- 覆盖入口：`integration_test/hiker_management_ui_windows_test.dart`。

## 18. 小程序编辑/新增移植（2026-12-08）

### 18.1 官方行为基线

本轮以海阔视界 8.83 的以下实现和截图为准：

- `ArticleListRuleEditActivity`：主编辑表单、字段绑定、模板、子页面、测试入口、
  同名更新和保存后迁移。
- `activity_article_list_rule_edit.xml`：基础规则、分类规则、解析规则、其它规则
  四组折叠卡片与五按钮固定底栏。
- `ArticleListPageRuleEditActivity`：子页面 `name/path/col_type/rule/params` 编辑、
  必填校验和 path 唯一性。
- `RuleUpdateCheckPopup`：同名更新时“仅更新 / 版本+1更新”，分组或图标变化时
  可选择保留旧值。
- `RuleTemplate` / 模板管理：把官方模板能力收敛为源影内置模板，不引入云端模板
  仓库。

不能按固定字段重新拼一份 JSON。官方后续字段和未知字段必须原样往返，否则编辑
一次就会丢数据。因此编辑器以 `HikerRuleDraft.raw` 为底稿，只覆盖用户实际编辑的
字段；未编辑的 `pages` 也保留原始字符串或数组形态。

### 18.2 源影实现映射

| 官方区域/动作 | 源影实现 |
|---|---|
| title/type/author/version/group/icon/url/col_type | `HikerRuleEditPage` 基础规则组 |
| class/area/year/sort 的名称与替换词 | 分类规则组 |
| find_rule/search_url/searchFind/detail/sdetail/last_chapter | 解析规则组 |
| ua/preRule/proxy | 其它规则组 |
| `</>` 代码高亮编辑 | 全屏等宽代码编辑器，支持粘贴、复制、清空 |
| `#` 链接生成 | 按官方行为添加 `hiker://empty##` 前缀 |
| 作者签名 | 持久化开发者名，并去重追加到 `author` 的 `&` 列表 |
| 分类、样式、UA、分组、图标颜色 | 下拉或选择器；无法匹配的值仍原样保留 |
| 子页面 | 新增、编辑、删除、预设二级页/引擎/配置页，保存完整 raw |
| 模板 | 空白、标准选择器视频、标准 JS 视频、小说、资讯、音乐 |
| 测试首页/测试搜索 | 用当前未保存草稿直接进入 Hiker 内容页试跑 |
| 开发助手 | URL 源码抓取、列表规则、节点规则连续截取、源码搜索定位 |
| 固定底栏 | 跳转、子页面、保存/导入/更新、模板、助手 |

### 18.3 保存事务

保存顺序固定如下：

1. 校验标题、非法文件名字符、四组 `名称&替换词` 数量、子页面必填和 path 唯一性。
2. 查询最终标题是否已有规则；同名时先要求用户选择“仅更新”或“版本+1更新”。
3. 编辑已有规则时保留旧 raw 的未知字段；新增同名时先以现有规则 raw 为底稿，
   再用编辑页字段覆盖。
4. 标题变化先执行统一 `renameRule()`，迁移规则、排序、最近使用、收藏、历史以及
   `rules/data/data2/libs` 目录。
5. 写入规则；新增规则同步加入排序。
6. 任一步失败时尽力回滚规则、排序、最近使用、收藏、历史和目录，保留原异常。
7. 保存成功后刷新小程序列表并选中目标规则。

### 18.4 入口和隔离

- 小程序 Tab 顶栏增加“新增小程序”。
- 小程序长按菜单增加“编辑规则”。
- 新增集中式 `AppPages.hikerRuleEdit`，页面参数可为空（新增）或现有规则（编辑）。
- 编辑器、存储事务和测试均位于 Hiker 领域，不改 T4、Web Tab、播放器接口。

### 18.5 本轮明确降级

- 不实现海阔 Web 远程编辑、云仓库发布、违禁词联网审核和悬浮键盘快捷工具栏。
- 不实现官方远程模板订阅、编辑历史快照、“生成分类”网页取类工具和本地数据文件
  管理器；现有导入、导出、目录分享和开发助手已覆盖主要闭环。
- 开发助手采用与 `CommonParser` 对齐的 Dart DOM 解析器，不执行任意 JS；
  JS 运行时平台限制仍适用于普通小程序规则。

### 18.6 验证

- `test/modules/hiker/hiker_rule_edit_test.dart`：未知字段保留、`pages` 原值保留、
  标题迁移、严格 `&` 校验、同名覆盖、版本+1、模板、子页面、未保存返回、路由和
  资讯/阅读/图集分类。
- `integration_test/hiker_rule_edit_windows_test.dart`：Windows debug 真实可执行文件
  完成新增、子页面新增、重命名、同名版本+1 更新。

## 19. 海阔 883 开发者手册完整移植（2026-12-08）

官方入口和数据结构已经按 `HelpActivity` / `HelpFragment` /
`HelpSearchActivity` 核对：

- 10 个分类：使用技巧、常用规则、组件样式、JS指南、资源标识、二级列表、
  网页接口、口令标识、链接跳转路由、开放API接口。
- 10 个官方 `help_*.json` 资源全部纳入 `assets/hiker/manual/`。
- 共 319 个章节、894 条手册内容，加载完整性有自动化断言。
- `HelpActivity` 的分类 Tab、章节/条目结构和跨全部文件搜索行为对应移植。

源影实现：

- `HikerDeveloperManualPage` 支持横向分类 Tab、章节卡片和单条/整章复制。
- 搜索框跨 10 个分类即时匹配，结果保留分类和章节来源。
- 原始 HTML 链接可点击，文本可选；官方数据中用于标注链接的前导弯引号会被清理。
- 编辑器“更多”菜单和小程序 Tab 的“更多”菜单均提供开发者手册入口。
- 手册不存在网络依赖，离线读取打包资源，失败时显示明确错误和重试按钮。

早期截图冒烟测试已退役；编辑器、解析规则、模板和开发者手册改由稳定的 Widget
测试及定向集成测试覆盖，避免把本机截图产物和调试入口带入主仓库。

## 20. 六项运行问题修复（2026-12-08）

1. `WebviewPage` 之前只读取 `widget.url` / query，没有读取命名路由
   `Get.arguments['url']`，导致使用 `Uri()` 落到 `about:blank`。现在统一解析
   widget、query、arguments，三个顺序明确，空 URL 直接显示错误而不是空白页。
2. 搜索分页补齐海阔 `fypage@起点@*步长@` 官方公式；追加时按完整 item 指纹
   去重，若服务端重复返回上一页则停止翻页并记录警告，避免无限显示第一页。
3. `col_type=input` 的页面内搜索不再误走 `detail` 规则。输入动作改为 `eval`
   执行，字符串返回值进入 `openUrl`；`hiker://search?rule=&s=` 会直接调用当前
   小程序搜索，或转到指定小程序并自动发起搜索。
4. 小程序长按编辑移除 `Get.toNamed<HikerRule>` 错误的泛型假设，改按
   `Object?` 返回后运行时判定，修复 `GetPageRoute<dynamic>` 到
   `Route<HikerRule?>` 的强转异常。
5. 云口令上传增加空选择提示、上传 Loading、异常捕获、系统剪贴板回读验证和
   明确成功/失败 Toast。实测三家云剪贴板上传、读取和 Windows 剪贴板回读均通过。
6. `flex_button` / `scroll_button` 保持组件原语义；数字集数、线路、备用线路等
   `text_*` 与紧凑图标动作归入内容宽度流式按钮组，不再每个占固定大格。
   lazy 线路返回真实媒体地址时会直接进入播放器；失败才走 WebView 嗅探兜底。
7. 首页已有内容时执行搜索、刷新或进入二级页，会在旧页面上显示不可取消的
   “加载中...”遮罩与弹窗，加载结束自动消失；点击遮罩或系统返回不会取消请求。
8. 滚动触发的自动分页统一延迟到当前帧结束后执行，避免在 viewport 布局阶段
   同步修改 GetX 状态而触发 `setState() called during layout`。

对应回归：

- `test/modules/webview/webview_page_test.dart`
- `test/modules/hiker/hiker_renderer_test.dart`
- `test/modules/hiker/hiker_script_builder_test.dart`
- `integration_test/hiker_webview_about_blank_windows_test.dart`
- `integration_test/hiker_cloud_share_windows_test.dart`
- `integration_test/hiker_rule_edit_route_windows_test.dart`

## 21. 小程序管理边界与分组增强（2026-12-08）

### 21.1 操作边界

小程序 Tab 顶部“更多”只保留全局能力：

- 分组管理。
- 批量管理当前列表。
- 调整当前列表顺序。
- 从链接导入、开发者手册和刷新规则库。

单个小程序的分享、云口令、导出、置顶/置底、规则信息、清理缓存和删除均进入
长按菜单。小程序点击不再写入“当前选中规则”，列表也不会保留误导性的选中高亮。

### 21.2 分组与规则排序

- 分组顺序持久化在 `hiker_settings.group_order`，支持拖拽调整。
- 分组支持新建、重命名和在保留规则的前提下删除；删除分组时组内规则回到未分组。
- 当前筛选列表支持拖拽排序，顺序替换原全局 `rule_order` 中对应槽位，不会打乱
  其他分组。
- 单条和批量规则均支持移到所在分组顶部或底部。
- 批量管理支持全选当前列表、移动分组、清理运行缓存和批量删除。

### 21.3 删除与缓存语义

- “删除规则及依赖文件”会删除规则、收藏、历史、订阅/票据、排序项以及该规则的
  `libs/data/data2/rules` 目录。
- “清理运行数据缓存”只删除 `data/data2`、历史和票据，不删除规则、依赖代码和
  规则包目录。
- 规则信息展示作者、分组、类型、版本、子页面、入口以及各目录占用空间。

### 21.4 明确不实现

暂不增加局域网 Web 编辑器。该功能需要新增监听端口、访问鉴权、并发写入和
端口生命周期管理，收益低于当前桌面端编辑器和开发助手，因此本轮不扩大安全面。

### 21.5 弹窗与列表视觉统一

- 短内容弹窗委托 `AdaptiveBottomSheetSize`：内容不足时按实际高度显示，
  内容较长时最高使用屏幕的 65%，不制造底部空白。
- 规则菜单、分组管理、子页面管理、模板、筛选展开和批量导入口令等长列表
  使用统一可拖拽弹窗：初始 65%，最小 40%，最大 85%。
- 小程序分组筛选只显示分组名称，不再附加“组：”或“分组：”前缀。
- 小程序规则卡片默认使用 `surfaceContainerHighest` 浅色背景；内容页
  `movie_2/movie_3` 和 `pic_2/pic_3` 卡片也使用轻量默认底色。
- `lineVisible` 仍仅作用于 883 规定的 6 类单列 Holder，详情和二级页不会
  给卡片、图标、按钮附加额外横线。

## 22. 详情、编辑器和开发助手回归修复（2026-12-09）

- 详情分页严格按 883 `ArticleListFragment` 的判定：只有具体详情 URL
  含 `fypage` 才启用下一页；脚本里出现 `MY_PAGE` 不会污染不支持的固定详情。
- HTML 标签扫描识别引号内的 `>`，修复 lazyRule 箭头函数位于 `href` 时，
  剩余 JS 被当作详情正文显示的问题；点击“展开”仍按首个 `href` 执行。
- `long_text` 与 `rich_text` 恢复 883 的外部边距和行距；分类
  `text_2` 到 `text_5` 恢复默认/选中色、浅灰卡片和 5dp/3dp 外部间距；
  剧集 `text_4` 多行之间保留可见间距。
- `movie_1_vertical_pic_blur` 按 883 `item_movie_one_col_vertical_pic_blur`
  重建：模糊全宽背景、95×130 圆角封面、右侧标题与三行描述。
- 编辑器恢复统一左右安全边距、分组卡片边框和卡内边距；分类选择弹窗增加顶部
  安全距离。开发助手改为可辨识的分块边框、垂直居中搜索栏，并在底部使用
  `SafeArea`，空标题也可以直接打开。
- 回归覆盖：`hiker_renderer_test.dart`、`hiker_styled_text_test.dart`、
  `hiker_rule_edit_test.dart`、`hiker_management_ui_windows_test.dart`、
  `hiker_issue_regression_windows_test.dart`。

### 22.1 详情组件、选择面板与扩展原生组件（2026-12-09）

- `movie_2/movie_3` 图片恢复四角圆角，标题区域不再绘制卡片底色；
  模糊详情头图按 883 `addShadowForMovieOne` 使用封面模糊和 50% 白/黑均匀遮罩，
  不附加渐变阴影、Material elevation 或未裁剪的模糊光晕。
- `html a` 的解析支持 href 内包含 `=>` 和同引号 JavaScript 字符串；
  “展开”按完整 lazyRule 执行，并兼容结果为 `hiker-refresh://` 的刷新动作。
- 首页分类、区域、年份、排序以及剧集/线路的“全部”统一使用三列选择面板：
  24 项以内为带安全边距的中央弹窗，超过 24 项自动切换为初始 65%、可拖到
  40%–85% 的底部拖拽面板，并保持可垂直滚动。规则显式 `tc`/HTML 颜色优先，
  未指定时选中文字和底色使用当前主题 `primary/primaryContainer`，未选中为正文色。
- 小程序 Tab 的分组/类型筛选增加右侧“全部分类”入口，并采用同一中央三列面板。
- 支持规则 `extra.nativeCarousel`：图片轮播、自动轮播、三页指示器、点击进入对应
  项目；支持 `extra.nativeView.kind=movieDetailHeader` 和
  `kind=expandableIntro`，用于橘汁/JYS 等自定义详情头部、封面、简介和更多信息。
- 宿主 QJS 增加最小 `fy_bridge_app/fba` 兼容对象和 `open` 动作回传；网页拦截器
  返回第二段网页桥代码时不会再把代码当作 URL，也不会等待完整 QJS 超时。
- 文件选择器等临时页如果没有可渲染内容，不写入页面回退栈；JSON 编辑器选择文件后
  返回一次可直接恢复文件工作台，不会回放到空占位页。
- 滚动分页在空页或重复页后设置独立 `noMore` 状态，只在列表尾部显示“没有更多了”；
  不再把“与上一页相同”作为页面顶部警告展示。
- 普通 Holder 文本按 883 `TextViewUtils.setSpanText` 语义渲染：支持
  `<font color>`、`<b>` 等 Android Html 标签，但忽略小程序自定义的
  `<span style="color/background">`；`rich_text`/`long_text` 仍保留完整 CSS。
  这可避免规则用白色文字模拟选中态时，在浅色按钮上变成“白底白字”。
- 列表项中的 `/path`、`../path`、`//host/path` 等相对地址会按当前页面 URL
  补全，并保留 Hiker 的 `#immersiveTheme#`、`@rule=`、`@lazyRule=` 修饰符。
- Hiker 网络请求遇到 TLS/HTTP2 握手中断时会使用项目 HTTP/1.1 客户端重试一次，
  不关闭证书校验；若源站仍失败，则按真实网络错误上报。
- 图片占位保持原布局尺寸；失败态使用低对比度图片图标，模糊封面和背景层不显示
  裂图图标，避免出现大块突兀错误占位。
- Windows WebView 不支持的 `contentBlockers` 原生枚举不再创建；`blockRules`
  改由 `shouldInterceptRequest` 匹配后返回 204。Android/iOS/macOS 继续使用
  原生 ContentBlocker，避免华缘社这类网页小程序在 build 阶段因平台枚举为 null 崩溃。
- Hiker 输入、选择和多选弹窗的标题/选项统一经过 Hiker HTML 渲染，不再把
  `<span style>`、中文引号标记等规则文本原样显示。
- 普通 Hiker 文本缺少显式基色时会继承当前主题 `onSurface`，修复热播 4K
  “小白规则 · 免费畅享”这类带中文引号/HTML 标记的标题被渲染成白色的问题。
- Hiker 输入、选择、确认弹窗的标题、选项和确认正文统一交给 HTML 文本组件，
  搜索关键字中的 `<span style>` 等标记会按富文本显示，不再暴露源码。

### 22.2 原生组件宿主、GCM、CryptoJS 与安全区回归（2026-12-10）

- 内容页保留统一 12dp 左右页面安全区。首列标题、富文本、搜索、分类、按钮、
  卡片、轮播和分割线不再叠加各自的水平外层缩进，均从同一条安全区左边缘开始；
  详情模糊头图和轮播随内容区铺满可用宽度，不贴物理屏幕边缘。
- `java_shim.js` 增加 `GCMParameterSpec`、`System.identityHashCode` 和受限
  Activity 宿主对象；宿主桥使用 PointyCastle 的 `GCMBlockCipher` 实现
  `AES/GCM/NoPadding` 的加解密。依赖该模式的“云帧享/4K影视”分类加密内容
  可正常解出，而不再被规则静默降级为空列表。
- `extra.nativeView.kind=floatingCategories` 已由 Flutter 原生渲染为分组横向
  选择行，选中项使用当前主题色，点击后执行规则提供的 `url/actionUrl`。
  `nativeCarousel`、`movieDetailHeader`、`expandableIntro` 继续由现有 Flutter
  组件接管。
- `NativeCarousel`、`CategoryFilter`、`FloatingCategories`、`DetailHeader`、
  `MovieDetailHeader`、`ExpandableIntro` 的 `mount()` 在 Flutter 已消费同一份
  native payload 后返回成功空操作，避免规则重复挂载 Android View 并产生
  “轮播/悬浮分类/详情头部挂载失败”日志。
- Windows 回归覆盖：AES-GCM 加解密、Activity/反射最小契约、悬浮分类点击、
  全宽内容页和原生组件重复挂载接管。真实规则验证中，4K影视首页由 13 条恢复为
  139 条，JYS影院分类切换、搜索、轮播与详情代表按钮均通过。
- `CryptoJS` 兼容层补齐 `WordArray`、UTF-8/Hex/Base64/Latin1 双向转换、
  AES/DES/3DES、MD5/SHA-1/SHA-224/SHA-256/SHA-384/SHA-512、
  HMAC 全系列和 PBKDF2；宿主桥补充 HMAC/PBKDF2、SHA-224/384/512 以及
  RSA 公私钥 PKCS#1 v1.5 加解密。加解密工具真实规则中的 AES、DES、3DES、
  编码转换、SHA-256、HMAC-SHA256、PBKDF2 和 RSA 双模式已完成往返验证。

### 22.3 展开入口统一与 Java Crypto 资产回归（2026-12-12）

- 小程序分组栏、`class/area/year/sort` 筛选头、按钮组和详情线路/剧集统一使用
  `HikerExpandButton`。样式严格采用 883 `view_article_list_header.xml` 的
  30dp 高、8dp 圆角、`#F5F5F5` 背景和深灰箭头，不再存在圆形/方形两套实现。
- `hiker://assets/crypto-java.js` 在保留全局 `CryptoJS` 的同时，完整导出 883
  原始 Java 风格的 `Data`、`Digest`、`AES`、`DES`、`DESede`。`Data` 覆盖
  UTF-8/UTF-16/UTF-16LE/Latin1/Hex/Base64 转换，`Digest` 覆盖 MD2、MD5、
  SHA-1/256/384/512；摘要继续返回原始 Java 实现的小写十六进制。
- “歌词适配”原先因缺少 `Crypto.Digest` 进入 `catch(fetch_error)`，显示
  “网络异常 / 接口崩溃了”及平台 fallback。真实备份库探针现已恢复正常首页
  条目且无脚本错误；无标题占位 `x5_webview_single -> hiker://empty` 按 883
  行为静默隐藏，不再显示“内嵌网页地址无效”。
