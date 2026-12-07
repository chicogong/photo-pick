# 安装 PhotoPick

简体中文 · [English](INSTALL.en.md)

## iPhone 快速安装

1. 取 Release 中的 `PhotoPick-版本-source.tar.gz`，核对 SHA256SUMS 并解压。在终端进入解压后的目录。
2. 安装支持手机系统版本的完整 Xcode，打开一次以完成组件初始化。在 Xcode 的 Settings → Accounts 登录 Apple 账户。安装 XcodeGen（使用 Homebrew 时运行 `brew install xcodegen`）。
3. 将手机与 Mac 配对，启用开发者模式并解锁。已配对的手机可用同一局域网连接。
4. 在源码目录运行 `./scripts/install-iphone.sh`。脚本会覆盖安装，回读版本并尝试启动。首次从自己的账户安装且默认标识已被占用时，按下文指定自己的 Bundle ID。

版本更新和免费账户续签都使用同一个安装命令。

## 签名与配对

本项目使用苹果的本机开发签名。需要 Mac、完整 Xcode、XcodeGen 和自己的 Apple 账户。设备需运行 iOS 17 或更新版本。安装不会把凭据或签名包上传到 GitHub。

### 首次无线配对

Xcode 27 和 iOS 27 或更新版本支持首次无线配对。先在 Xcode Settings → Accounts 登录，确认能看到自己的 Personal Team。手机与 Mac 使用同一局域网，手机保持解锁。

1. 在 Mac 打开 Xcode → Open Developer Tool → Device Hub。点左上角 + → Pair Nearby Device，选择 iPhone，保持窗口打开。
2. 在手机打开「设置 → 隐私与安全性 → 开发者模式」，启用后按照屏幕提示重启和确认。返回该页，选择自己的 Mac，在设备上完成配对。Apple 账户凭据、手机锁屏密码和验证码均由本人操作。
3. 确认 Device Hub 列出可用的 iPhone。已连接的 Apple Watch 不能作为本项目安装目标。旧版系统可用 USB 首次配对并点「信任」，随后在同一网络连接。

### 安装

从仓库根目录运行以下命令。日志与签名包保存在 Git 忽略的 `DerivedData/personal-ios/`。不需要下载模拟器运行时。

```sh
./scripts/install-iphone.sh
```

为自己的设备首次构建且默认 Bundle ID 已被占用时，可指定自己名下的唯一标识。下面的值是示例，请替换为自己的反向域名标识，以后更新沿用同一值。已安装默认版本的用户继续沿用默认值。

```sh
PHOTOPICK_BUNDLE_ID=com.example.myphotopick ./scripts/install-iphone.sh
```

脚本选择唯一已配对且开启开发者模式的 iPhone 和 Xcode 中唯一的个人团队，用 Xcode 自动签名。然后核对签名、描述文件、有效期、设备清单、团队和 Bundle ID，原位安装、查询版本并尝试启动。多部手机时可在本机通过 `IPHONE_UDID` 选择。若 Xcode 没有返回唯一的个人团队，可在本机设置 `DEVELOPMENT_TEAM`。请勿提交这两个值或分享原始签名日志。

也可运行 `xcodegen generate`，打开 `PhotoPick.xcodeproj`，选择 `PhotoPickiOS` 和自己的 iPhone。在 Signing & Capabilities 里选择个人团队与自动签名，然后 Run。若手机要求信任开发者，先核对显示的是自己的账户，再在「设置 → 通用 → VPN 与设备管理」里确认。

### 首次使用与续签

- 如已在 Mac 建好专用相簿，等 iCloud 照片同步后在手机上选择已有的「PhotoPick · 待删除」。使用临时收藏时，从侧栏绑定已同步的「PhotoPick · 临时收藏」，避免重复创建。
- 免费个人团队的描述文件 7 天到期，具体到期时间以签名包为准。用同一团队、同一 Bundle ID 重新构建并覆盖安装，保留本机进度。若此时仍使用缓存的有效描述文件，日期可能不变。
- [Release](https://github.com/chicogong/photo-pick/releases) 中的未签名 IPA 仅为真机编译产物。官方安装直接从源码构建，无需第三方工具。不要先卸载手机上的应用。

### 常见问题

| 看到的情况 | 处理方式 |
|---|---|
| Xcode 只显示已配对或设备不可用 | 解锁 iPhone，确认与 Mac 在同一网络，在 Device Hub 查看连接状态。必要时用数据线连接并在手机上点「信任」 |
| Bundle ID 注册失败 | 首次安装可指定自己的唯一标识。给已有安装续签时，使用最初的标识和团队 |
| 已安装但首次启动被拦截 | 核对个人团队账户，按手机提示在「设置 → 通用 → VPN 与设备管理」中信任开发者，再打开应用 |
| 免费签名到期 | 在原 Mac 上用原团队和 Bundle ID 再次覆盖安装。到期时间以脚本读取的描述文件为准 |
| 多台 iPhone 或多个团队 | 给脚本传入 `IPHONE_UDID` 或 `DEVELOPMENT_TEAM` 选择目标，在本机保存这些值 |

## Mac

1. 从[最新私有 Release](https://github.com/chicogong/photo-pick/releases/latest) 下载 macOS-arm64.dmg 或 macOS-arm64.zip，以及同一版本的 SHA256SUMS。
2. 在下载目录执行 `shasum -a 256 PhotoPick-*-macOS-arm64.dmg`（ZIP 使用对应文件名），与 SHA256SUMS 中同名文件的值逐字比对。下载全部发行文件时，可直接执行 `shasum -a 256 -c SHA256SUMS`。
3. 在运行 macOS 14+ 的 Apple Silicon Mac 上打开 DMG，将 PhotoPick 拖到「应用程序」，然后推出磁盘映像。ZIP 解压后同样将 PhotoPick.app 移到「应用程序」。
4. 首次启动时授予苹果「照片」完全访问权限。下载的 Mac 应用为临时签名开发版，未经公证。遇到 Gatekeeper 提示时先核对来源及校验值，也可用源码及 `./scripts/local-mac.sh` 在本机编译。[苹果的 Mac 应用安全说明](https://support.apple.com/zh-cn/102445)

[第一次筛选与快捷键](GUIDE.md)

## 苹果文档

[Device Hub 配对](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) · [设备上的开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) · [个人团队的有效期和限制](https://developer.apple.com/help/account/basics/about-your-developer-account/)

## 转交这一版本

Release 中的 source.tar.gz 是与安装包对应的源码快照。可将安装包、源码包和 SHA256SUMS 一起交给使用者。源码和应用内均附有 GNU GPL 第 3 版许可。仓库当前保持私有，访问 Release 页面需要相应权限。
