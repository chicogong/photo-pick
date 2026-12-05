# 个人设备安装

## 先校验版本

从 [私密 Release](https://github.com/chicogong/photo-pick/releases) 下载对应包和 SHA256SUMS。用 `shasum -a 256 文件名` 对照校验值。仓库不提供 Apple 账户、签名密钥或设备专属描述文件。

## Mac

适用于 macOS 14 以上的 Apple Silicon。退出旧版，再解压打开 PhotoPick.app。相簿进度保存在应用容器中，退出后撤销记录清空。开发版为临时签名，未经公证，系统可能要求重新授权。若系统阻止下载包运行，可按 README 从源码自行构建。

## iPhone

需要 iOS 17 以上。GitHub Actions 使用 Xcode 的 iPhoneOS SDK 编译 arm64 应用。Release 里的 IPA 未签名。iPhone 不运行模拟器二进制文件。

使用免费账户时，可用 Xcode 的个人团队签名。没有本地 Xcode 时，可以选择第三方 AltServer。它负责向 Apple 申请开发签名并传送应用，本身不管理照片。Apple 账户验证只在本机完成。若提示撤销旧证书，先核实对其他开发应用的影响。

1. 用数据线首次连接 Mac 和 iPhone，解锁后点「信任」，按系统要求开启开发者模式。
2. Mac 启动 AltServer，按住 ⌥ 点击菜单栏图标，选择 Sideload .ipa，选择手机及本版 IPA。
3. 本人完成 Apple 账户验证。若手机要求信任开发者，核对确为自己的账户。打开 PhotoPick，等待 iCloud 照片同步后选择已有专用相簿。
4. 免费账户的描述文件 7 天到期，用同一账户和标识重新签名安装。不要先卸载，以免丢失本机进度。直接用 AltServer 装包不保证自动续签。

要通过 Wi-Fi 重装，可在 Finder 的设备页勾选「连接 Wi-Fi 时显示此 iPhone」，并保持同一网络。没有设备时可以继续用 USB。另一个选择是通过 AltStore Classic 管理刷新。需要付费开发者资格的 TestFlight 和 App Store 不在本项目发行范围内。

[苹果个人团队限制](https://developer.apple.com/help/account/basics/about-your-developer-account/) · [AltServer 的直接安装菜单](https://github.com/altstoreio/FAQ/blob/main/release-notes/altserver.md) · [AltStore 的 Mac 配对说明](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos)
