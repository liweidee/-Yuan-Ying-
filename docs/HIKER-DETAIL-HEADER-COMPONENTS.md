# 海阔视界 883 小程序详情页头图组件与标识说明

## 1. 适用范围

本文仅整理**小程序详情页顶部封面区域**，不包含通用视频、音乐、漫画详情页。

依据：

- 海阔视界 883 反编译：
  - `ArticleListAdapter.bindForMovieOneBlurColHolder`
  - `ArticleListAdapter.bindForMovieOneColHolder`
  - `ArticleListAdapter.addShadowForMovieOne`
  - `ArticleListAdapter.getOptions`
  - `FilmListActivity.isImmersiveTheme/isFullTheme/isReadTheme/isGameTheme`
- [海阔标签文档](https://docs.189.tyrantg.com/docs/hikerview/help_tag.html)
- 源影实现：
  - `lib/modules/hiker/widgets/hiker_movie_items.dart`
  - `lib/modules/hiker/widgets/hiker_native_items.dart`
  - `lib/modules/hiker/views/hiker_content_page.dart`
  - `lib/modules/hiker/widgets/hiker_list_renderer.dart`

## 2. 顶部封面组件对照

### 2.1 `movie_1_vertical_pic_blur`

海阔 883 的 `MovieOneBlurColHolder`，也是普通小程序详情页最常见的封面样式。

| 项目 | 海阔 883 | 源影实现 |
| --- | --- | --- |
| 背景 | 封面强模糊铺满 | `_MovieBlurBackdrop` |
| 遮罩 | 浅色 `0x80FFFFFF`，深色 `0x80000000` | 一致 |
| 封面 | 左侧 `95×130dp`，圆角 `8dp` | 一致 |
| 标题/描述 | 右侧，标题 `16.5sp`，描述 `15sp` | 一致 |
| 默认顶部距离 | `85dp` | 一致 |
| 沉浸/全屏顶部距离 | 状态栏高度（无则 `21dp`）+ `64dp` | 一致 |
| 底部间距 | `12dp` | 一致 |

`extra.gradient` 默认为 `false`。只有规则显式传入：

```json
{
  "col_type": "movie_1_vertical_pic_blur",
  "extra": { "gradient": true }
}
```

才会绘制底部渐隐。渐变位置与海阔一致：

```text
0.0  0.2  0.4   0.6        0.8        1.0
0%   0%   0%    主题色50%   主题色100%  主题色100%
```

浅色最终过渡到当前主题的明色 `surface`，深色过渡到暗色 `surface`，避免与页面底色产生硬接缝。

### 2.2 `movie_1_vertical_pic`

海阔 `MovieOneColHolder` 的标准图文行：

- 左侧 `95×130dp` 封面。
- 右侧标题和最多三行描述。
- 背景为页面底色，不使用整宽模糊封面，也没有 `gradient` 行为。

若规则详情页第一项使用此类型，它按普通图文行展示；不能自行替换成模糊头图。

### 2.3 `nativeView.kind = movieDetailHeader`

这是源影的兼容扩展，不是海阔 883 官方 `col_type`。

用于把规则产出的结构化影片信息渲染成：

- 全宽封面背景。
- 背景向当前主题 `surface` 渐隐。
- 标题、原名、评分、年份地区、导演和主演。

该组件只在规则数据显式包含 `nativeView.kind = movieDetailHeader` 时启用，不影响官方 `movie_1_vertical_pic_blur` 或通用媒体详情页。

### 2.4 `x5_webview_single`

当 `desc` 包含 `auto` 时，整个页面主体直接交给 WebView：

- 没有 Flutter 原生头图渐变。
- 封面或头图由网页自身 CSS/HTML 决定。
- 页面标识只影响顶部栏和 WebView 可用高度。

## 3. 页面标识与顶部样式

页面标识只在二级页或 `hiker://page` 子页生效；首页不支持通过这些标识切换全屏/沉浸模式。

| 标识 | 海阔语义 | 顶部栏 | 头图顶部距离 |
| --- | --- | --- | --- |
| 无标识 | 普通二级页 | 正常 `AppBar` | `85dp` |
| `#immersiveTheme#` | 沉浸式二级页 | 顶部透明，滚动后毛玻璃，不占初始高度 | 安全区 + `64dp` |
| `#fullTheme#` | 全屏页 | 不显示普通顶部栏 | 安全区 + `64dp` |
| `#readTheme#` | 阅读模式，海阔同时视为全屏 | 不显示普通顶部栏 | 安全区 + `64dp` |
| `#autoReader#` | 自动阅读全屏别名 | 不显示普通顶部栏 | 安全区 + `64dp` |
| `#gameTheme#` | 游戏全屏模式 | 不显示普通顶部栏，右上角固定退出按钮 | 安全区 + `64dp` |
| `#autoCache#` | 自动页面缓存 | 不改变顶部栏或头图 | 不变 |
| `#cacheOnly#` | 仅读取页面缓存 | 不改变顶部栏或头图 | 不变 |

判定顺序：

```text
overlayToolbar = immersiveTheme
                 && !fullTheme
                 && !readTheme
                 && !autoReader
                 && !gameTheme

usesFullBleed  = fullTheme || readTheme || autoReader || gameTheme
usesGameClose  = gameTheme
```

`movie_1_vertical_pic_blur` 的 immersive 顶部距离在 `overlayToolbar || usesFullBleed` 时启用，与海阔 `FilmListActivity` 中 `isImmersiveTheme() || isFullTheme()` 再传给 Adapter 的逻辑一致。

## 4. 复制页面链接

执行页面时会从 URL 中移除功能标识，避免请求地址携带伪片段。复制链接不能直接复制清理后的 `currentUrl`，否则会丢失：

- `#immersiveTheme#`
- `#fullTheme#`
- `#readTheme#`
- `#autoReader#`
- `#gameTheme#`
- `#autoCache#`
- `#cacheOnly#`
- `#noHistory#` / `#noRecordHistory#`

当前实现由 `HikerContentController.copyablePageUrl` 返回执行前保留完整标识的来源 URL。

## 5. 尚未实现的部分

以下属于“标识已识别/已保留”，但对应能力尚未完整实现：

1. `#autoCache#`、`#cacheOnly#`：当前没有页面级磁盘缓存引擎，不影响视觉样式。
2. `#readTheme#`、`#autoReader#`：全屏布局已处理；点击翻页、音量键翻页、进度记忆等阅读交互未完整接入。
3. `#gameTheme#`：顶部栏和右上角固定退出按钮已处理；系统状态栏隐藏策略仍需按平台真机确认。
4. `nativeView.movieDetailHeader` 属于源影扩展，不属于海阔官方兼容范围。

## 6. 回归要求

改动详情头图时至少验证：

1. `movie_1_vertical_pic_blur` 有/无 `extra.gradient`。
2. 浅色和深色主题的收尾颜色都与页面 `surface` 一致。
3. `#immersiveTheme#` 只作用于二级/子页，首页普通顶部栏保持不变。
4. `#fullTheme#`、`#gameTheme#` 的顶部栏和固定退出按钮行为。
5. 复制链接保留完整标识。
6. 不修改通用视频、音乐、漫画详情页。
