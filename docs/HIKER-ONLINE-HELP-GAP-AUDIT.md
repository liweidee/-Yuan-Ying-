# 海阔视界线上帮助文档与源影接入差异审计

## 1. 已完整核对的线上 Tab

基址：`https://docs.189.tyrantg.com/docs/hikerview/`

以下 10 个帮助页均已核对，不是只查看搜索摘要：

1. `help_rules.html`：常用规则、选择器、动态解析、嗅探、主题、音频分离。
2. `help_tag.html`：URL 井号标记。
3. `help_api.html`：投屏、广告订阅、WebDAV、EPUB。
4. `help_js.html`：JS 网络、存储、DOM、模块、播放、生命周期。
5. `help_link.html`：Hiker URL Scheme、X5Rule、Video、文件选择等。
6. `help_auto_import.html`：首页规则、搜索、插件、书签、订阅等导入类型。
7. `help_col_type.html`：全部常用组件及 extra 行为。
8. `help_film_list_rules.html`：二级规则、嵌套、动态解析、子页面。
9. `help_skill.html`：首页、搜索、浏览器和投屏操作习惯。
10. `help_web_bridge.html`：网页内 `fba/fy_bridge_app` 接口。

同时对照了 883 `UrlDetector.clearTag`、`ArticleListFragment` 和两张沉浸式二级页截图。

## 2. URL 标记

883 的精确白名单是 24 个固定字符串加一个正则：

```text
#ignoreVideo=true#  #isVideo=true#      #ignoreImg=true#
#immersiveTheme#    #noRecordHistory#   #noHistory#
#noLoading#         #isMusic=true#      #ignoreMusic=true#
#autoPage#          #autoReader#        #pre#
#noPre#             #fullTheme#         #readTheme#
#gameTheme#         #noRefresh#         #background#
#autoCache#         #cacheOnly#         #originalSize#
#memoryPage#        #fastPlayMode#      #checkMetadata=false#
#threads=1到2位数字#
```

线上帮助额外出现的媒体/播放标记：

```text
#ignoreM3U8#  #isM3u8#  #m3u8#  #memoryPosition=full#
```

### 已修正

- 不再把所有“未嗅探到直链”的 Hiker WebView 强制设为沉浸式。
- `HikerUrlFlags` 只清理 883 白名单，未知 `#fragment` 原样保留。
- 普通页面保留顶部操作栏。
- `#immersiveTheme#`、`#fullTheme#`、`#gameTheme#` 才进入沉浸式。
- 沉浸式内容页隐藏顶部栏，并显示右上角页面菜单；菜单提供刷新、搜索、复制链接和退出页面。
- `#readTheme#` 不显示普通顶部栏。
- `#noLoading#` 抑制二级页加载遮罩。
- `#noRefresh#` 禁用下拉刷新。
- `#ignoreImg#` 阻止图片识别。
- `#isVideo#`、`#isMusic#`、`#ignoreVideo#`、`#ignoreMusic#` 独立参与媒体判定。
- WebView 兜底透传原 Cookie/Referer/User-Agent。

### 已识别但尚未完整实现

| 标记 | 缺口 |
| --- | --- |
| `#autoCache#` / `#cacheOnly#` | 尚无 Hiker 页面源码级缓存和秒开机制 |
| `#autoPage#` | 尚无父页面剩余列表驱动的自动下一章节 |
| `#autoReader#` | 尚无 `refreshReadData.nextPageUrl` 驱动的正文续读 |
| `#background#` | 尚无页面级后台音频前台服务保活 |
| `#fastPlayMode#` / `#threads=N#` | 播放器尚未按 Hiker 并发预加载策略执行 |
| `#checkMetadata=false#` | 尚未关闭播放器音频元数据探测 |
| `#memoryPage#` | 首页频道页码记忆尚未完整接入 |
| `#ignoreM3U8#` / `#isM3u8#` / `#m3u8#` | 标记可识别，但播放器类型强制链路仍需补齐 |
| `#memoryPosition=full#` | 标记可识别，播放进度键仍需使用完整 URL |
| `#originalSize#` | 富文本小图原尺寸显示仍需逐图处理 |
| `#noHistory#` / `#noRecordHistory#` | 内部返回栈仍保留，外部足迹/历史记录语义尚未完整对齐 |

## 3. 网页桥必须补齐项

`fy_bridge_app` 的 72 个名称已经注册，但以下属于“有名字、行为不完整”：

| API | 当前情况 | 必须补齐的行为 |
| --- | --- | --- |
| `getHeaderUrl` | 返回当前页面 URL | 从资源记录返回“媒体 URL + 请求 Headers” |
| `getRequestHeaders` / `getRequestHeaders0` | 返回 `'{}'` | 返回指定资源的 Cookie/Referer/UA 等真实请求头 |
| `getUrls` / `_getUrls` | 只有 URL，没有 Headers 映射 | 建立 URL→Headers 资源注册表，供嗅探和播放器使用 |
| `writeFile` | 网页桥回调当前未实际写文件 | 接入 Hiker 文件路径限制和私有目录写入 |
| `setWebUa` | 当前空操作 | 按当前域名保存并应用 UA |
| `setAppBarColor` | 当前空操作 | 更新 Hiker 页面顶部栏/菜单颜色 |
| `getCookie` | 仅读 `document.cookie` | HTTP-only Cookie 通过宿主 CookieJar 获取 |
| `requestAsync` | 回调只传 result | 对齐 `callback(key, result)` 两种重载 |
| `parsePaste` | 返回原字符串 | 实际解析云剪贴板内容 |
| `parseLazyRuleAsync` | 基于本地同步函数 | 应按宿主异步解析，并在回调前设置 `input` |
| `clearM3u8Ad` | 原样返回 URL | 按规则移除广告分片 |
| `getNetworkRecords` | 返回 `[]` | 记录资源 URL、Headers、状态和时间 |
| `saveFormInputItem` | 当前仅内存 | 需要与页面表单恢复生命周期一致 |

## 4. JS 运行时必须补齐项

以下 JS API 在线上文档中存在，当前大部分已有基础实现，但还需逐项行为回归：

- `request00`、`requestAsync(url, param, key, callback)`。
- `http.fetch/post/request` 链式调用。
- `findReachableIP` 和 `registerDNS` 的授权、半匹配、DoH。
- `getRule`、`storage0`、`initConfig/config`、`cacheCode`。
- `parseLazyRule`、`parseLazyRuleAsync`、`getHeaderUrl`。
- `setPageParams`、`setLastChapterRule`、`refreshReadData`。
- `clearM3u8Ad`、`fixM3u8`、缓存索引和广告分片处理。
- `newWindow/windowId`、`func://background`。

## 5. 导入协议缺口

线上自动导入页包含多类口令。当前小程序 Tab 已重点支持：

- `home_rule`
- `home_rule_v2`
- `home_rule_url`
- `home_sub`
- 云剪贴板及规则 ZIP

尚未完整支持：

- `search_engine_url`、`search_engine_v2`
- `js_url`
- `ad_url_rule`
- `bookmark`、`bookmark_url`
- `file_url`
- `fast_play_urls`
- `xt_dialog_rules`
- `ad_subscribe_url`
- `publish_account`
- `require_url`
- `@import=js:`
- `web-proxy`

这些不全属于“小程序 Tab”核心功能，但属于海阔帮助文档定义的口令能力。后续应按产品归属分到搜索、网页插件、广告拦截、书签/备份和代理模块，不应全部塞进小程序导入器。

## 6. 组件与规则

组件命名、跨度、间距和主要 extra 行为已与 883 对齐。仍需优先核对：

- `x5_webview_single` 的浮动、全屏、返回键、UA、注入 JS、拦截和嗅探。
- `input` 的 textarea、password、number、自适应高度、高亮编辑。
- 卡片上下行聚合和 `cls=playlist` 多线路语义。
- `newWindow`、`windowId`、`inheritTitle`、`pageTitle`。
- 长按自定义操作 `extra.longClick`。

## 7. 结论

本次最严重的沉浸式误用已修正：主题由 URL 标记决定，普通 WebView 不再被强制全屏。  
下一阶段真正影响兼容率的优先级应按下面顺序：

1. WebView 资源 URL→请求头注册表：`getHeaderUrl/getRequestHeaders/getUrls`。
2. `#autoCache#/#cacheOnly#` 与 `#autoPage#/#autoReader#`。
3. `writeFile/setWebUa/getCookie` 和异步 Lazy 规则。
4. 播放器标记：fastPlayMode、threads、checkMetadata、memoryPosition、M3U8 强制/忽略。
5. 非小程序类导入协议按所属模块拆分实现。

### 2026-12-10 实施更新

第 1 项已经完成 Windows debug 真机自动化：

- 新增会话级 `HikerWebResourceRegistry`，保存 `url/headers/method/pageUrl/detectedAt`。
- Windows/Android 通过 `shouldInterceptRequest`，Android/iOS/macOS 通过 XHR/Fetch 拦截与资源事件采集请求头。
- `getUrls/getHeaderUrl/getRequestHeaders0/getNetworkRecords` 使用页面内同步镜像。
- `requestAsync/fetchAsync` 已支持三参数和四参数重载。
- 自动嗅探播放会把逐线路 Headers 一并交给现有播放器。
- `writeFile`、`setWebUa`、`getCookie` 已补上宿主行为。
- 页面缓存、续读、历史、收藏、页码记忆和播放器标记仍按独立阶段处理，详见
  `docs/HIKER-WEBVIEW-BRIDGE-FEATURE-MATRIX.md`。
