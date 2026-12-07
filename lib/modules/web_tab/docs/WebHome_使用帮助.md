# WebHome 扩展使用帮助

> 适用功能：Web Tab 的 WebHome 源与扩展管理  
> 参考实现：`easytv-master/webhome-devkit`

## 一、先理解：源和扩展不是一回事

WebHome 使用两层对象：

1. **WebHome 源**：一个真实网页地址，例如 `https://pomo.mom/`。它决定 Web Tab 打开哪个网站。
2. **WebHome 扩展**：注入到这个网页里的 JavaScript，用来增加 App 播放按钮、改造详情页、捕获网盘链接等。

只有先添加 WebHome 源，扩展才有目标网页可以注入。

源影有两类扩展入口：

| 扩展类型 | 保存位置 | 适用场景 | 是否需要单独添加源 |
|---|---|---|---|
| 站点级扩展 | WebHome 源的 `extensions` 字段 | 只服务这一个网站 | 否，随源保存 |
| 用户扩展 | WebHome 扩展管理页 | 自己维护，可匹配一个或多个站点 | 是，先有 WebHome 源 |
| 全局扩展 | 点播配置根级 `webHomeExtensions` | 配置作者随配置批量下发 | 是，通常通过配置导入 |

### 默认启停规则

- 站点级扩展默认启用。
- 用户扩展默认启用。
- 全局扩展默认禁用，需要 `"enabled": true`。
- 扩展管理页顶部的总开关关闭后，站点级、用户级和全局扩展都不注入。

### 系统能力开关

扩展管理页的“系统能力”区域控制 Web Tab 原生功能：

- **媒体嗅探**：控制视频直链检测、嗅探浮钮和嗅探结果。
- **网盘链接检测**：控制网盘链接扫描和网盘浮钮；推送仍使用现有 `push_agent` 源。

这两个开关默认开启，不受“WebHome 扩展总开关”影响。关闭后会清空当前检测结果并立即停止上报；重新开启时会重扫当前页面已有资源。

## 二、五分钟快速开始：给 Pomo 添加扩展

示例来自：

```text
webhome-devkit/examples/extensions/pomo/pomo.manifest.json
webhome-devkit/examples/extensions/pomo/pomo.mom.js
```

### 1. 添加 Pomo WebHome 源

1. 打开底部 **Web** Tab。
2. 点击顶部当前源名称，打开“切换 Web 源”。
3. 点击右上角 **+**。
4. 填写：
   - 显示名称：`Pomo`
   - WebHome 网址：`https://pomo.mom/`
   - 站点 Key：`pomo`
   - 页面模式：先选 `普通模式`
   - 站点扩展：暂时留空
5. 保存并切换到 Pomo。

此时 Pomo 已经作为 WebHome 源出现在 Web Tab，但还没有扩展增强。

### 2. 添加 Pomo 扩展

1. 再次打开源切换弹窗。
2. 点击扩展按钮，进入 **WebHome 扩展** 管理页。
3. 点击 **添加扩展**。
4. 选择 **文件**。
5. 选择：

```text
webhome-devkit/examples/extensions/pomo/pomo.manifest.json
```

桌面端会自动以 manifest 所在目录解析其中相对的 `./pomo.mom.js`。

如果使用 **手动填写**，也可以直接粘贴 `pomo.mom.js` 的内容，并在“匹配站点”中勾选 Pomo。

### 3. 验证是否生效

1. 返回 Web Tab，源会自动重新加载。
2. 进入扩展管理页。
3. 点击右上角 **调试状态**。
4. 选择 Pomo。
5. 应看到 `pomo-native-router` 状态为 `ready`。

如果状态是 `unmatched`，检查扩展的 `cspKeyRegex` 是否匹配站点 Key；这里应匹配 `pomo`。

## 三、四种添加扩展方式

管理页的 **添加扩展** 提供四种入口。原“代码”和“表单”能力完全相同，现已合并为“手动填写”。

### 1. 链接

适合：

- 远程 JS 地址
- 远程 manifest JSON 地址
- GitHub Raw、CDN 或自建 HTTP 服务

只接受 `http://` 或 `https://` 地址，不接受本地 `file://`。

示例：

```text
https://example.com/webhome/pomo.manifest.json
```

如果 manifest 中包含：

```json
{
  "extensions": [
    {
      "id": "pomo-native-router",
      "js": ["./pomo.mom.js"]
    }
  ]
}
```

`./pomo.mom.js` 会相对 manifest URL 解析。

本地 DevKit 想测试“链接”方式时，可以在 DevKit 根目录启动本地 HTTP 服务，然后填写对应 `http://127.0.0.1:端口/...manifest.json` 地址。

### 2. 文件

适合：

- 本地 `.js`
- 本地 `.css`
- 本地 `.json` manifest
- DevKit 中的完整案例

处理规则：

- `.js`：作为内联 `code` 保存。
- `.css`：自动包装为 `GM_addStyle(...)`。
- `.json`：读取 manifest，并记录 `sourceBase`，用于解析相对 `js` 路径。

**本地 JSON manifest 推荐始终使用“文件”方式。**  
直接粘贴带相对 `js` 路径的 manifest 时，系统无法知道这些相对路径位于哪个目录。

Android 文件选择器可能只提供缓存副本；如果 manifest 引用了同目录其他文件，优先在 Windows、macOS 或桌面环境导入，或者直接选择单个 JS 文件。

### 3. 手动填写

适合：

- 粘贴 JS 内容
- 同时填写扩展版本、依赖、注入时机和匹配站点

表单字段：

| 字段 | 作用 |
|---|---|
| 扩展名称 | 管理页展示名称 |
| 版本 | 供其它扩展通过 `depends` 检查 |
| 依赖扩展 | 每行一个，例如 `shared-lib@>=1.0.0` |
| 注入时机 | `document-start` / `document-end` / `document-idle` |
| 匹配站点 | 生成精确的 `cspKeyRegex` |
| JavaScript 代码 | 实际注入内容 |

依赖约束：

- 被依赖扩展必须已匹配、启用并成功加载。
- 依赖扩展的注入时机不能晚于使用方。
- 循环依赖会让相关扩展标记为 `skipped`。

### 4. JSON

适合：

- 粘贴一个扩展对象
- 粘贴完整 manifest
- 从配置作者处复制扩展 JSON

单个扩展示例：

```json
{
  "id": "my-site-router",
  "name": "My site router",
  "version": "1.0.0",
  "runAt": "document-end",
  "cspKeyRegex": ["^my-site$"],
  "js": ["https://example.com/my-site.js"]
}
```

manifest 示例：

```json
{
  "extensions": [
    {
      "id": "my-site-router",
      "name": "My site router",
      "version": "1.0.0",
      "runAt": "document-end",
      "cspKeyRegex": ["^my-site$"],
      "js": ["https://example.com/my-site.js"]
    }
  ]
}
```

如果 `js` 使用相对路径，请改用“文件”导入 manifest。

## 四、站点匹配：为什么扩展没有注入

扩展通过 `cspKeyRegex` 匹配 WebHome 源的 **站点 Key**，不是匹配域名。

例如 WebHome 源 Key：

```text
pomo
```

匹配规则：

```json
["^pomo$"]
```

注意：

- `^` 和 `$` 表示完整精确匹配。
- `pomo`、`my-pomo`、`pomo-demo` 都会匹配正则 `pomo`。
- 只想匹配 `pomo` 时应写 `^pomo$`。
- 排除站点使用 `excludeCspKeyRegex`。

站点 Key 在“添加 WebHome 源”时填写。若不填写，系统会自动生成。

### 推荐匹配方式

- 普通用户：在扩展表单中直接勾选“匹配站点”。
- 配置作者：使用精确正则，例如 `"^pomo$"`。
- 全局扩展：必须填写 `cspKeyRegex`，否则不会生效。

## 五、站点级扩展

站点级扩展随 WebHome 源保存，不需要进入用户扩展管理页再次匹配站点。

在“添加/编辑 WebHome 源”中找到 **站点扩展（可选）**，可填写：

```json
[
  "https://example.com/site.js"
]
```

或：

```json
[
  {
    "id": "site-router",
    "name": "Site router",
    "runAt": "document-end",
    "js": ["https://example.com/site.js"]
  }
]
```

站点级扩展适合：

- 只为一个 WebHome 源服务
- 网站改版后跟着源一起维护
- 不希望出现在通用用户扩展列表里

## 六、全局扩展与配置导入

配置作者可以在点播配置根级写：

```json
{
  "sites": [],
  "webHomeExtensions": [
    {
      "id": "pomo-enhance",
      "name": "Pomo enhancement",
      "version": "1.0.0",
      "runAt": "document-end",
      "cspKeyRegex": ["^pomo$"],
      "manifestUrl": "https://example.com/pomo.manifest.json",
      "enabled": true
    }
  ]
}
```

通过“手动源管理 → 配置导入”导入后：

- `sites` 进入手动源列表。
- `webHomeExtensions` 保存为 WebHome 全局扩展。
- 全局扩展默认禁用；配置显式写 `"enabled": true` 才会启用。

全局扩展适合批量下发，不适合无范围脚本。未写 `cspKeyRegex` 的全局扩展视为未匹配。

## 七、注入时机怎么选

| runAt | 使用场景 | 注意事项 |
|---|---|---|
| `document-start` | 需要尽早 Hook `fetch`、XHR、播放器、全局变量 | DOM 可能尚未存在，脚本必须容忍 |
| `document-end` | 给详情页加按钮、读取 DOM、处理资源列表 | 最常用 |
| `document-idle` | 页面首屏较慢，希望等主要渲染结束 | 延迟约 600ms |

推荐默认使用 `document-end`。只有确实需要提前 Hook 时才用 `document-start`。

## 八、状态与调试

扩展管理页右上角 **调试状态** 会显示扩展注册结果。

| 状态 | 含义 |
|---|---|
| `unmatched` | 当前站点 Key 不匹配 |
| `disabled` | 总开关关闭或该扩展被禁用 |
| `matched` | 已匹配，正在准备资源 |
| `skipped` | 依赖、正则、资源加载等失败 |
| `ready` | 代码已准备完成，可注入 |
| `injected` | 预留的已注入状态 |

### 常见 skipped 原因

- `cspKeyRegex 无效`
- `缺少依赖 xxx`
- `依赖 xxx 未启用或未匹配`
- `依赖 xxx 版本不满足`
- `依赖 xxx 的注入时机更晚`
- `扩展依赖存在循环`
- `扩展资源加载失败`

调试面板同时显示最近扩展日志。日志中的 Token、Cookie、密码等常见敏感字段会被脱敏。

## 九、使用 DevKit 本机案例

DevKit 当前包含四个完整扩展示例：

| 示例 | 站点 | 注入时机 | 推荐导入方式 |
|---|---|---|---|
| `pomo` | `https://pomo.mom/` | `document-end` | 文件选择 manifest，或粘贴 JS |
| `gying` | Gying 对应站点 | `document-start` | 文件选择 manifest，或粘贴 JS |
| `ymvid` | Ymvid 对应站点 | `document-end` | 文件选择 manifest，或粘贴 JS |
| `dm-xueximeng` | 学习梦对应站点 | `document-end` | 文件选择 manifest，或粘贴 JS |

同时包含九个扩展模板：

- `site-enhance-skeleton.js`
- `inject-play-buttons.js`
- `auto-resource-router.js`
- `pan-link-router.js`
- `inline-episodes.js`
- `media-sniffer.js`
- `page-analyzer.js`
- `site-cleanup.js`
- `tv-focus-helper.js`

## 十、自动测试 DevKit 案例

项目内提供独立集成检查：

```text
tools/webhome_devkit_check.ps1
tools/webhome_devkit_integration_test.dart
```

命令：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass `
  -File tools/webhome_devkit_check.ps1 `
  -DevKitPath "C:\path\to\webhome-devkit"
```

也可以设置环境变量：

```powershell
$env:WEBHOME_DEVKIT_PATH = "C:\path\to\webhome-devkit"
powershell -NoProfile -ExecutionPolicy Bypass `
  -File tools/webhome_devkit_check.ps1
```

依赖：

- Flutter 3.44.1
- Node.js，用于脚本和生成注入代码的语法检查

自动检查内容：

1. 扫描 DevKit 所有 `.manifest.json`。
2. 校验 manifest 中引用的相对 JS 文件真实存在。
3. 通过“链接 manifest”方式加载 Pomo。
4. 通过“JSON manifest”方式加载 Gying。
5. 通过“脚本文件/内联代码”方式加载 Ymvid。
6. 通过“表单 + 匹配站点”方式加载学习梦脚本。
7. 校验站点级 `extensions`。
8. 校验全局 `webHomeExtensions`。
9. 用 Node.js 对全部示例和模板 JS 执行 `node --check`。
10. 对源影生成的 `document-start/end/idle` 包装代码执行语法检查。
11. 检查能力展示首页引用的核心 `fm.*` API 是否存在于 SDK。

当前 DevKit 实测结果：

- 4 个 manifest 全部可解析。
- 13 个示例/模板 JS 文件全部通过语法检查。
- 上述六种导入路径全部通过。

说明：自动测试验证的是源影的导入、路径解析、包装生成和 JS 语法。具体网站 DOM、登录状态、防盗链和网络变化仍需要在目标站点人工验证。

## 十一、开发自己的扩展

最小扩展：

```json
{
  "id": "my-site-native-router",
  "name": "My site native router",
  "version": "1.0.0",
  "runAt": "document-end",
  "cspKeyRegex": ["^my-site$"],
  "code": "window.addEventListener('fmsdk', function () { console.log('ready', window.fm.site()); });"
}
```

推荐：

- `id` 固定且全局唯一。
- `version` 使用数字版本，例如 `1.0.0`。
- `cspKeyRegex` 精确限定站点。
- DOM 操作前检查元素是否存在。
- 使用 `fm.req()` 请求跨域接口，不要依赖页面 `fetch` 的 CORS。
- 播放调用优先使用 `fm.play()`、`fm.vodInline()`、`fm.pan.play()`。
- 重要逻辑加入 `try/catch`，失败时通过 `fm.ext.toast()` 给用户明确提示。

## 十二、推荐选择

| 目标 | 推荐方式 |
|---|---|
| 临时试用一个 JS | 代码 |
| 测试 DevKit 完整 manifest | 文件 |
| 配置作者远程分发 | 链接或全局 `webHomeExtensions` |
| 一个站点专用增强 | 站点级扩展 |
| 多个站点共用增强 | 用户扩展并多选匹配站点 |
| 需要版本/依赖管理 | 表单或 JSON manifest |
| 只在某个 WebHome 源下使用 | 站点级扩展 |

## 十三、常见问题

### 添加后没有任何变化

检查：

1. WebHome 总开关是否开启。
2. 当前 WebHome 源的 Key 是否匹配。
3. 调试状态是否显示 `ready`。
4. 页面是否需要刷新。
5. 扩展是否针对当前页面 DOM，而不是其它子页面。
6. 目标站点的网络、登录状态和防盗链是否变化。

### 本地 manifest 能导入，但扩展 skipped

检查 manifest 中 `js` 路径：

```json
"js": ["./pomo.mom.js"]
```

优先用“文件”选择 manifest，并确保 JS 文件和 manifest 在同一目录。

### 直接粘贴 manifest 后脚本加载失败

这是相对路径没有基准目录导致的。改用“文件”导入 manifest，或把 `js` 改成完整 `http(s)://` / `file://` 地址。

### 扩展在浏览器里正常，在 App 中不加载

检查页面源是否真的是 WebHome 源，站点 Key 是否一致，以及扩展是否依赖 `fmsdk` 后才执行。

### 更新扩展后没变化

1. 返回 Web Tab 会自动刷新当前源。
2. 也可以在顶部操作栏点击刷新。
3. 远程扩展可执行“清缓存”后重新加载。

### 清空站点扩展后旧脚本还在

编辑 WebHome 源，将“站点扩展”输入框清空并保存。保存会删除旧 `extensions` 字段。

## 十四、安全与备份

- 只添加可信 JavaScript；扩展可以读取当前网页数据并调用 App 桥接能力。
- 配置导出会过滤 WebHome 请求头中的 Cookie、Authorization、Token 等敏感字段。
- WebHome 全局扩展、用户扩展和扩展开关会进入应用备份。
- `webhome_ext/` 远程脚本缓存不进入备份，可通过“清缓存”重建。

