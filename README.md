# 放映台客户端

放映台（HyperStage）的 Flutter 客户端，先做 iOS 和 Android。放映台是 115Hyper 内置的 Emby 协议兼容媒体服务端，另加 `/HyperStage/*` 扩展接口。这个客户端只和你自己的放映台服务器通信，不带任何账号、地址或授权信息。

## 第一版功能

- 连接：填服务器地址（只填 IP 时默认端口 8098，连不上会再试 `/emby` 前缀），选用户、输密码登录，令牌存在系统钥匙串里
- 首页：`/HyperStage/Home` 一次拿继续观看、下一集、各库最新，加上 `/HyperStage/Recommend` 的推荐排
- 媒体库：按库浏览，排序（最近添加、片名、年份、评分）和筛选（没看过、收藏），往下滑自动加载
- 详情：背景图、各家评分、季和集、相似推荐，标已看、收藏
- 搜索
- 播放：libmpv（media_kit）直接放原文件，HEVC、DTS、TrueHD、MKV 都能解；续播、换版本、外挂字幕、进度上报；开了核显转码的用户自动走 HLS
- 在线：放映台片源插件里的短剧、视频、漫画。放映台给了视频网站原地址时先直连，10 秒没出画面或报错就改走放映台中转，这次打开 App 期间这个片源不再试直连（和网页端一样）。有同播上限的账号服务器不给直连，只走中转。看到哪一集存在手机上
- 我的：隐藏 NSFW 开关、退出登录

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
