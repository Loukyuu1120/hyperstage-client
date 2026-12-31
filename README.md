# 放映台客户端

放映台（HyperStage）的 Flutter 客户端，先做 iOS 和 Android。放映台是 115Hyper 内置的 Emby 协议兼容媒体服务端，另加 `/HyperStage/*` 扩展接口。客户端连接你自己的放映台服务器，也可以直接访问部分在线片源。

## 第一版功能

- 连接：填服务器地址（只填 IP 时默认端口 8098，连不上会再试 `/emby` 前缀），选用户、输密码登录，令牌存在系统钥匙串里
- 首页：滑动切换大图，快速续播或进入媒体库。`/HyperStage/Home` 一次拿继续观看、下一集、各库最新，加上 `/HyperStage/Recommend` 的推荐排
- 媒体库：按库浏览，排序（最近添加、片名、年份、评分）和筛选（没看过、收藏），往下滑自动加载
- 详情：背景图、各家评分、横向选集、演职人员、媒体参数、相似推荐，标已看、收藏
- 搜索：三列推荐海报、换一批、底部悬浮搜索框
- 分类：按类型或标签浏览，也可以随机选片
- 播放：libmpv（media_kit）直接放原文件，HEVC、DTS、TrueHD、MKV 都能解；续播、换版本、外挂字幕、进度上报；开了核显转码的用户自动走 HLS
- 在线：放映台片源插件里的短剧、视频、漫画。放映台给了视频网站原地址时先直连，10 秒没出画面或报错就改走放映台中转，这次打开 App 期间这个片源不再试直连（和网页端一样）。有同播上限的账号服务器不给直连，只走中转。看到哪一集存在手机上
- 我的：收藏、观看历史、外观（默认深色，可切换浅色或跟随系统，保存在本机）、在线片源优先直连、隐藏 NSFW 开关、退出登录

## HDR 与杜比视界

播放时进入「画面」→「原生全屏播放 · HDR / Dolby Vision」。Android 使用 Media3 和 SurfaceView，iOS 使用 AVPlayer。系统播放器从当前进度重新打开同一网络地址，直接处理原始视频样本。推荐选择保留 HDR 和杜比视界元数据的原版 MP4 或 HLS。服务端转为 SDR 后，客户端无法恢复丢失的动态元数据。

- 原生模式使用系统控件和片内轨道，应用内弹幕、外挂字幕、缩放和 SDR 映射只在兼容播放器中生效。退出后恢复兼容播放，下一集也从兼容模式开始。
- 屏幕、解码器、系统版本和容器都会影响输出。片源标签仅表示检测到了相应格式。Android 会检查屏幕及 P5 解码能力，iOS 由 AVPlayer 判断具体片源能否播放。P5 偏色时优先尝试原生播放，设备不支持时选择其他版本。
- 系统无法解码或 20 秒内未显示首帧时会返回兼容播放器。iOS 15 无法通过公开的 AVURLAsset 用户代理选项设置自定义 UA，受此限制的直链可能无法播放。

## 在线片源优先直连

在「我的」打开「在线片源优先直连」。默认关闭，设置保存在本机，按服务器和账号区分。无需升级放映台，管理员仍需先安装片源并给账号开放权限。

- 短剧 TV 和 SUB 影视支持首页、分类、搜索、详情、选集和封面。MangaDex 和包子漫画还支持直接获取章节图片。MangaDex 只列有中文翻译的全年龄漫画。
- 客户端从放映台获取可见片源清单，缓存一分钟，过期后在下次访问时刷新。其他片源继续由服务器处理。视频开播、同播限制和原有的播放直连逻辑不变。
- 浏览请求超时、站点拒绝或页面格式无法解析时，客户端会改用放映台，约一分钟后再试该站点。图片加载失败时单张回退。如果放映台也访问不了站点，仍可能打不开。
- 直连时站点能看到本机的出口 IP、搜索词和访问内容。短剧 TV 使用明文 HTTP。客户端只向指定站点和图片域名发起直连，不跟随跳转，不发送放映台的登录令牌。回退时相应的请求会发给放映台。

## 注意

115 的直链会绑定取链时的 User-Agent，所以接口请求和播放器统一用 `HyperStageMobile/<版本>`（`lib/api/client.dart`）。

## 开发

```sh
flutter pub get
flutter analyze
flutter test
flutter run
```

## 打包

推到 `main` 时 GitHub Actions 跑检查和测试，再打安卓 APK（按 CPU 架构分包，先用调试签名）。推 `v*` 标签时把包发到 Releases。

在哪台机器上跑看仓库变量 `CI_RUNNER`：

- 不设：用 GitHub 的机器，安卓和不签名的 iOS ipa 都打。私有仓库要用账号的付费时长。
- `["self-hosted","nas"]`：用自己的 NAS，只打安卓。iOS 只能在 macOS 上打，这时跳过。

### 在 NAS 上加一个 runner

个人账号的 runner 只认注册时的那一个仓库，要给这个仓库单独注册一个：

1. 打开本仓库 Settings → Actions → Runners → New self-hosted runner，选 Linux，复制页面上的 `--token` 后面那串（一小时内有效）。
2. 在 NAS 上起一个 GitHub Actions runner，仓库地址填 `https://github.com/Loukyuu1120/hyperstage-app`，用上一步的 token 注册，标签加上 `nas`（`self-hosted` 是默认带的）。机器上要有 `git`、`curl`、`unzip`、`xz`，能连上 GitHub、Google（安卓 SDK）和 Maven；要走代理的话给 runner 设好 `HTTPS_PROXY`。
3. 本仓库 Settings → Secrets and variables → Actions → Variables，新建变量 `CI_RUNNER`，值填 `["self-hosted","nas"]`。
4. 到 Actions 页面对 build 点 Run workflow，或者再推一次。第一次要下载 Flutter 和安卓 SDK，会慢一些。

## 协议

GPL-3.0，见 [LICENSE](LICENSE)。改了再发布的版本也要用 GPL-3.0 开源。
