# 海阔 WebView 请求头、网页桥与页面状态接入矩阵

## 1. 结论

小程序当前必须打通的是：

1. WebView 请求资源到请求头的会话级注册。
2. `getUrls/getHeaderUrl/getRequestHeaders0` 的同步页面桥语义。
3. 异步网络桥、Cookie、文件写入和 UA 切换。
4. 自动嗅探到媒体后，把 URL 与真实请求头交给现有播放器。

页面缓存、续读、历史、收藏和页码记忆不属于这次 WebView 主链路。它们需要独立的数据模型、生命周期和清理策略，先登记为后续能力，不能用一个临时 Map 冒充页面状态。

播放器标记暂不实现。当前只向播放器传递播放 URL 和请求头，不改变内核选择、并发、预加载、元数据探测或进度键规则。

## 2. 883 对照基线

本矩阵依据以下反编译行为：

- `JsBridgeHolder.java`
  - `getUrls()`
  - `getHeaderUrl(String)`
  - `getRequestHeaders0()`
  - `fetchAsync(url, param, key, callback)`
  - `getResultByKey(key)`
  - `getCookie(url)`
  - `writeFile(path, content)`
- `PlayerChooser.java`
  - `decorateHeader0`
  - `getHeaderMap`
- `ArticleWebViewHolder.java`、`WebkitVideoFinder.java`
  - 在资源请求回调中维护 `requestHeaderMap`
- `resources/assets/theme.js`
  - `requestAsync` 的三参数和四参数重载

## 3. 当前必须接入项

### 3.1 WebView 资源注册表

实现位置：

- `lib/modules/hiker/services/hiker_web_resource_registry.dart`
- `lib/modules/hiker/widgets/hiker_list_renderer.dart`

每条资源记录包含：

| 字段 | 含义 | 是否必需 |
| --- | --- | --- |
| `url` | 真实资源地址 | 是 |
| `headers` | 该资源请求头 | 是 |
| `method` | GET/POST 等 | 是 |
| `pageUrl` | 发起资源请求时的页面地址 | 是 |
| `detectedAt` | 本次 WebView 会话内的检测时间 | 是 |

注册表是会话级、只存在内存，不持久化。页面重新加载时清空；SPA 的 History 变化只更新当前页面 URL，不误删本次会话资源。

已接入采集点：

- Windows/Android：`shouldInterceptRequest`
- Android/iOS/macOS：`shouldInterceptAjaxRequest`
- Android/iOS/macOS：`shouldInterceptFetchRequest`
- Android/iOS/macOS：`onLoadResource`
- 全平台：导航请求和 HTTP 错误请求
- 全平台兜底：从 `performance`/DOM 资源列表补充 URL，并附带页面级 Referer/UA

关键约束：

- `shouldInterceptRequest` 内不能等待页面脚本执行后再放行主文档。否则主文档尚未建立 JS 上下文，会形成导航阻塞。
- 请求头记录是旁路行为；广告拦截、资源放行和页面导航不能依赖 JS 镜像是否已经同步完成。

### 3.2 请求头传递

播放链路按 883 `getHeaderMap` 规则处理：

- 保留 Cookie、Referer、User-Agent、Authorization 等业务请求头。
- 过滤 `Accept`、`Range`、`Upgrade-Insecure-Requests`。
- 缺少 Cookie 时从 WebView CookieManager 补充当前站点 Cookie。
- 缺少 Referer 时使用发起请求的页面 URL。
- 自动嗅探播放载荷写入逐线路 `headers`。

播放器侧仍使用既有 `HikerPlaybackEntry.url` 与 `HikerPlaybackEntry.headers`，没有新增播放器分支或 Hiker 专用播放器行为。

### 3.3 网页桥

| API | 状态 | 说明 |
| --- | --- | --- |
| `getUrls` | 已完成 | 返回注册表与 performance/DOM 合并结果 |
| `_getUrls` | 已完成 | 复用 `getUrls` |
| `getHeaderUrl(url)` | 已完成 | 返回 `url;{Header@value&&...}` |
| `getRequestHeaders0()` | 已完成 | 返回 `{url: headers}` |
| `getRequestHeaders()` | 已完成 | 与 `getRequestHeaders0` 对齐 |
| `getNetworkRecords()` | 已完成 | 返回本次 WebView 资源记录 |
| `fetchAsync` / `requestAsync` | 已完成 | 支持三参数、四参数重载和 `callback(key, result)` |
| `getResultByKey` | 已完成 | 按 key 读取并消费异步结果 |
| `getCookie(url)` | 已完成 | 限制同站点域，读取宿主 CookieManager |
| `writeFile` | 已完成 | 只允许写入 Hiker 根目录内，拒绝目录穿越 |
| `setWebUa` | 已完成 | 更新当前 WebView UA 并重新加载 |
| `parseLazyRuleAsync` | 已完成基础行为 | 暴露 `input`，支持函数和字符串回调 |
| `parseLazyRule` | 已保留 | 继续支持 `.js:` 形式的页面内 Lazy 规则 |
| `getNetworkRecords` | 已完成 | 用于网页调试和脚本读取资源记录 |
| `playVideo/playVideos` | 已完成 | 统一进入现有 Hiker 播放目标解析 |
| `open/newPage/toDetailPage` | 已完成 | 进入现有 Hiker 规则路由 |

网页桥的同步 API 使用页面内镜像；宿主异步采集完成后再更新镜像。这样 `getHeaderUrl/getRequestHeaders0/getUrls` 不需要返回 Promise，避免破坏海阔脚本的同步调用习惯。

### 3.4 自动嗅探播放

内嵌 WebView 的 `floatVideo` 场景采用有限重试：

- 首轮等待 500ms，之后每 300ms 检查一次。
- 最多 12 轮，避免页面晚发媒体请求时一次性漏判。
- 只接受 M3U8、MP4、FLV、MKV、WebM、MOV 或 `videoRules` 命中的地址。
- 排除 `videoExcludeRules`。
- 命中后把注册表中对应请求头一起交给现有播放器。

## 4. 当前可延后项

### 4.1 页面缓存与续读

这些能力依赖独立的页面状态，不应塞进资源注册表。

| URL 标记/能力 | 暂缓原因 | 后续所属 |
| --- | --- | --- |
| `#autoCache#` | 需要页面 HTML、请求头、时间和失效策略 | Hiker 页面缓存服务 |
| `#cacheOnly#` | 需要缓存优先与网络回退策略 | Hiker 页面缓存服务 |
| `#autoPage#` | 需要从父页面剩余列表推导下一章节 | Hiker 阅读会话 |
| `#autoReader#` | 需要 `refreshReadData.nextPageUrl` 状态机 | Hiker 阅读会话 |
| `refreshReadData` | 需要正文数据模型和滚动续读位置 | Hiker 阅读会话 |
| `#memoryPage#` | 需要频道/分类页码记忆作用域 | Hiker 导航状态 |
| `#memoryPosition=full#` | 需要播放进度键策略 | 播放进度服务 |

建议后续新增：

```text
HikerPageSession
  ruleKey
  url
  pageUrl
  title
  scrollOffset
  channelIndex
  pageIndex
  nextPageUrl
  readData
  updatedAt
  expiresAt
```

历史、收藏、续读和缓存必须通过 `ruleKey + 页面标识` 隔离，禁止只按标题或 URL 的临时片段存储。

### 4.2 页面状态与历史

| 标记 | 暂缓语义 |
| --- | --- |
| `#noHistory#` | 不写入外部浏览历史/足迹；当前内部返回栈不受影响 |
| `#noRecordHistory#` | 不记录 Hiker 页面历史；当前导航返回栈不受影响 |
| `#background#` | 页面后台保活、音频前台服务，需要平台生命周期设计 |

这些标记当前已识别，但不会伪装成已经具备外部历史或后台服务。

### 4.3 播放器标记

按当前决策，以下标记只识别，不改变播放器行为：

- `#fastPlayMode#`
- `#threads=N#`
- `#checkMetadata=false#`
- `#ignoreM3U8#`
- `#isM3u8#`
- `#m3u8#`
- `#memoryPosition=full#`

播放器只接收最终 URL 和 Headers。以后如需接入，必须先扩展播放器能力契约，再由 Hiker 适配层传递，不能在页面组件中直接判断某个播放器实现。

## 5. 仍需继续评估的网页桥边缘项

| API | 当前状态 | 风险 | 建议优先级 |
| --- | --- | --- | --- |
| `parsePaste` | 保留原输入 | 云剪贴板解析需要网络，海阔接口是同步返回；直接返回 Promise 会破坏同步语义 | P1，先观察真实网页规则使用率 |
| `clearM3u8Ad` | 原样返回 | 需要 M3U8 广告分片识别、请求头透传和失败回退 | P1 |
| `getResourceUrl` | 返回原地址 | 需要下载到 Hiker cache 并启动本地代理 | P1 |
| `saveImage` | 安全空操作 | 需要用户授权目录和图片下载策略 | P1 |
| `setAppBarColor` | 安全空操作 | 需要宿主页面栏主题状态 | P2 |
| `registerMenuCommand` | 空实现 | 需要油猴菜单数据模型与 UI 入口 | P2 |
| `translate/translateBolan` | 空实现 | 非小程序主链路 | P2 |
| `searchBySelect/allowSelect` | 空实现 | 依赖原生选择模式和权限 UI | P2 |
| 同步 `fetch` | 页面内同步 XHR | 跨域仍受 CORS 限制；宿主 HTTP 只能异步回传 | 已记录为平台限制 |
| HTTP-only Cookie 首次同步读取 | 页面镜像 + 宿主补充 | 首次同步调用可能尚未拿到宿主 Cookie 镜像 | P1，依赖异步预热 |

## 6. 验收标准

Windows debug 真机自动化必须覆盖：

1. 页面主文档可以正常加载。
2. 同一站点资源请求进入注册表。
3. 媒体资源请求头进入注册表。
4. `getUrls` 能找到媒体地址。
5. `getHeaderUrl` 返回带 Headers 的 Hiker URL。
6. `getRequestHeaders0` 包含媒体 URL。
7. `requestAsync` 四参数回调收到 `key` 和响应。
8. 自动嗅探播放载荷包含媒体 URL 和 Headers。
9. 原有隐藏 WebView 嗅探、Fetch 正文扫描、兜底播放不回归。

当前 Windows debug 自动化结果：

- `integration_test/hiker_sniffer_windows_test.dart`：4 项通过。
- 原有 Hiker `blockRules` WebView 拦截回归：通过。

## 7. 明确不做的事

- 不为单个小程序写 URL 或域名特判。
- 不把资源头注册表持久化成历史记录。
- 不改变播放器内核、并发、预加载和元数据行为。
- 不在 `shouldInterceptRequest` 内等待页面 JS。
- 不把页面缓存、续读、收藏和外部导入协议混入 WebView 资源服务。
