# 小程序分类/线路“全部”弹窗文本清洗待接入方案

- 状态：待接入，暂未修改业务代码
- 适用范围：小程序全部分类、全部剧集、全部线路及同类选择弹窗
- 相关实现：
  - `lib/modules/hiker/views/hiker_content_page.dart`
  - `lib/modules/hiker/widgets/hiker_form_items.dart`
  - `lib/modules/hiker/widgets/hiker_native_items.dart`
  - `lib/modules/hiker/widgets/hiker_bottom_sheet.dart`
  - `lib/modules/hiker/controllers/hiker_content_controller.dart`
  - `lib/modules/hiker/services/hiker_host_bridge.dart`
  - `lib/modules/hiker/services/hiker_text_sanitizer.dart`

## 1. 背景

小程序规则常把分类、线路、剧集标题写成富文本，例如：

```html
<font color="#FFFFFF"><b>真人剧</b></font>
‘‘’’<small><font color="#555555">电影</font></small>
```

这些内容在横向分类栏里通常有完整按钮样式，但直接用于“全部”弹窗会出现以下问题：

- 标签、颜色或背景样式不适合三列网格；
- 深色背景按钮携带白色文字，脱离原背景后可能不可见；
- 规则的背景色可能表达品牌色或按钮类型，不一定是“当前选中”；
- 未闭合标签、嵌套标签、实体编码和旧式颜色标记难以用简单正则稳定处理；
- 若依赖字体颜色区分选中项，会与“彻底清洗为纯文本”的目标冲突。

## 2. 当前临时行为

当前没有把弹窗标签统一清洗为纯文本，而是采用过渡处理：

- 普通 `scroll_button/flex_button` 不读取 `isSel`，避免点击后出现主题选中态闪动；
- 根列表 `_HeaderFilters` 的分类栏可以保留当前筛选样式，但展开弹窗固定不传选中状态；
- 原生 `floatingCategories` 不显示主题选中态；
- 普通按钮缺省使用源影明暗主题中性样式；
- 展开弹窗不穿透背景；
- 部分规则显式字体颜色会进入弹窗，深色背景按钮会按海阔行为改为纯文本中性色。

该行为解决的是“不能错误继承主题选中态和背景”，但标签本身仍可能包含 HTML 或旧式颜色标记，因此不是最终稳定方案。

## 3. 目标

### 3.1 必须保证

- 弹窗显示可读的纯文本分类名称；
- 点击后的返回值、匹配和跳转完全不变；
- 不因清洗异常导致选项消失、无法点击或跳转错误；
- 相同显示文本的多个选项仍可通过原始索引/对象正确区分；
- 明暗主题下使用弹窗自身的普通按钮颜色；
- 分类栏和线路栏本身的外观不被弹窗清洗逻辑改变；
- 清洗过程有长度上限、容错和兜底，不崩溃。

### 3.2 非目标

- 不保留规则定义的背景色；
- 不依赖规则字体颜色判断当前选中项；
- 不尝试还原规则原本的 HTML/CSS 排版；
- 不修改 `select://` 返回的原始 option、URL、Map 或索引；
- 不统一所有普通分类栏的视觉样式。

## 4. 海阔 883 行为依据

### 4.1 普通按钮

`ArticleListAdapter.bindForScrollButtonHolder` 和
`bindForFlexButtonHolder` 不考虑 `ArticleList.isSel()`：

- 点击后不会因为 `isSel` 追加主题色或选中背景；
- 按钮使用规则显式背景；缺少时使用默认按钮背景；
- 字体内容由规则标题和默认文字样式决定。

### 4.2 根列表筛选栏

`bindForHeaderHolder` 的分类栏本身可以显示当前筛选状态；展开弹窗时调用：

```java
new CustomCenterRecyclerViewPopup(context)
    .withTitle("请选择分类")
    .with(arrayList, 3, listener)
```

没有传递 `selectedIndex`，所以展开弹窗中没有规则背景或选中项样式。

### 4.3 深色背景按钮的展开弹窗

`lambda$bindScrollButtonExpandClick$5` 会在按钮背景较深时移除标题中的颜色标记，
以纯文本加入弹窗，避免白字落到浅色弹窗背景上。

## 5. 推荐架构

必须把“展示文本归一化”和“选中状态语义化”分开。

### 5.1 数据模型

继续使用展示和返回值分离的模型：

```dart
HikerChoiceEntry(
  value: originalValue,
  label: normalizedDisplayText,
)
```

- `value`：原始分类名、URL、索引、`HikerItem` 或原生入口 Map；
- `label`：仅供显示和搜索的清洗后纯文本。

严禁通过清洗后的 `label` 反查原始条目，例如：

```dart
values.firstWhere((item) => cleaned(item.name) == selectedLabel); // 禁止
```

应直接返回并消费 `entry.value`。

### 5.2 选中状态

- 普通分类/线路栏的 `isSel` 不传入展开弹窗；
- 只有规则显式提供可靠的 `selectedIndex` 或结构化选中 id 时，才允许显示弹窗选中态；
- 选中态由源影弹窗自己控制，例如主题强调文字或低强度 `primaryContainer`；
- 不从背景色、字体颜色或 HTML 样式推断当前项；
- 没有可靠选中语义时，所有选项保持普通状态，与海阔展开弹窗一致。

## 6. 文本清洗流程

待新增一个专用于选择弹窗标签的函数，不能直接复用当前
`hikerPlainText()` 的全部策略。建议流程如下。

### 6.1 输入限制

- 输入先转为字符串；
- 设置原始长度上限，例如 4096 字符；
- 超长输入在解析前安全截断，最终展示文本再限制到 200～500 字符；
- 上限值待产品确认。

### 6.2 HTML 容错解析

使用容错 HTML 片段解析器处理：

- 多层嵌套标签；
- 未闭合、错位标签；
- HTML 注释；
- `<br>` 和块级元素；
- 常见命名实体和数字实体。

移除 `script`、`style` 等非正文节点。只提取文本，不保留属性、链接和任何样式。

### 6.3 海阔颜色控制符

清理以下控制标记本身，而不是把颜色带入弹窗：

```text
““  ””
‘‘  ’’
```

需要覆盖标记被标签拆分的情况，例如：

```html
““<b>电影</b>””
```

清理后应得到 `电影`，不能保留引号或颜色标签。

### 6.4 空白与不可见字符

- `&nbsp;` / `\u00A0` 转为普通空格；
- 移除零宽字符 `\u200B-\u200D`、`\uFEFF`；
- `br` 或块级换行在普通分类名称中折叠为单个空格；
- 连续空白折叠；
- 去除首尾空白。

分类按钮建议保持单行，由 UI 使用省略号截断。

### 6.5 禁止的二次破坏

HTML 解析完成后，不应再无条件执行类似：

```dart
text.replaceAll(RegExp(r'<[^>]*>'), ' ');
```

解析器已提取的真实标签会被移除；再次按 `<...>` 正则删除，可能误伤实体解码后本来要显示
的正文或比较符号。转义标签是否继续清理必须作为显式产品规则处理，不能依赖二次正则。

### 6.6 空结果兜底

如果清洗结果为空，例如标题只有图片或损坏标签：

1. 优先使用原始标题的安全单行文本；
2. 仍为空时显示固定兜底文案，例如 `未命名分类`；
3. 原始 `value/url/index` 始终保留，不得跳过该选项。

## 7. 待确认的产品语义

接入前必须先确定以下规则。

| 问题 | 可选策略 | 建议 |
|---|---|---|
| 转义标签 `&lt;font&gt;` | 保留为可见文本 / 二次解析后移除 | 仅清理规则字体标记白名单，其他 angle-bracket 文本保留 |
| 连续弯引号 | 一律删除 / 仅成对控制符删除 | 只删除已知控制符，正常中文引号保留 |
| 清洗结果为空 | 显示原始安全文本 / 固定兜底 | 原始安全文本优先，固定文案兜底 |
| 最大展示长度 | 100 / 300 / 500 字符 | 300 字符安全截断，UI 再省略 |
| 字符换行 | 折叠为空格 / 保留换行 | 分类按钮统一折叠为空格 |
| 颜色是否保留 | 纯文本 / 保留主题强调色 | 最终目标为纯文本，选中态使用主题语义色 |

## 8. 接入点清单

后续接入时仅修改弹窗标签构造，不改分类栏控件本身。

| 入口 | 原始 value | 显示 label | 注意事项 |
|---|---|---|---|
| `_FilterRow._showExpanded` | 原始 `item.name` | 清洗 `item.name` | 回调必须传原始 name 和原始 url |
| `_ButtonGroup._showExpanded` | 原始 `HikerItem` | 清洗 `item.title` | 点击后仍用原 item.url/action；普通 scroll/flex 不继承选中态 |
| `_NativeFloatingCategoryRow._showExpanded` | 原始 entry Map | 清洗 `entry['title']` | `_entryItem` 必须读取原始 Map |
| `_handleHikerPopUiAction` | 原始 option index | 清洗 option title | 返回 index，调用方按原始 options 取值 |
| `HikerHostBridge._selectOption` | 原始 option index | 清洗 label | 返回 index，不能按 label 回查 |
| 搜索过滤 | 原始 value 不变 | 对清洗后的可见 label 做 contains | 重名项仍保留各自索引 |

不纳入本次接入：

- 普通分类栏/线路栏按钮外观；
- `select` API 的原始对象模型；
- 规则 URL、参数解析和跳转路由；
- 非小程序的通用列表文本。

## 9. 跳转安全约束

- 清洗函数只接收展示文本，返回展示文本；
- 不修改 `HikerItem.raw`、`url`、`actionUrl`、`item.name`；
- 不按清洗后的文本执行 `firstWhere`；
- 每个弹窗条目返回自身 `value`，重复显示文本也可以正确区分；
- 搜索只过滤展示列表，选择后仍返回对应原始条目；
- 超长截断只作用于 label，不作用于 value；
- 空兜底只作用于 label。

## 10. 测试矩阵

### 10.1 文本清洗

- 单层 `<font color="#FFFFFF">真人剧</font>`；
- 多层 `<font><span><b><big><small>` 嵌套；
- 未闭合 `<font color=red>电影`；
- 错位闭合 `<b><i>电影</b></i>`；
- `<br>`、`div`、`p` 分隔；
- HTML 注释、`script`、`style`；
- `&nbsp;`、`&amp;`、数字实体、emoji；
- `&lt;font&gt;` 转义标签策略；
- `““`、`””`、`‘‘`、`’’` 被标签拆分；
- 单个和连续两个以上中文弯引号；
- 零宽字符；
- 只有 `<img>` 的标题；
- 空字符串、纯空白、纯标签；
- 超长标题、极深嵌套；
- 清洗前后失败输入不得抛出未捕获异常。

### 10.2 跳转与值安全

- 清洗后通过原始分类名选择并刷新；
- 清洗后通过原始 `HikerItem.url/action` 跳转；
- 原生 entry Map 的 url/actionUrl 不变；
- 索引型 `select` 返回原始 index；
- 两个不同条目标题清洗后相同，仍返回各自 value；
- label 截断后 value/url 不截断；
- 兜底文案不影响点击。

### 10.3 UI

- 明暗主题下普通按钮对比度正确；
- 分类栏本身不被弹窗清洗逻辑改变；
- 全部分类/全部线路弹窗默认无选中背景；
- 无可靠 selectedIndex 时无伪选中态；
- 长文本单行省略，不撑破三列网格；
- 红果短剧、七味影视、河豚4K、天龙影院回归。

## 11. 验收标准

- 所有弹窗分类标签均为可读纯文本，不显示 HTML 标签或颜色控制符；
- 原始分类/线路/剧集点击、刷新和跳转结果与修改前完全一致；
- 不根据背景色或字体颜色猜选中项；
- 不出现背景穿透或深浅色对比失效；
- 对畸形输入永不崩溃，清理为空时有可点击兜底；
- Flutter 全量测试通过；
- 涉及文件 analyzer 无新增问题；
- Windows 真机完成典型入口与重复名称回归。

## 12. 当前结论

目前可以实现“常用规则输入稳定清洗且不破坏跳转”，但不能在未明确转义标签、弯引号控制符、空结果和长度上限语义前宣称
“任意畸形 HTML 都能无损清理”。因此该方案保持待接入状态，后续先确定第 7 节的产品语义，再实现独立清洗函数和测试。
