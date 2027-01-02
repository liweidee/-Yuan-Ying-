# net_cloud 上游说明

`lib/modules/net_cloud/upstream/` 承接 GNU AGPL-3.0 许可的文析助手
（Wenxi）`2.4.5+245` 网盘实现。

- 上游项目：文析助手（Wenxi）
- 上游版本：`2.4.5+245`
- 许可证：GNU AGPL-3.0
- 业务范围：17 家普通网盘。GitHub、WebDAV 不在本模块产品范围内。

目录按源影业务模块管理：

- `upstream/`：Wenxi 网盘登录、账号、文件浏览、收藏、分享解析、上传与跨盘页面及其最小依赖闭包。
- `services/`：源影账号、下载、清理和设置服务。
- `adapters/`：源影播放器、音乐条、图片查看器与本地文件出口。
- `views/`：源影导航、iOS 顶部、主题和壁纸的薄包装。

源影修改点必须记录在本文件；不得把源影业务代码伪装成 Wenxi 上游代码。

## 移植边界

Wenxi 的播放器、BT/ED2K、局域网、资源搜索、GitHub、WebDAV、应用更新、
备份和远程控制不属于源影网盘模块，已从 `upstream/` 删除。解析历史、
搜索历史、播放历史和网盘命令历史不落盘。

上传与跨盘复用 Wenxi 的 `UploadManager`、`RapidTransferManager` 和原页面。
下载因源影不携带 Wenxi 的 Gopeed 进程，改由 `CloudDownloadManager` 直写
目标目录；临时直链、鉴权头和清理令牌不持久化，只保存下载来源，重启或重试
时由 `CloudRepository` 重新取链。

直写下载沿用 Wenxi 的 `TransferHttp`、下载重试策略、远端文件身份校验和
清理箱。Wenxi 原始 `TransferHttp.streamDownload()` 会剔除 `Range` 与
`If-Range`，因为其下载引擎自行发送区间；源影新增受控的 `rangeStart`、
`rangeEnd`、`ifRange` 参数，只允许下载器通过该入口发送区间，普通鉴权头中的
同名值仍会被剔除。多线程任务按固定区间写入独立分段文件，远端 ETag 或
Last-Modified 不一致时拒绝复用；缺失分段续传完成后再合并。分段清单与任务
身份只含公开校验信息，不保存 URL、Cookie 或鉴权头。

检测为 HLS 的文件复用 Wenxi `HlsPlaylist` 的结束标记、加密、独立音轨和
分片范围校验。未加密点播分片按序号缓存后合并，已成功分片在自动重试或应用
重启后的任务恢复中复用；缓存清单只保存数量、路径指纹和远端版本，不写带签名
的分片 URL。加密 HLS、直播流和独立音轨仍按上游文案提示改为在线播放。

## 相对上游的源影修改

- `app_services.dart`：替换为只连接源影网盘数据层、解析规则、上传/跨盘、
  收藏和下载宿主的兼容门面；不实例化 Wenxi 的播放器、BT、LAN 或应用更新。
- `ui/browser_page.dart`：文件预览分支改走 `CloudMediaOpen`，由源影视频页、
  通用音乐条和图片查看器承接；移除资源池预览参数。
- `ui/cloud_page.dart`：平台列表只保留 17 家普通网盘，不展示 GitHub/WebDAV。
- `ui/parse_page.dart`：只保留网盘分享、提取码、扫码/图片识别和 HTTP 直链；
  移除 BT、ED2K 入口、资源搜索、最近播放与历史解析入口。
- `ui/common.dart`：保留 Wenxi 控件 API，并以源影主题令牌和壁纸状态适配
  背景面层；平台图标改读 `assets/platforms/` 内的随包资产。
- `ui/login_page.dart`、`ui/cloud_accounts_page.dart`：保留 Wenxi 登录、多账号
  和 UC TV 授权流程；GitHub/WebDAV 不再出现在产品入口。
- `ui/cloud_command_page.dart`：保留网盘口令解析，不展示或写入口令历史。
- `domain/browser_return.dart`：移除资源搜索预览字段，避免把资源搜索依赖
  带入网盘模块。
- `download/transfer_http.dart`：增加受控 Range/If-Range 参数，供源影直写
  下载器执行真实断点续传与分段下载。
- `app_services.dart`：普通上传与跨盘任务共用 Wenxi 的 `UploadWorkLimiter`，
  并由源影网盘后台活动汇总统一发布前台保活状态。
- `upload/upload_selection.dart`、`ui/browser_page.dart`：上传文件与文件夹先
  打开系统选择器，用户完成选择后才显示应用内读取/入队进度；取消选择不创建
  进度弹窗。上传协议、目录扫描和队列仍复用 Wenxi 实现。
- `services/cloud_state_backup.dart`、`data/state_store.dart`：为备份中心提供
  网盘完整状态（含登录凭据）的读写。该能力属于默认不勾选的“网盘配置”分类；
  恢复先写入 pending 文件，在下次网盘初始化前通过 StateStore 原子替换并读回
  校验，避免运行中的账号、上传或下载队列覆盖恢复结果。
- `services/cloud_download_manager.dart`、`cloud_range_downloader.dart`、
  `cloud_hls_downloader.dart` 与 `views/cloud_downloads_page.dart`：源影自行实现
  Wenxi 的断点续传、分片下载和进度、暂停、重试、用其他应用打开、分享和精简
  删除流程；卡片只显示当前主操作，低频和破坏性操作统一收进“更多”，系统文件
  能力不放进页面逻辑。

Android 上传目录与 SAF 文件读取由源影原生
`android/app/src/main/kotlin/com/example/yuanying/NetCloudUploadBridge.kt`
提供；仅实现上传所需的目录选择、扫描、`stat` 和分块随机读取。

Android 已完成下载的跨应用打开、分享与目录入口由独立的
`NetCloudFileBridge.kt` 和 `FileProvider`（`${applicationId}.netcloud.files`）
处理，显式附带临时读权限的 `ClipData`。后台传输保活由
`NetCloudTransferService.kt` 承担，只接收任务数和脱敏进度。Windows 的
目录打开、文件定位与“用其他应用打开”由
`windows/runner/file_actions_bridge.cpp` 调用 `ShellExecuteW`、Shell 文件夹
API 和 `SHOpenWithDialog`，不修改默认文件关联，也不根据文件管理器进程退出码
把已经成功打开的目录误报为失败。
