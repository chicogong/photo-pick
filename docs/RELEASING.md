# 维护与发行 · Release maintenance

## 准备

1. 在 `project.yml` 更新 MARKETING_VERSION 和 CURRENT_PROJECT_VERSION，更新两份 README、发行徽章、两种语言的 Landing 页下载链接、CHANGELOG 和 docs/releases 下的版本说明。将用户体验、文档和打包改动按目的提交；已有标签保留。
2. 在 Mac 运行 `./scripts/build.sh`，然后运行 `./scripts/test-simulator.sh`。Mac 输入和十万项虚拟网格可用 `./scripts/test-mac-input.sh` 和 `./scripts/test-mac-grid.sh` 复测。使用最新合成测试结果更新截图，检查网页两种语言和移动布局。测试个人图库时只由本人操作，发布截图来自隔离测试。
3. 在干净的 Git 检出中运行以下命令。打包需要 Apple Silicon、Xcode 27+、XcodeGen、Ruby 和 Python 3。发布还需要可访问本私有仓库的 GitHub CLI。

```sh
./scripts/package-release.sh
python3 scripts/release.py verify
git push origin main
python3 scripts/release.py publish --notes docs/releases/0.9.4.md
```

输出位于 `DerivedData/releases/v版本/`。脚本从指定提交的源码归档构建，将 DMG、ZIP、IPA 和源码列入 SHA256SUMS。校验会只读挂载 DMG，比较两个 Mac 包中的应用，核对签名、双端标识和构建号，并将源码与 Git 提交逐字节比对。已存在的版本目录可直接运行 verify。

发布先建草稿，补齐缺少的文件，回读 GitHub 的 SHA-256 后再发布。正常发布设为 Latest；需要预发行时添加 `--prerelease`。上传中断后可用同一命令继续。同名标签、版本或资产与本地不一致时会停止。保留已有发布和标签。云端与本机的实际测试状态分别记录在发行说明中。

## Maintainer checklist

1. Bump both versions in project.yml and update both READMEs, the local release badge, both landing pages, the changelog and release notes. Group commits by purpose and keep published tags.
2. Run the core tests, source safety scan, both Apple builds and the disposable simulator suite. Run the AppKit input and grid probes on a Mac. Export screenshots from the isolated synthetic fixture, then check both languages and narrow screen sizes.
3. In a clean clone, use the commands above. The release build requires Apple Silicon, Xcode 27+, XcodeGen, Ruby and Python 3. Publication additionally requires authenticated GitHub CLI access to this private repository.

The packager builds from the source archive of the selected commit. Verification checks the app identities and build numbers, mounts the DMG read-only, compares the Mac app with the ZIP, checks the signature and compares the source tar with Git. A completed directory can be verified again without rebuilding. The publisher requires the matching remote default-branch commit, resumes missing draft assets, checks every remote digest and sets the release channel. Use `--prerelease` for a preview. Record local and hosted test outcomes separately.

## 截图 · Screenshots

```sh
./scripts/export-screenshots.sh DerivedData/fixture.XXXXXX/Review.xcresult
```

将示例目录替换成本次通过的隔离模拟器结果目录。脚本提取四个指定场景并缩放为文档图片。检查样片和界面后再提交。

Use the passing fixture directory from the simulator run. The exporter picks the four named scenes and resizes them for the guides. Inspect the synthetic photos and controls before committing.

## 产品页 · Landing page

从仓库直接打开 `docs/index.html` 或 `docs/en.html`。两页共享样式、脚本和 docs/images 下的合成截图。用 `python3 -m http.server 8000 --directory docs` 可在本机检查。运行 `./scripts/build-site.sh` 校验文档链接并导出可部署目录，命令最后一行给出路径。私有托管部署仅传产品页、样式、脚本和选用的图片。

Open `docs/index.html` or `docs/en.html` directly, or use the local server command above. Both pages share the same screenshot set and client-side gallery. Run `./scripts/build-site.sh` to check documentation links and print the path to the deployable folder. The hosted private site contains only the landing pages, styles, script and selected images.
