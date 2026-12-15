# 海阔视界 883 API、组件与 JavaScript 兼容审计

## 1. 审计基线

- App 反编译源码：`C:\Users\tinyd\Desktop\海阔视界\海阔视界883反编译`
- 接入规范：`C:\Users\tinyd\Desktop\海阔视界\hiker-miniapp-spec-main\docs`
- 本地规则库：`C:\Users\tinyd\Documents\hiker_rules.hive`
- 备份规则：`C:\Users\tinyd\Desktop\海阔视界\backup-2026-03-30-V8.82-\rules`
- 开发阶段使用过本地脚本语料扫描和一次性双引擎审计；相关本机工具、生成语料
  和截图已清理，长期回归以固定输入的单元测试和定向集成测试为准。

审计只依据 883 源码、实际规则和运行结果，不以“已注册同名函数”替代行为验证。

## 2. API 覆盖结果

从 `JSEngine.java` 的 `@JSAnnotation` 解析出 155 个对外别名；运行时
`hikerApiNames` 导出 176 个名称。后者包含 Java 方法名与兼容别名，例如
`parseDom`/`pd`、`fetchCache`/`fc`、`addListener`/`listen`。

结论：

1. 883 中带 JS 注解的对外名称没有缺失。
2. 真实语料中实际命中的 122 个 API 均存在可调用实现。
3. “存在”不等于所有 Android 系统能力完全等价。平台系统能力单独列在下方。

### 2.1 核心能力

以下能力已按 Hiker 数据流或宿主行为接入，并有定向测试或真实规则验证：

- 结果与列表：`setResult`、`setHomeResult`、`setSearchResult`、
  `setPreResult`、`setStrResult`、`setError`、`addItemBefore`、
  `addItemAfter`、`updateItem`、`deleteItem`、`deleteItemByCls`。
- 网络：`fetch`、`request`、`post`、`fetchCookie`、`fetchPC`、`postPC`、
  `fetchCache`、`cacheM3u8`、`downloadFile`、WebView 取码和执行网页规则。
- 存储：`getItem`、`setItem`、`clearItem`、公开变量、普通变量、规则变量、
  变量键枚举和清理。
- 文件：读写文本、Base64/Hex、文件信息、列表、目录、复制、重命名、删除、
  本地媒体扫描、EPUB 元数据/目录/正文。
- DOM：`pdfh/pdfa/pd/pdfl`、`parseDomForHtml/Array`、`xpath/xpathArray`。
- 编解码和加密：URL 编解码、Base64、MD5、AES、DES/3DES、RSA、
  HMAC、PBKDF2、CryptoJS 主要对象和私有 JS 编解码。
- 页面动作：刷新、返回、关闭、标题、页面封面、复制、Toast、确认框、
  选项框、倒序、定时器和监听器。
- Hiker URL 工具：`$$$()`、`$$$.toString()`、`$$$.require()` 及
  `rule/lazyRule/input/confirm/select/x5Lazy/webLazy`，脚本运行时和
  WebView 注入环境保持同一接口形状。
- 云剪贴板：解析、上传和系统剪贴板回读；云剪贴板 6 为当前默认推荐。
- WebDAV、二维码、目录分享、APK/JS 包内模块加载。

### 2.2 已提供安全降级或平台受限

这些 API 已注册且调用不会导致 “not a function”，但不能宣称与 Android 海阔
视界逐项完全等价：

| API | 当前行为 | 限制 |
| --- | --- | --- |
| `loadJavaClass`、`findJavaClass`、`initChaquopy` | 返回空并记录警告 | 不加载任意 Java/DEX/SO，也不启动 Chaquopy |
| `openAppIntent` | 返回 `"false"` | Windows/iOS/macOS 没有 Android Intent |
| `startQRScanPage` | 安全空操作 | 依赖 Android 相机扫码页 |
| `publishRule` | 安全空操作 | 依赖海阔账号和用户云仓库发布脚本 |
| `getCurrentActivity` | 返回同签名 shim | Android 真 Activity 反射能力不可跨平台复制 |
| `justTestSign` | 返回 `"false"` | 尚未复刻海阔内置 ECDSA 持久密钥签名 |
| `refreshReadData` | 当前宿主安全接收 | 尚未驱动所有自定义阅读正文自动续页 |
| `refreshVideoSource`、`refreshVideoUrl` | 当前宿主安全接收 | 播放器换源仍以壳子统一播放路由为主 |
| `refreshX5WebView`、`refreshX5Desc` | 当前宿主安全接收 | 不模拟海阔 X5 容器内部刷新事件 |
| `setLastChapterRule` | 当前宿主安全接收 | 章节更新标题不写回规则 UI |
| `setPageParams` | 当前宿主安全接收 | 不持久修改当前页面参数快照 |
| Web 代理规则增删/刷新 | 保留接口 | 不复刻海阔浏览器代理规则管理页 |
| `getHomeSub` | 返回 `[]` | 尚未暴露订阅记录为 Hiker 期望结构 |
| `isLogin` | 固定返回 `true` | 与 883 行为一致，但源影没有海阔账号登录态 |
| `checkPrivacyPassword` | 固定通过 | 没有海阔“秘密空间”隐私密码 |
| `getPastes` | 只返回当前已验证可上传的三家 | 883 另含依赖 WebView/Cookie 的云剪贴板站点 |

Android 专属的 Java/Intent/扫码/发布能力属于明确接受的功能损失；不能通过
JavaScript 引擎本身补齐。

## 3. 组件覆盖结果

`ArticleColTypeEnum.java` 共有 57 个组件，剔除 `header`、`footer` 后导出
55 个 `col_type`。当前 `HikerColTypeTable`：

- 57 项代码、声明顺序、`itemType`、`leftRight`、竖屏 `span`、横屏
  `landSpan` 与 883 一致。
- `getColTypes()` 返回 55 项且顺序一致。
- 57 种组件都能进入渲染器，未知类型安全回落到 `movie_3`。
- 首页、二级页、搜索页、输入、选择、按钮、轮播、WebView、富文本、视频、
  分割线、空白块、三列/双栏/卡片等组件共用同一渲染入口。
- 首页分页、搜索分页、详情列表、线路切换和播放动作已进入统一控制器流程。

真实规则回归仍需承认两类差异：

- 部分源依赖 X5 容器内部行为或源码中的 `setPageParams` /
  `setLastChapterRule` 动态事件。
- 原生轮播、WebView 和沉浸式详情的行为由 Flutter 与目标 WebView 实现，
  在不同平台可能表现不同。

## 4. 真实 JavaScript 语料

扫描范围包括本地 74 条规则及备份中的实际 JS 文件，共 551 个脚本片段、
7,799,007 字节。实际命中 122/176 个注册 API。

高频调用：

| API | 命中脚本数 |
| --- | ---: |
| `setResult` | 272 |
| `require` | 271 |
| `log` | 177 |
| `request` | 171 |
| `toast` | 170 |
| `refreshPage` | 154 |
| `fetch` | 153 |
| `getMyVar/putMyVar` | 143/141 |
| `pdfh` | 67 |

实际语法分布：

| 语法/能力 | 命中片段 |
| --- | ---: |
| `let` | 291 |
| 箭头函数 | 256 |
| 模板字符串 | 90 |
| 解构 | 76 |
| spread | 63 |
| CommonJS | 47 |
| 可选链 | 17 |
| `XMLHttpRequest` | 13 |
| 空值合并 | 11 |
| Rhino 同步流 | 10 |
| `JavaImporter` | 7 |
| `async/await` | 4/5 |
| `class` | 3 |
| 动态 `import()` | 2 |
| generator | 1 |

语料中 true 的 Rhino 特例包括：

- `[a, b] => ...`：Rhino 接受，标准 JavaScript 必须写 `([a, b]) => ...`。
- `let state` 后又 `var state`。
- 参数名被函数体内 `let` 再次声明。
- `if (cond) let x = ...`。
- 文件级 `@js:` 前缀。

本轮已统一处理：

1. 所有脚本和模块先转换 Rhino 省略括号的数组解构箭头参数。
2. 仅在标准引擎编译失败时启用重复词法声明降级，不全量把现代 `let/const`
   粗暴改成 `var`。
3. `@js:` 与 `js:` 前缀都按 Hiker 脚本处理。
4. Base64、UTF-8、`btoa`、`atob`、MD5 改为纯 JavaScript 共享实现，
   不再依赖 `qjs_ultra` 的 `crypto.createHash` 或浏览器内建函数。
5. 兼容降级先做词法区扫描，只改代码区的明确冲突声明；字符串、注释、
   普通模板内容和正则字面量保持逐字不变。普通 `function` 与箭头函数体内
   的参数重定义分别按自身作用域处理，不跨函数污染。

## 5. 双引擎结果

Windows 上使用同一份 551 个真实脚本分别编译：

| 引擎 | 通过 | 失败 | 兼容降级后通过 |
| --- | ---: | ---: | ---: |
| `qjs_ultra` | 551 | 0 | 14 |
| `flutter_js` | 551 | 0 | 14 |

两套引擎的失败集合完全一致。Base64、MD5、Unicode 和 Rhino 语法降级探针均通过。
Windows debug 真机另外执行了 ES6 语义探针，两套引擎均通过块级作用域、
`const`、箭头函数、模板字符串、解构、默认参数、rest/spread、`for...of`、
`class`、generator、可选链、空值合并、`async/await` 和 Promise；验证的是
返回值语义，不只是 `new Function` 编译成功。

必须保留的限制：

- Windows 的 `flutter_js` 实际运行 QuickJS 后端，不是 iOS/macOS 的
  JavaScriptCore 真机。
- 因而不把本结果表述为“iOS/macOS 已完全验证”。
- iOS/macOS 后续接入仍必须重新验证 JavaScriptCore 的异步桥、定时器和
  WebView 回调时序。

## 6. 导入与云口令

- 单个普通 JSON 或单个云口令：只解析，不写库；自动打开编辑页并预填，
  用户修改分组等信息并保存后才进入规则库。
- 单个订阅 URL：仍走下载解析流程。
- 多个云口令：保留批量勾选导入，符合批量维护场景。
- 云剪贴板 6 是生成云口令的默认推荐值；菜单显示、默认上传和服务默认参数
  已统一，避免 UI 推荐值与实际 provider 不一致。

## 7. 交付判断

当前可以认定：

- 883 的公开 API 名称、155 个注解名称、57 个组件常量和 55 个导出组件均无遗漏。
- 本地真实语料命中的 122 个 API 均有实现。
- 551 个真实脚本片段在两套 Windows 后端下均通过编译与兼容降级。
- 影音、音乐、小说、漫画、资讯、工具类的主数据流可共用同一运行时和渲染器。

不能认定：

- 任意 Java/DEX/SO 脚本可在非 Android 平台运行。
- Android 海阔专有的账号、隐私空间、Intent、扫码和发布 UI 行为完全一致。
- 未实际导入的第三方云剪贴板站点全部可用。
- iOS/macOS JavaScriptCore 尚未完成真机运行验证。

## 8. 2026-12-11 共性回归

本轮修复按共性链路处理，没有为单个小程序增加域名、标题或脚本特判：

1. 脚本运行时和 WebView 均补齐 `$$$`，解决网页规则中的
   `ReferenceError: $$$ is not defined`。
2. `@lazyRule` 返回值统一进入媒体目标模型，支持直链、对象线路、
   `#headers=`、`@headers=`、`;{headers}` 和 `#isVideo/#isMusic` 标记。
3. lazyRule 只返回规则源码、嵌套排序脚本或 `error:` 时不再误入播放器，
   会走明确的失败/WebView 兜底路径。
4. 重新生成真实脚本语料：74 条规则、551 个片段、7,799,007 字节。
5. qjs_ultra：551/551 通过，14 个片段经 Rhino 兼容降级后通过。
6. flutter_js：551/551 通过，14 个片段经同一兼容降级后通过。

因此当前判断标准是“海阔公开语法和数据流能否通用执行”，而不是某个
示例源是否偶发可用。Android 专属 Java、Intent、隐私空间和账号发布能力
仍属于已记录的平台限制，不在 JavaScript 兼容层伪实现。

## 9. 2026-12-12 WebView、内置图片与伴随模块回归

本轮继续按共性运行链路修复：

1. `hiker://images/*` 不再被当作 HTTP 图片加载。背景图和常用图标分别映射到
   本地资源与语义图标，透明图片下不再叠加壳子自造的黑色遮罩。
2. `x5_webview_single` 的高度参数支持全部 `screen-N`，与 883 的
   `getHeightByExtra` 一致，不再只识别固定的 `screen-100`。
3. `@include` 导入的第三方模块在缺少伴随方法库时，会按配置里的
   `SrcJu.js` 地址加载同目录 `SrcJuMethod.js`。聚阅首页已从
   `getRely/getJuconfig` 报错恢复为 8 个功能项；歌词适配恢复为 39 个首页项。
4. 本地文件不存在时，`readFile` 按 Hiker 语义返回空字符串，不再产生大量伪警告。
   主文档 HTTP 4xx/5xx 会记录可见错误状态，不再只留下空白 WebView。
5. 默认 WebView 与内嵌 WebView 继续关闭横竖原生滚动条、禁止横向滚动并使用
   平台组合渲染；Windows debug 截图确认页面从内容区左边缘开始，没有额外框体。
6. Windows `flutter_inappwebview` 的 `dealloc InAppWebView` 是测试退出销毁
   platform view 时的 native 生命周期日志，不是页面崩溃。数字图书馆当前
   `https://z-lib.by/` 返回 HTTP 503，属于目标站点状态，壳子需展示错误态。

## 10. 组件样式、图片占位与默认图标审计

### 10.1 几何与布局基线

57 个 `col_type` 的枚举顺序、`itemType`、`leftRight`、竖横屏跨度和栅格单位
继续逐项对齐 `ArticleColTypeEnum` 和 `ArticleListAdapter`；57 种类型全部可进入
统一渲染器，未知类型回落到 `movie_3`。

已补充或重新核对的行为：

1. `line_blank` 和 `pic_1` 间隔使用主题感知颜色：浅色 `#F2F2F2`，深色
   `#2D2D2D`。
2. `movie_1_vertical_pic_blur` 的强模糊、遮罩、渐变和明暗主题收尾与 883
   `MovieOneBlurColHolder`/`addShadowForMovieOne` 对齐，具体见
   `docs/HIKER-DETAIL-HEADER-COMPONENTS.md`。
3. `fypage + @rule` 卡片优先执行卡片内联规则，不再被 `detail_find_rule` 抢占。
4. `java.lang.Thread.sleep` 不再是空操作，规则中的限流退避（例如青豆片单接口）
   按海阔语义真实等待后重试。

### 10.2 图片与图标占位

海阔 883 的占位分三类：

| 组件 | 海阔实现 | 源影实现 |
| --- | --- | --- |
| 普通图片/封面 | `shape_placeholder_radius`，`#F5F5F5`，圆角 `6dp` | `_HikerImage` 在首帧前显示同色圆角底；深色使用 `#2D2D2D` |
| `icon_2`、`icon_2_round`、`icon_3_fill`、`icon_3_round_fill` | Glide 缩略图 `icon_load_failed`，加载中和失败均显示 | 已移植 883 的 `icon_load_failed.svg` 作为占位和失败图 |
| `icon_4*`、`icon_5*`、`avatar` | 加载中灰色底叠加拼音首字母；失败后按位置循环 `shape_placeholder_radius_0..5` 六种彩色底并保留首字母 | 已移植六种颜色表和 883 的拼音首字母边界算法，加载/失败切换一致 |
| `hiker://images/placeholder` | `drawable/nothing`，透明无内容 | 返回空组件 |
| `hiker://images/icon_unknown` | `icon_unknown` 向量 | 已移植 `icon_unknown.svg` |

组件图片请求失败时不再统一绘制自造的 Material 破图图标，避免与海阔的灰色占位
或 `icon_load_failed` 产生二次视觉差异。

`ImageUrlMapEnum` 的 178 个唯一 `hiker://images/*` 地址已全部移植到
`assets/hiker/icons/`：

- 125 个 Android VectorDrawable 转为 SVG；
- 40 个 PNG、9 个 WebP、4 个 JPG 原样保留；
- 生成目录映射 `HikerBuiltinImageCatalog`，运行时不再优先使用语义 Material 图标。

海阔 883 的彩色失败占位色为：

```text
0 #cfc8fb  1 #f5ece7  2 #cee3fe
3 #ffd1d4  4 #ffdfb0  5 #aae2b1
```

颜色按当前列表项位置 `index % 6` 选择；`icon_2`/`icon_3_fill` 系列不使用这组颜色，
而是固定显示 `icon_load_failed`。

### 10.3 仍不能宣称“全部逐像素一致”的项目

- Android 独占的 Intent、Java 反射、扫码、隐私空间、账号发布等能力仍按既有
  安全降级处理。
- `#autoCache#/#cacheOnly#` 页面缓存、`#readTheme#/#autoReader#` 完整阅读
  交互仍属于后续能力，不应由组件样式修改冒充完成。
- 不同平台的字体渲染、WebView 内核和媒体播放器由系统能力决定，只能通过各平台
  真机截图验收，不能仅凭共享 Flutter Widget 认定逐像素一致。
