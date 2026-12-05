# 使用 Xcode 安装和续签

## iPhone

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

脚本选择唯一已配对且开启开发者模式的 iPhone 和 Xcode 中唯一的个人团队，用 Xcode 自动签名。然后核对签名、描述文件、有效期、设备清单、团队和 Bundle ID，原位安装、查询版本并尝试启动。多部手机时可在本机通过 `IPHONE_UDID` 选择。若 Xcode 没有返回唯一的个人团队，可在本机设置 `DEVELOPMENT_TEAM`。请勿提交这两个值或分享原始签名日志。

也可运行 `xcodegen generate`，打开 `PhotoPick.xcodeproj`，选择 `PhotoPickiOS` 和自己的 iPhone。在 Signing & Capabilities 里选择个人团队与自动签名，然后 Run。若手机要求信任开发者，先核对显示的是自己的账户，再在「设置 → 通用 → VPN 与设备管理」里确认。

### 首次使用与续签

- 如已在 Mac 建好专用相簿，等 iCloud 照片同步后在手机上选择已有的「PhotoPick · 待删除」。使用临时收藏时，从侧栏绑定已同步的「PhotoPick · 临时收藏」，避免重复创建。
- 免费个人团队的描述文件 7 天到期，具体到期时间以签名包为准。用同一团队、同一 Bundle ID 重新构建并覆盖安装，保留本机进度。若此时仍使用缓存的有效描述文件，日期可能不变。
- [私密 Release](https://github.com/chicogong/photo-pick/releases) 中的未签名 IPA 仅为真机编译产物。官方安装直接从源码构建，无需第三方工具。不要先卸载手机上的应用。

## Mac

[私密 Release](https://github.com/chicogong/photo-pick/releases) 中的 Mac ZIP 适用于 Apple Silicon，系统要求 macOS 14 或更新版本。下载后用 `shasum -a 256 文件名` 对照 SHA256SUMS。该包使用临时签名，未经公证。也可以在 Xcode 选择 PhotoPickMac 和自己的团队构建。更换签名可能需要重新授权。

## 苹果文档

[Device Hub 配对](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) · [设备上的开发者模式](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) · [个人团队的有效期和限制](https://developer.apple.com/help/account/basics/about-your-developer-account/)
