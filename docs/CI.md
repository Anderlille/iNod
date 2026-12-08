# CI 维护指南

## GitHub Actions

[CI 工作流程](../.github/workflows/ci.yml)会在 PR 新建、推送提交或重新打开时运行，不限目标分支。也可以在 **Actions → CI → Run workflow** 手动跑完整检查。

PR 上的 CI 会测试 GitHub 试合并后的代码，合并时不会另外启动一轮。只改 PR 标题或描述时，也只会重跑[描述检查](../.github/workflows/pr-description.yml)。把一组有依赖的 PR 改为合入 `main` 后，如果 GitHub 提示分支落后，点 **Update branch** 就会重新检查；分支没有落后时，可以在 PR 的 **Checks** 页面点 **Re-run all jobs**。

如果 PR 只改了项目说明、许可证、GitHub 的 Issue 或 PR 模板、`docs/` 下的 Markdown 或 `docs/readme/` 下的 PNG，CI 只运行设计、图标和 PR 描述检查。如果还改了 Swift 包的单元测试或测试数据，CI 会加跑 Swift 和网页检查。涉及 App、界面测试、构建配置或 CI 脚本的改动，以及手动启动的 CI，都会运行完整检查。

| 检查名称 | 运行内容 |
| --- | --- |
| Design checks | 按[界面设计检查](DESIGN.md)扫描 SwiftUI 代码里的渐变、大面积状态色和醒目的彩色描边。 |
| Screenshots for interface changes | PR 改了界面代码时，检查描述里有没有上传截图或录屏。改完 PR 描述会自动重新检查。 |
| Swift and website checks | 运行 Swift 单元测试（含离线头像缓存），再检查网页请求格式和 WebKit 解析。 |
| iOS UI tests | 两台 GitHub Mac 各用一个 iPhone 17 模拟器，分组跑完所有适用的界面测试。每组只把失败的测试再跑一次，两次都失败就阻止合并。失败时，可在运行页面的 **Artifacts** 下载对应组的 `.xcresult` 测试报告，用 Xcode 打开。 |

工程只构建 iPhone 版（`TARGETED_DEVICE_FAMILY = 1`，`SUPPORTS_MACCATALYST = NO`），所以 CI 不再有 iPad 和 Mac Catalyst 作业。

iPhone 模拟器已经启动，但 Xcode 找不到设备，或 XCTest 在第一个测试开始前崩溃时，CI 会在同一设备上再试一次。两次启动都失败时，运行页面会保留 Xcode 生成的两份测试报告。

公开仓库的检查使用 GitHub 提供的 `xcode-27` 环境，选用 Xcode 27.2 和 iOS 27.2 模拟器。功能测试使用本地样本和模拟响应。Safari 跳转测试在本机启动一个网页，检查帖子或首页的完整目标网址。登录页、帖子图片、表情和测速都使用测试数据。Swift 单元测试和网页解析脚本还在只允许本机连接的环境里运行。GitHub 获取代码、准备图标工具和上传报告时仍需联网。[GitHub 提供的 Xcode 和模拟器版本](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md)

`main` 的改动必须通过 PR 合并，合并前必须通过 Swift and website checks 和 iOS UI tests。来自 Fork 的首次 PR 可能需要维护者在 PR 页面点 **Approve workflows to run**。[GitHub 对外部贡献者工作流程的说明](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/approve-runs-from-forks)

## 打包 Release

在 Xcode 选择 `NodeSeek` App target，在 **General → Identity → Version** 更新版本。合并版本改动前，确认 PR 的 CI 通过。

在 **Actions → Package Release → Run workflow** 选择 `main`。[打包流程](../.github/workflows/release.yml)读取 App 版本，生成 iPhone 用的未签名 IPA 和对应的 SHA-256 校验文件，并创建 Release 草稿。检查附件和发布说明后，在 **Releases** 点 **Publish release**。

IPA 安装前需要自行签名。iPad 会以兼容模式运行这个 iPhone 版，仓库不再打包 Mac 版。

只想打包时，取消勾选 **Create a GitHub Release draft**，在这次运行的 **Artifacts** 下载文件。即使这个版本已有标签，也可以用这种方式重新打包。

## 在本机运行

在仓库根目录执行。网页检查需要 Node.js。

```sh
node scripts/check-design.mjs
xcrun swift test
sh scripts/verify-website.sh
xcodebuild -project NodeSeek.xcodeproj -scheme NodeSeek \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=27.2' \
  -parallel-testing-enabled NO CODE_SIGN_IDENTITY=- test
```

本机模拟器不同的话，把 `name` 和 `OS` 改成已安装的型号和版本。也可以在 Xcode 里选择模拟器，按 `⌘U` 跑界面测试。只想跑账号状态的 Swift 单元测试时，可以执行 `xcrun swift test --filter AccountSessionTests`。

## 测试写在哪里

- 数据解码、链接、Markdown 和草稿规则放在 [Tests/NodeSeekCoreTests](../Tests/NodeSeekCoreTests/)。
- 登录状态、收藏、私信和请求格式放在 [Tests/NodeSeekClientTests](../Tests/NodeSeekClientTests/)。
- App 启动、相册入口和页面跳转等界面检查放在 [NodeSeekUITests](../NodeSeekUITests/)。离线的首页和帖子样本放在 `ForumFixture`。[界面设计检查](DESIGN.md)里能在运行中量出来的间距和收起行为放在 `DesignChecklistTests`。`AdaptiveLayoutTests` 里的 iPad 和 Mac 宽屏排版与键盘快捷键用例属于旧的三端布局，构建改成 iPhone-only 后不再在 CI 运行。测试在 Debug 构建中注入离线状态或模拟账号和响应，避免依赖官网或模拟器里已有的登录状态。
- 网页请求脚本和 HTML 解析的检查由 [verify-website.sh](../scripts/verify-website.sh) 运行。

如果改动涉及真实登录、验证码或向官网提交数据，请在 PR 写明手动检查的步骤和结果。
