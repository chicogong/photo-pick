<p align="center"><img src="App/Assets.xcassets/Brand.imageset/Brand.png" width="84" alt="PhotoPick"></p>
<h1 align="center">PhotoPick</h1>
<p align="center"><strong>Pick. Keep. Move on.</strong><br>在 Mac 和 iPhone 上轻松筛选苹果「照片」图库。</p>
<p align="center"><a href="https://github.com/chicogong/photo-pick/releases/latest"><img src="docs/images/release-badge.svg" alt="PhotoPick 0.9.4 Release"></a> <img src="docs/images/project-badges.svg" alt="macOS 14+ · iOS 17+ · SwiftUI · GPL-3.0-only"></p>
<p align="center">简体中文 · <a href="README.en.md">English</a> · <a href="https://photopick-chicogong.chicogong.chatgpt.site">产品页</a> · <a href="docs/GUIDE.md">使用指南</a> · <a href="https://github.com/chicogong/photo-pick/releases/latest">下载</a></p>

![PhotoPick 的 Mac 筛选窗口，中央是当前照片，两侧是相邻预览](docs/images/mac-review.jpg)

拍完一组连拍，先看哪几张值得留。确定的保留，拿不准的放进临时收藏，准备删除的集中到一个相簿里再复核。PhotoPick 直接使用苹果图库，个人免费使用，无需注册 PhotoPick 账户。

## 为什么用 PhotoPick

- **专心挑照片。** Mac 用键盘、鼠标或触控板连续筛选，iPhone 用原生分页轻扫。上滑距离可调，设置里就能试手感。需要换起点时，直接从网格挑一张。
- **看得快，也能反悔。** 默认保护收藏，当前相簿最近 20 次标记与保留可以逐步撤销。待删除相簿支持逐张或批量取消标记，原件的删除由你在苹果「照片」里确认。
- **可以分几次做完。** 每个相簿独立记住本机位置。普通相簿、文件夹和支持的系统分类都能浏览，两个专用相簿可随 iCloud 照片同步。

## 下载与安装

| 你要做什么 | 选择哪个文件 | 安装方法 |
|---|---|---|
| 在 Apple Silicon Mac 使用，macOS 14+ | macOS **DMG** 或 **ZIP** | 打开 DMG，将 PhotoPick 拖到「应用程序」，或解压 ZIP。发行版使用临时签名，未经公证 |
| 在 iPhone 使用，iOS 17+ | **source.tar.gz** | 在 Mac 上用 Xcode、XcodeGen、自己的 Apple 账户和配对的手机运行 `./scripts/install-iphone.sh` |
| 检查真机构建或自行签名 | **iOS-unsigned.ipa** | 此构建需要有效的开发签名 |
| 核对下载 | **SHA256SUMS** | 在下载目录比对 SHA-256；源码包内含 GPL 第 3 版全文 |

下载私有 Release 需要仓库访问权限。中文是当前应用界面语言。[下载最新发行包](https://github.com/chicogong/photo-pick/releases/latest) · [安装、配对与续签](docs/INSTALL.md)

## 三步开始

1. 授予完全访问图库权限，创建或选择 `PhotoPick · 待删除`。若另一台设备已创建，等 iCloud 同步后选用已有相簿。
2. 进入来源相簿。Mac 按空格保留、D 标记、T 临时收藏；iPhone 左滑保留、上推到「松手标记」后松手，下滑回网格。
3. 点托盘复核。选「保留这张」可撤掉标记；需要真正删除原件时，再到苹果「照片」中确认。

<p align="center">
  <img src="docs/images/iphone-review.jpg" width="29%" alt="iPhone 全图筛选和临时收藏">
  <img src="docs/images/iphone-pending.jpg" width="29%" alt="在待删除相簿中复核样片">
  <img src="docs/images/iphone-settings.jpg" width="29%" alt="调节上滑距离与试滑区">
</p>

截图取自合成风景样片。Mac 使用演示窗口，iPhone 使用隔离模拟器。[完整操作、视频与断点续看](docs/GUIDE.md) · [英文指南](docs/GUIDE.en.md)

## 开发与项目记录

SwiftUI、PhotoKit、AVFoundation。用 Xcode 16+ 和 XcodeGen 运行 `./scripts/build.sh`，用 `./scripts/test-simulator.sh` 在新建的隔离模拟器测试。正式打包需要 Xcode 27+。

[代码结构](docs/ARCHITECTURE.md) · [测试与性能数据](docs/ACCEPTANCE.md) · [版本历史](CHANGELOG.md) · [维护与发布](docs/RELEASING.md) · [GPL-3.0-only](LICENSE)
