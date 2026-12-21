# 海阔规则兼容与历史数据修复

## `hiker://page` 参数

点击规则列表项进入 `hiker://page/...` 时，`item.extra` 会作为 `MY_PARAMS`
传入目标页面。典型例子是 `dm盒子` 的文档入口：

```json
{
  "url": "hiker://page/doc#immersiveTheme#",
  "extra": { "docType": "help" }
}
```

页面脚本必须能读取 `MY_PARAMS.docType`，否则会错误进入 API 文档分支。

## 规则共享文件自愈

`hiker://files` 下有两类可以确定修复、且会互相影响的规则文件：

- `rules/DuanNian/MyParse.json`：旧版 `dm盒子` 初始化逻辑可能写入可由前缀
  JSON 完整解析、但尾部多出裸 `x1` 的内容。`MyField` 使用 `eval` 读取时会触发
  `ReferenceError: x1 is not defined`。应用会在启动和文件读写时移除这个确定尾部。
- `Thomas/gcsp1999/theme/*/install.json`：初始化中断时可能只留下清单，没有对应
  `md5(themeName).json` 数据文件。发现清单引用不存在的数据文件时删除残缺清单，
  让 `歌词适配` 下次加载重新生成完整默认主题。

修复只匹配上述确定路径和结构，不改写普通 JSON、JS 或用户自定义主题数据。

## `hikerPop.js` 跨平台兼容

部分规则通过远程 `hikerPop.js` 直接访问 Android 的 XPopup / Android View API，
在 Flutter 和 QuickJS 中无法直接运行。加载该模块时，宿主提供跨平台兼容实现，
将以下常用交互映射到项目现有弹窗：

- `selectCenter`、`selectCenterIcon`
- `selectBottom`、`selectBottomRes`、`selectBottomResIcon`
- `selectCenterMark`、`selectBottomMark`
- `inputAutoRow`、`inputTwoRow`、`inputConfirm`
- `runOnNewThread`、`runOnUI`

选择或输入完成后会继续调用规则传入的回调。兼容层同时支持 QJS 与 flutter_js。
依赖 Android `JavaAdapter` 动态注入原生 View 的 `IconExtraMenu` 自定义外观不会
被渲染；其普通关闭句柄可用，但依赖该自定义按钮的规则内编辑入口不属于兼容范围。

## `fetchPC` / `postPC`

`fetchPC` 与 `postPC` 必须作为独立宿主方法发送，不能直接复用普通
`fetch` / `post` 的调用名。未显式提供 UA 时：

- `fetch` / `post` 使用移动端 UA。
- `fetchPC` / `postPC` 使用电脑端 UA。

`歌词适配` 的酷我标签接口先用 `fetchPC` 获取 Cookie，再计算 PC Token 和
Secret。此前两个方法共用普通 `fetch`，导致接口返回 400、标签数据为空，
页面最终只显示“程序默认”或“网络异常”。

## Rhino eval 与页面模块作用域

歌词适配还存在两处 QJS/标准 JavaScript 与 Rhino 的作用域差异：

- 使用 `eval` 的规则顶层 `let/const` 在 Rhino 中可被直接 eval 的辅助函数重新赋值；
  标准引擎会因 TDZ 报 `data is not initialized`。兼容转换仅在脚本确实调用
  `eval` 时把词法声明放宽为 `var`。
- `hiker://page` 模块的顶层声明会被其他模块访问，例如酷我模块声明的
  `this_platform` 会被公共 `lib` 使用。CommonJS `new Function` 默认把这些声明
  封闭在模块内，现在模块体执行完成后会把顶层声明发布到共享全局。

这两个修复共同保证歌词适配默认主题、平台标签和公共格式化函数在同一规则上下文中工作。

## `setPreResult` 临时 loading

规则可以用 `setPreResult()` 先显示带 `extra.cls=loading_gif` 的临时加载项，数据完成后
再调用 `deleteItemByCls('loading_gif')`。宿主原地操作现在会优先修改已设置的最终
结果，其次修改尚未合并的 `preData`；因此首次加载完成后临时 loading 会被真正删除，
不会在最终 `setResult()` 中残留。

## 首页模糊卡片

`card_pic_2`、`card_pic_2_2` 在 `desc` 为正数时先缩放并模糊背景，再覆盖
`#80808080`（50% 灰）遮罩，这与海阔 883 的 `bindBlurImg` 一致。收藏卡片标题支持：

```js
@js:'““””我的收藏\n\n\<small>'+collection.length+'条珍藏</small>'
```

标题使用规则富文本解析，不人为限制行数，因此标题和珍藏数量可同时显示。
`card_pic_2_2` / `card_pic_2_2_left` 使用 883 的原图卡片分支，不应用
`card_pic_2` 的模糊和灰遮罩，避免默认主题的四个快捷卡片变暗。

## 小程序收藏与内容收藏

海阔 883 的小程序长按菜单没有“收藏小程序”。海阔的收藏对应视频、音乐、
漫画、阅读等内容记录，即 `hiker://collection`。源影已移除小程序 Tab 和管理
卡片中的“收藏此小程序”按钮，避免和内容收藏混淆；旧 `favoritesBox` 数据只在
规则重命名时兼容迁移，不再提供入口或参与排序。

## `hiker://images` 内置图片

`hiker://images/name` 是只读的打包资产协议：取最后一段名称、去掉扩展名，然后
先查内置资源目录，再查语义图标回退。它不与 `hiker://files` 用户目录共用。
开发者手册新增“图标与图片”分类，列出首页图片、搜索图标、规则类型图标、
回退规则以及 `colPicUrl`、`topPic` 与内置图片的关系。

## Java 网络与大整数兼容

`Packages.java.math.BigInteger` 现在提供与 Java 同语义的加减乘除、取模、模逆、
位长、位移、比较和十六进制转换，不依赖目标引擎是否包含原生 `BigInt`。因此
QuickJS 与 flutter_js 都能执行采用 Java BigInteger 的 P-256 握手和签名脚本。

`Packages.java.net.URLConnection` 同步补齐 `setInstanceFollowRedirects`、
`getErrorStream`、`disconnect`，并继续复用宿主的二进制 HTTP 请求。这修复了
`爱看剧场` 在进入数据接口前因方法缺失出现的 `TypeError: not a function`，
不使用小程序标题或接口域名做分支。

同时修正两个会让请求“看似发出、实际参数错误”的基础问题：

- `ByteArrayOutputStream.write(number)` 必须把单个数值写成一个字节，不能只接受数组。
  此前 `toBytes(number)` 返回空数组，导致 POST 实际发送 `Content-Length: 0`，
  服务端因此返回设备注册参数错误。现在会按原字节发送完整 JSON 请求体。
- 不伪造阻塞 URL-safe 解码的 `java.util.Base64`。规则使用的 `ZDV1` 信封包含
  `-`、`_`，Java 标准解码抛错后应回落到脚本自带的 URL-safe Base64 实现；兼容层
  现在遵循这一行为，注册后可正常解开 `server_pub` 和设备主密钥。

本机真实规则在 qjs 下已走通 `enroll+seal ok`，并从接口解析出影片列表，首屏包含
`云初令`、`凡人修仙传`、`现在就出发第四季` 等真实数据，而不是只验证签名数学结果。

`[aikan]` 日志均来自该小程序规则自身的 `zyLog()` / `log()`，例如设备身份、登录、
签到、详情和广告奖励分支；宿主没有为爱看剧场注入额外日志。兼容层只负责正确执行
这些规则调用。

选集 lazyRule 会返回
`直链#isVideo=true#;{User-Agent@...}`。该结果是播放目标，不能再次交给同规则的
`detail_find_rule`。现在 lazyRule 返回后会先解析 `isVideo/isMusic` 标记、直链和紧凑
请求头，再进入项目通用的 `AppPages.detail`，复用通用视频详情页的线路、选集与播放
能力；普通网页和未标记地址仍保持原路由逻辑。

## `@import=js` 专用云口令

剪贴板内容含 `@import=js:` 时按海阔 883 `AutoImportHelper.couldCloudImport`
语义处理：

- marker 前内容的最后一行作为脚本 `input`；
- 从脚本内的 `hiker://page/...rule=xxx` 解析接管的小程序；
- 在目标规则上下文中执行脚本；
- 脚本返回 `hiker://page/...` 时关闭当前导入弹窗，切换到目标小程序并打开返回页面。

例如聚阅口令会执行其 `import` 页面并进入
`hiker://page/importConfirm?...rule=聚阅`，后续由聚阅自身的导入确认页处理，
不再被当作普通规则 JSON 拒绝。

配置中的远程 `SrcJu.js` 基础模块会在每次执行上下文初始化时预加载。聚阅的
`SrcJuMethod.js` 等子模块因此能直接调用主模块暴露的 `getJuconfig` 等函数，
与海阔同一页面引擎保留模块全局函数的语义一致。

## 云剪贴板分享格式

云剪贴板 2、5、6 上传成功后，在裸地址后追加 883 的展示信息：

```text
云6oooole/xxxxxx/oow789oioubjhrmr

小程序：爱看剧场
```

解析端仍先取第一段云地址并清理末尾反斜杠，再读取最多间隔四行内的
`小程序：名称` 或 `插件：名称`。名称仅用于展示和导入提示，不参与地址解析。

## 页内渐进加载与图标选择器

`setPreResult` 不只保存最终返回值。根页刷新时，它会在规则仍在运行时把临时页面
推送给当前控制器；聚阅切换爬虫源把 `loading_gif` 项放进 `setPreResult`，数据
完成后删除该项再调用 `setResult`，因此宿主只显示源规则给出的一份局部 loading，
再原位替换为最终分类和列表。`pic_1_center + cls=loading_gif` 使用透明图片层，
不会叠加普通网络图片的灰色占位背景。

`hiker://page/...` 分类页切换不消费这份临时 loading：旧分类和列表会保持可见，
直到最终 `setResult` 到达后一次替换，不会先清空页面，也不会同时出现规则动画、
底部圆环或中央遮罩。已经有渐进条目时，宿主自己的底部进度条也会隐藏，避免重复。

内容页的 loading 策略与海阔页面行为对齐：

- 首次页面没有条目时，在页面主体内显示加载状态；
- 从列表进入二级详情时可以保留中央加载提示，避免旧列表被误认为详情内容；
- 首页刷新、搜索、分页和 `lazyRule` 交互保持原页面可见，使用规则返回的渐进条目
  或页内/底部局部进度；
- 规则调用 `showLoading/hideLoading` 时，在所属内容页内显示局部反馈，不再调用
  全局 SmartDialog。

`hikerPop.selectBottomResIcon` 会保留 `iconList` 的标题和图标，回调参数按 883
兼容插件约定为 `{icon, title, url}`。选择器复用小程序统一选择面板：展示图标与
标题，传入 `extraInputBox` 时支持本地搜索过滤和初始关键字；选项不超过 24 项时
使用可搜索的中央网格，超过 24 项时自动改为可拖拽底部网格。列数取规则的
`columns` 参数，不再固定为三列；带图标的标题严格单行显示，超长名称使用省略号。

## 聚阅 X5 全幅封面详情头

聚阅新版接口通过 `x5_webview_single` 承载 `片名/图片/年份/类型/状态`，原网页的
布局是整张封面铺满详情头背景，标题和元信息覆盖在底部渐变层上。宿主会把这类
简单 X5 封面数据转换为 `fullCoverDetailHeader`：

- 前景封面按 cover 全幅填充，背景另叠一层 20% 不透明度的轻微模糊环境图；
- 底部渐隐到当前主题的 surface，亮暗主题都不出现硬切背景；
- 标题位于左下，最多两行；年份、类型、状态作为独立元信息项排列；
- 不绘制 `movie_1_vertical_pic_blur` 的 95×130 左侧海报。

通用规则明确返回 `movie_1_vertical_pic_blur` 时仍保留 883 原有的左海报、右文字
布局；全幅转换只针对 X5 封面数据被宿主本地化后的专用视图。

## 聚阅规则状态的来源

聚阅的“显示快速分组”来自它自己写入的
`hiker://files/rules/Src/Juyue/juItem.json`，爬虫源集合来自
`hiker://files/rules/Src/Juyue/jiekou.json` 及对应接口文本。海阔旧备份中
`Juyue.显示快速分组` 为 `1`，并保存了 317 条接口；源影当前数据目录里的
`juItem.json` 缺失，`jiekou.json` 只有两条，所以会出现缺少一级分组栏和选择器
只剩两项。这只是规则私有状态的差异，不应通过识别“聚阅”标题或写死接口列表来
补页面；需要时由聚阅自身管理页开启分组，或从可信的规则数据备份恢复对应目录。

切换爬虫源时，聚阅会先遍历 `listMyVarKeys()` 并清除旧的“一级源接口信息”，再写
`config.json` 并刷新。宿主现在按完整的 `hiker.var.my.<规则名>@` 命名空间列出并
删除这些变量；此前只匹配 `<规则名>@`，导致列表永远为空，新页面继续使用旧源缓存。

聚阅详情页的线路、排序、分页按钮都是点击项的 `lazyRule`，执行时会携带按钮自身的
`extra`。交互参数只属于本次 `eval`，不能覆盖当前详情页的 `_activeParams`。此前
线路点击把详情页原始的 `MY_PARAMS.data` 覆盖成线路按钮的 `cls/id`，刷新后的
`erji()` 从 `MY_PARAMS.data` 取不到爬虫源对象，在 `jkdata.name` 处抛错，所以
界面没有响应。现在详情刷新保留原始页面参数，线路变量写入后可以立即重新渲染并
切换高亮与选集。
