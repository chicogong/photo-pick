# PhotoPick (private development candidate)

Mac / iPhone 原生照片筛选工具。**只添加或移除普通「PhotoPick · 待删除」相簿中的引用，不删除任何原件。** 照片、视频、其他相簿、iCloud 原件保持不变。最后由用户打开 Apple Photos 自己复核并执行图库删除。

## 项目身份
PhotoPick 是独立的个人照片工具，不隶属于其他品牌或产品。没有独立域名、账号服务或后端。Mac 与 iOS 的 Bundle ID 分别为 `com.chicogong.photopick.mac` 和 `com.chicogong.photopick.ios`；若签名团队无法注册这些 ID，需另选可用的标识。

## 操作
- Mac：短按 Fn（松开时触发）、D 或 Delete 标记待删除，确认相簿写入后自动下一张；Space 保留；← 返回；P 播放/暂停；M 静音；Cmd-Z 撤销最后一次标记。Fn 与系统输入法/Emoji 功能冲突时，在系统设置的键盘页关闭 Fn 单键系统功能，或使用 D。仅前台浏览时响应。
- iPhone：上滑标记，左滑保留，右滑上一张，下滑撤销；也有按钮。视频自动有声循环播放，系统音量有效；离开媒体时停止旧视频。
- 初次启动授权完整图库访问；创建专用普通相簿，或明确选择已同步的待删除相簿。每台设备分别绑定其本地相簿 ID，不按照片文件名或时间匹配。等待 iCloud 同步后再在第二台设备绑定。
- 默认跳过已经标记的照片，保护收藏照片（可在浏览页锁按钮切换），本地保存相簿浏览位置。选择待删除相簿可以移除标记。
- 最终批量删除只在 Apple Photos 内操作：打开专用相簿，复核，全选，然后选择「从图库删除」而非「从相簿移除」。Mac 可用 Command-Delete，但必须确认已选范围，iCloud 删除会同步。最近删除通常保留 30 天。

## 构建
需要 macOS 14+，iOS 17+，Xcode 16+，XcodeGen（仅构建工具）。目前仅完成 Linux 核心测试和 Swift 语法解析，未完成 Apple SDK 编译；不要直接对重要生产图库使用此开发候选版。

```sh
brew install xcodegen
./scripts/build.sh
open PhotoPick.xcodeproj
```
在 Xcode 选择 PhotoPickMac 或 PhotoPickiOS；设置自己的 Development Team 和签名，Run。不要将签名凭据提交到仓库。

## 测试
```sh
swift test
./scripts/check-safety.sh
```
CI 配置会在上传 GitHub 后尝试构建 Apple targets。查看 docs/ACCEPTANCE.md 逐项完成真机测试。CI 尚未执行。

## 发布（仅私有）
推荐下载 Git bundle，执行 `git clone photo-pick.bundle photo-pick && cd photo-pick`，保留初始提交。
```sh
brew install gh
gh auth login
./scripts/publish-private.sh
```
脚本只新建当前账号的 `photo-pick` 私有仓库，确认 PRIVATE 后才推送；存在同名仓库、已有 origin 或未提交变更时停止。没有在当前会话执行该脚本。

## 实现取舍与未完成
- 为降低误标记风险，写入相簿并核对成员关系后才自动前进；未实现乐观后台队列，不会在退出后自动补写。
- 不建立独立图片索引、后端、账号或删除 API；只在待删除相簿做 membership 修改。缓存窗口固定约 11 项，1600px 预览；视频按需加载，无下一个视频的预下载。
- 当前仅普通相簿/文件夹、全部照片、视频、截图；不专门支持共享图库、共享相簿、隐藏照片、Live Photo 动态播放。相簿树一次读取元数据，图库资产按需遍历；初次待删除 ID 集合读取仍需实际测量。简单缩放，无平移和原图级放大；备用快捷键固定为 D/Delete，尚无自定义 UI。
- 跨设备仅依赖系统相簿同步，本地浏览进度不跨设备同步。撤销仅最后一次且不跨重启。
- 100,000 项游标单元测试不等同真实 100,000 张照片性能测试。未验证 Fn、相簿授权弹窗、播放声音、iCloud 同步、苹果平台类型检查。见验收清单。
