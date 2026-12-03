# Han1meViewer

基于原 Android 客户端 `c159ed53` 迁移的 Flutter 应用，支持 Android、iOS 和桌面端。宽窗口沿用原版的侧栏、横向视频卡片和两种平板播放布局，窄窗口使用抽屉导航和上下排列的播放详情。

## 运行

工程使用 Flutter 3.50 和 Dart 3.14。仓库不提交 `android`、`ios`、`macos`、`windows`、`linux` 目录。先用脚本按 Flutter 模板生成平台目录，脚本会同时写入应用名、网络权限、图标、窗口尺寸和发布签名配置。

```sh
bash tool/prepare_platforms.sh macos   # 或 android、ios、windows、linux，多个用逗号分隔
flutter pub get
flutter run -d macos
```

需要定制平台工程时，修改 `tool/prepare_platforms.sh`，或把文件放进 `tool/platform/<平台>/`，脚本会原样覆盖到生成的目录里。脚本可以重复运行。

| 平台 | 本机依赖 |
| --- | --- |
| Android | JDK 17、Android SDK。支持 Android 7.0（API 24）及以上，首次构建需要联网获取 Gradle 依赖和 mpv 原生库 |
| iOS | 完整 Xcode 和 CocoaPods。支持 iOS 15.0 及以上，真机运行需在 Xcode 中为 Runner 选择开发团队 |
| macOS | 完整 Xcode 和 CocoaPods |
| Windows | Visual Studio 的 C++ 桌面开发工具和 C++ ATL 组件 |
| Linux | Flutter GTK 构建工具、libmpv、libepoxy、libsecret，以及用于保存凭据的 Secret Service。Debian 或 Ubuntu 上安装 `libmpv-dev`、`libepoxy-dev`、`libsecret-1-dev` |

Android 和 iOS 的应用标识均为 `io.github.tsubasa597.hanime`，版本号取自 `pubspec.yaml`。

## CI 构建（GitHub Actions）

`.github/workflows/build.yml` 按触发方式区分两种构建。两种都会先运行 `flutter analyze`（只有错误会让构建失败）和 `flutter test`。

| | 触发方式 | 平台 | 获取方式 |
| --- | --- | --- | --- |
| 测试版 | 推送到 `main`、PR、手动运行 | macOS | 运行页面的 Artifacts，保留 14 天 |
| 发布版 | 推送 `v*` 标签 | Android、Windows | 自动创建的 GitHub Release |

- 测试版是 `hanime-macos-test-<提交>.dmg`，未经公证。用浏览器下载后 macOS 会提示无法验证，到「系统设置 → 隐私与安全性」底部点「仍要打开」，或运行 `xattr -dr com.apple.quarantine /Applications/Han1meViewer.app`。用 `gh run download <运行 id> -R tsubasa597/hanime -n hanime-macos-test` 下载的可以直接打开。
- 发布版：运行 `git tag v0.2.0 && git push --tags`，版本号取 0.2.0，产物为仅含 arm64-v8a 的 `hanime-v0.2.0-android-arm64-v8a.apk` 和 `hanime-v0.2.0-windows-x64.zip`。
- 手动运行时选择 `release-dry-run`，会走完发布版的构建流程，但不发布。

仓库公开时，测试版在 GitHub 的 macOS 机器上构建。改为私有后，默认改用带 `self-hosted, macOS` 标签的自建 runner。不要给公开仓库挂自建 runner。

### Android 发布签名

Android 只允许签名相同的新版本覆盖安装，所以每次发布都要用同一把密钥。CI 从仓库的 Secrets（Settings → Secrets and variables → Actions）读取：

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | 密钥库文件的 base64 编码 |
| `ANDROID_KEYSTORE_PASSWORD` | 密钥库密码 |
| `ANDROID_KEY_ALIAS` | 密钥别名 |
| `ANDROID_KEY_PASSWORD` | 密钥密码；与密钥库密码相同时可以不设（keytool 默认的 PKCS12 格式总是相同） |

在仓库之外生成一次密钥：

```sh
keytool -genkeypair -v -keystore ~/hanime-release.jks -alias hanime \
  -keyalg RSA -keysize 4096 -validity 36500
base64 -i ~/hanime-release.jks | pbcopy   # 粘贴为 ANDROID_KEYSTORE_BASE64
```

请妥善备份密钥库和密码，丢失后发布的 APK 将无法覆盖已安装的版本。缺少这些 Secrets 时，推送标签会直接失败，不会发布调试签名的 APK；试打发布版则改用调试密钥并给出警告。构建日志会打印签名证书的 SHA-256，可用来核对每次发布是否一致。本机构建 release 默认使用调试密钥；设置 `HANIME_KEYSTORE`（密钥库路径）以及 `HANIME_KEYSTORE_PASSWORD`、`HANIME_KEY_ALIAS`、`HANIME_KEY_PASSWORD` 后，会改用发布密钥。

## 使用

- 点击首页侧栏的头像，填写当前站点的 Cookie（如 `name=value; other=value`）。验证成功后，应用按站点存入系统凭据库。再次点击头像可以更换 Cookie 或退出登录。
- 首页分类的「更多」进入对应筛选结果。搜索支持分页和组合筛选，也可以通过 Ctrl+K 或 ⌘K 从首页进入。
- 播放页使用 media_kit，支持清晰度、倍速、静音、进度定位与全屏。在画面上横向拖动可以调整进度，纵向拖动调整音量，长按临时加速，双击切换播放与暂停。播放器取得焦点时，空格切换播放，左右方向键跳转 5 秒，F 切换全屏，Esc 退出。观看记录保存在本机，再次打开时从上次的位置继续；自动播放和续播都可以在设置中关闭。系列影片列表会标出现正播放的一集。
- 登录后可在播放页喜欢影片、加入或移出清单、新建播放清单，以及订阅作者。
- 在播放器右上角点击「Anime4K」可选择「关闭」「性能优先」或「质量优先」。默认关闭，两种增强档位均使用原版的 GLSL 着色器，通过 GPU 按窗口实际像素尺寸渲染。切换档位保留播放进度与暂停状态。
- 经典布局在右侧显示相关影片，分栏布局在右侧显示简介。可在播放页或设置中切换。
- 可浏览稍后观看、喜欢的影片、播放清单和订阅视频。长按或右键影片可从清单移除，播放清单可改名或删除。观看记录可单条删除或清空。此版本暂缓下载和网页登录。
- 设置中可调整主题色、首页分类的顺序与显示、首页卡片数、列表列数、默认清晰度与倍速、长按倍速、滑动灵敏度、mpv 参数和 HTTP 代理。

## 验证

```sh
flutter analyze
flutter test
```

测试使用人工构造的 HTML 页面和模拟凭据库，覆盖解析、登录持久化、站点隔离、搜索筛选与桌面布局切换。播放器测试也覆盖 Android、iOS 和 macOS 上切换 Anime4K 时的输出尺寸。

原项目的许可证与署名保存在 [LICENSE](LICENSE)、[LICENSE-APACHE](LICENSE-APACHE) 和 [NOTICE](NOTICE)。
