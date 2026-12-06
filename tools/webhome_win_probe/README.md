# 源影 WebHome 自检扩展

这个扩展用于验证 WebHome 扩展是否真正执行，以及运行页能否使用源影提供的兼容能力。

## 导入

1. 打开 Web 标签页并进入任意 Web 源。
2. 点击左上角当前源图标，再点击扩展图标，进入“WebHome 扩展”。
3. 点击“添加扩展”并选择“文件”。
4. 选择本目录的 `probe.js`。
5. 确保“WebHome 扩展总开关”开启。
6. 返回 Web 页面并重新加载。

## 预期结果

页面上方会出现“源影 WebHome 自检”面板：

- 绿色边框且 `FAIL=0`：扩展执行和基础兼容接口正常。
- 红色边框：面板会逐项列出失败接口。
- 页面完全看不到面板：扩展没有注入，优先检查扩展总开关、调试状态和页面重载。

面板检查以下能力：

- `window.__fmExt`
- `fm`、`ds` 命名空间
- GM 包装函数及 `GM_addStyle` 幂等
- `fm.res()` 使用 `/webResource`
- `fm.ui.getViewport()`
- `fm.ext.info()`
- `fm.site()`
- `--fm-chrome-mode` CSS 变量

## 自动验证

```powershell
$env:WEBHOME_DEVKIT_PATH='C:\Users\tinyd\Desktop\easytv-master\webhome-devkit'
flutter test --no-pub tools/webhome_devkit_integration_test.dart
flutter test --no-pub
```

自动测试验证解析、注册、包装和脚本语法；页面内面板验证 Windows WebView 中的实际注入效果，两者需要同时通过。

## 注入时机与依赖测试

导入 `timing.manifest.json` 后会运行四个扩展：

- `yuanying-timing-start`：`document-start`，记录 `loading` 阶段。
- `yuanying-timing-end`：`document-end`，记录 DOM 完成阶段。
- `yuanying-timing-dependent`：依赖上面的 1.0.0 共享扩展，验证依赖先执行。
- `yuanying-timing-idle`：约 600ms 后汇总并显示 `WEBHOME TIMING PASS`。

依赖写法：

```json
"depends": ["yuanying-timing-start@>=1.0.0"]
```

被依赖扩展必须：

- 存在且 ID 完全一致；
- 已匹配站点并启用；
- 版本满足依赖表达式；
- 注入时机不晚于使用方。

依赖机制只保证依赖代码先注入同一页面，不会自动导入模块或导出对象。
共享库应主动把需要复用的对象挂到 `window`，使用方再读取。

## 为什么不优先选择 manifest

扩展管理页的“文件 → manifest”会保存导入当时的 manifest 内容。修改磁盘上的 manifest 后，
需要在管理页重新导入才会更新。旧测试版本还带有只匹配“Web源演示”的 `cspKeyRegex`，
容易在其他源上造成“没有生效”的误判。

直接选择 `probe.js` 会把脚本内容内嵌到扩展中，不依赖 manifest、相对路径或匹配规则，
更适合先判断 Windows WebView 是否能够执行 WebHome 扩展。
