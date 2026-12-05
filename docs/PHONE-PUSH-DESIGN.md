# 源影手机推送

## 目标

手机与本机连接同一局域网后，通过扫码打开手机面板：

- 推送视频链接到本机播放。
- 在源影中搜索关键词。
- 预填接口名称和地址。
- 预填直播源名称、地址、UA、EPG 和台标地址。
- 向本机当前焦点输入框远程输入文字。

手机推送与首页“推送播放”是两个独立入口。首页推送负责当前应用内的直链、
本地文件、解析、网盘和磁力播放；手机推送负责跨设备输入。两者最终都使用
现有详情页和播放器，但不共享 UI 状态。

## 架构

```text
手机浏览器
  │ GET /push?token=...
  ▼
PhonePushServer
  │ POST /action
  ▼
PhonePushInbox
  ├─ PushRoutePlanner
  └─ PushRouteExecutor
       ▼
  AppPages.detail / searchResult / siteConfig
```

### 分层约束

- `PhonePushServer`：只用 HTTP、静态资源和令牌，不调用 GetX 或 Toast。
- `PhonePushInbox`：串行处理命令，检查 UI 状态并选择目标页面。
- `PushRoutePlanner`：同步、无网络、无 UI、无可变全局状态，只生成路由参数。
- `PushRouteExecutor`：唯一执行页面导航的位置。
- `PhonePushPage`：二维码、地址、服务状态和本机快捷播放。

## 协议

面板地址：

```text
http://<LAN-IP>:12347/push?token=<session-token>
```

动作接口：

```text
GET|POST /action
do=push&url=<内容>&mode=auto|direct|agent|magnet
do=search&word=<关键词>
do=setting&name=<名称>&text=<接口地址>
do=live&name=<名称>&url=<直播源地址>&ua=<UA>&epg=<EPG地址>&logo=<台标地址>
do=input&text=<文本>
```

GET query 和 POST form 等价。`/action` 必须携带二维码中的 token。

常用状态码：

- `200`：已投递到本机。
- `400`：参数或推送内容无效。
- `401`：token 错误。
- `409`：远程输入时本机没有焦点输入框。
- `422`：缺少 `push_agent` 或磁力环境不可用。
- `503`：本机 UI 尚未就绪。

## 推送分流

- `magnet:`：进入现有磁力详情。
- 明显媒体后缀：进入详情页直链推送模式。
- 非媒体 HTTP 链接：有 `push_agent` 时进入网盘/页面解析详情。
- 手机推送拒绝 `file://` 和本机文件路径。

接口配置与直播配置使用独立的待预填对象：

- `do=setting` 导航到接口配置页并预填点播接口。
- `do=live` 导航到直播配置页并预填直播源。
- 两者都只预填，不在手机端直接写入本机存储。

手机推送进入 `push_agent` 详情时携带 `phonePushAutoPlay=true`。该参数只对
当前详情控制器生效；其他入口不传该参数，保持原有自动播放设置。

## 生命周期

- 打开“设置 → 手机推送”时惰性启动服务。
- 离开二维码页后服务继续运行，便于点击手机面板后切到详情页播放。
- 应用进入 detached 状态时关闭服务并释放端口。
- 端口从 `12347` 起顺延到 `12360`。
- token 每次启动重新生成，不持久化。

## 测试

自动测试：

- `test/modules/push/phone_push_protocol_test.dart`
- `test/modules/push/push_route_planner_test.dart`
- `test/modules/push/phone_push_server_test.dart`

真机验收：

- 手机与 Windows/Android 同网段扫码。
- 推送 mp4、m3u8、网盘分享和磁力。
- 关键词搜索、接口预填、远程输入。
- 无焦点输入框时显示 `409` 提示。
- 首页原有直链、本地文件、解析、网盘、磁力推送无回归。
