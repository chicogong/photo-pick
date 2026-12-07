<p align="center"><img src="App/Assets.xcassets/Brand.imageset/Brand.png" width="88" alt="PhotoPick"></p>
<h1 align="center">PhotoPick</h1>
<p align="center">在 Mac 和 iPhone 上逐张筛选苹果「照片」图库</p>
<p align="center"><img src="docs/images/project-badges.svg" alt="macOS 14+, iOS 17+, SwiftUI, GPL-3.0-only"></p>
<p align="center">简体中文 · <a href="README.en.md">English</a> · <a href="https://github.com/chicogong/photo-pick/releases">Releases</a> · <a href="https://github.com/chicogong/photo-pick/actions/workflows/ci.yml">CI</a></p>

![Mac 筛选界面，中央主图和两侧预览](docs/images/mac-review.jpg)

PhotoPick 适合拍完一组照片后，快速决定哪些值得留下。用鼠标、键盘或手势浏览照片和视频，把犹豫的项目放进临时收藏，最后集中复核待删除标记。媒体和两个专用相簿都在苹果「照片」中，打开 iCloud 照片后，相簿成员随系统同步。

## 安装

| 平台 | 获取与安装 |
|---|---|
| Apple Silicon Mac，macOS 14+ | 解压 Mac ZIP，将 PhotoPick.app 拖入「应用程序」。这是临时签名开发版，Gatekeeper 可能拦截下载包。也可在本机用配套源码编译 |
| iPhone，iOS 17+ | 在 Mac 上解压源码，用 Xcode、自己的 Apple 账户和已配对的 iPhone 安装。支持通过 Wi-Fi 覆盖更新与续签 |
| 源码 | 每个新版 Release 附对应源码归档、GPL 第 3 版许可和 SHA-256 校验文件 |

**首次装到 iPhone**，先在 Xcode 登录并配对设备，然后在源码目录运行 `./scripts/install-iphone.sh`。Release 中的 IPA 需要开发签名。[手机安装与排错](docs/INSTALL.md) · [下载发行包](https://github.com/chicogong/photo-pick/releases)

## 开始筛选

1. 授予图库完全访问权限，创建或绑定唯一的 `PhotoPick · 待删除`。第二台设备等相簿同步后选「使用已有相簿」。
2. 从侧栏选择来源，或在连续网格中选择起点。每个相簿分别保存本机浏览进度，「定位」可跳到指定序号。
3. iPhone 使用原生分页，轻扫或左右拖动主图可看到相邻项目，轻轻上推，看到「松手标记」后松手即可加入待删除；往回拉到起点附近可取消。下滑返回网格。Mac 在主图两侧显示前后预览。信息栏显示尺寸、视频时长，以及系统提供的原始资源大小。视频首帧就绪后可标记，支持有声循环。
4. 点托盘计数进入复核，选「保留这张」或多选「保留所选」取消标记。真正删除原件时，在苹果「照片」的对应相簿中核对并确认。

<p align="center">
  <img src="docs/images/iphone-review.jpg" width="235" alt="iPhone 单张筛选">
  <img src="docs/images/iphone-grid.jpg" width="235" alt="iPhone 连续缩略图">
  <img src="docs/images/iphone-settings.jpg" width="235" alt="iPhone 连续标记与收藏保护设置">
</p>

截图使用项目生成的风景样片。Mac 图来自演示窗口，iPhone 图来自隔离模拟器。

## 操作

| 操作 | Mac | iPhone |
|---|---|---|
| 标记待删除并继续 | 主图左键、D 或短按 Fn | 上滑 |
| 保留并继续 | 空格 | 左滑 |
| 上一张 / 下一张 | 方向键、滚轮、横滑，主图右键也可前进 | 右滑返回，左滑保留并继续 |
| 返回缩略图 | 双指下滑或九宫格 | **下滑**或九宫格 |
| 撤销上一步标记或保留 | ⌘Z 或「撤销」 | **点「撤销」按钮** |
| 切换临时收藏 | T 或书签 | 主图下方「临时收藏」 |
| 复核时取消标记 | K 或「保留这张」 | 「保留这张」 |
| 播放 / 暂停、静音 | P、M 或视频按钮 | 视频按钮 |

首次点「临时收藏」或 Mac 书签时，绑定 `PhotoPick · 临时收藏`。它独立于系统爱心。收藏保护默认开启，保护系统爱心和本机已绑定的临时收藏。最近 20 次标记和保留可逐步撤销，按钮显示剩余步数。翻页或进出网格保留这段记录，切换来源、从头浏览或退出应用会清空。Fn 的可用性取决于系统键盘设置。

iPhone 的「临时收藏」留在当前照片，按钮显示收藏状态。捏合放大后可拖动照片查看细节。iOS 26 及更新版本的底部操作采用系统 Liquid Glass；打开「降低透明度」时改用常规按钮，「减弱动态效果」会简化翻页反馈。

## 连续标记和重看

Mac 按 **⌘,** 打开设置，iPhone 点右上角齿轮。iPhone 的「上滑标记距离」默认 16 点，可在 8–72 点之间调整。拖动滑块后，在下方「在这里上推试试」直接试手感；试滑只显示反馈，设置自动保存在本机。开启「长按连续标记」后，Mac 可按住 **D**、主图左键或「待删除」，iPhone 可按住「待删除」。按住约 0.65 秒开始，之后每张停留 0.5、0.8 或 1.2 秒，默认 0.8 秒。松手停止后续标记；已提交的那一步可以撤销。遇到受保护的收藏或尚无可用预览时自动停止。连续标记默认关闭，设置保存在本机。

「已到末尾」表示走到了这个相簿的最后一个位置。从缩略图跳到末尾也会出现。再打开相簿时，末尾追加的项目可以直接接着看。之前的位置有新增、移除或编辑时，可以从首个有变化的区段复核。点「从头浏览」重新筛选，已有待删除标记会跳过，仍可在待删除相簿中复核。覆盖更新 PhotoPick 会保留本机进度。旧版本留下的末尾记录可用原锚点续看，或从头核对。

## 读取和写入

- 当前照片复用同一项目的本地预览，快速翻过时会取消尚未开始的高清请求。本地读取未提供最终图时，停留的当前照片可从 iCloud 加载。iPhone 当前画面就绪后，在非低数据、非高成本的 Wi‑Fi 上最多提前请求一个相邻预览。前进预取下一项，回看优先上一项；视频只请求封面。网格按可见范围加载本地缩略图。
- 所有筛选写入都限于两个明确绑定的普通相簿。执行前核对媒体 ID、修改日期、权限、相簿类型与成员关系，回读确认后前进。应用不直接删除原件。
- 来源支持普通相簿、文件夹搜索和 PhotoKit 提供的系统分类。实况照片显示静帧。原始资源大小依赖系统 27+ 和相应 SDK，缺少数值时显示「大小未知」。
- 查看[性能数据与验收范围](docs/ACCEPTANCE.md)和[代码结构](docs/ARCHITECTURE.md)。

## 开发与许可

Mac 上使用 Xcode 16+ 和 XcodeGen 运行 `./scripts/build.sh`，可执行核心测试、安全扫描与双端构建。隔离模拟器测试运行 `./scripts/test-simulator.sh`。完整发行包用 Xcode 27+ 和 `./scripts/package-release.sh` 生成。

仓库当前为私有。访问 Release 页面需要仓库权限，获得发行包的使用者可按 GPL-3.0-only 使用和分发配套源码。公开上架前需核对同名应用及商标。[许可证全文](LICENSE)
