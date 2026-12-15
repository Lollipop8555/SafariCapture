# SafariCapture（Safari 长截图）

一个 macOS Safari 浏览器扩展：点击工具栏按钮，一键截取整个网页（包括长页面），自动合成一张 PNG 长图并复制到系统剪贴板。

## 功能

- **一键触发**：点击 Safari 工具栏上的扩展图标即可开始，无需弹窗。
- **整页长截图**：自动滚动页面、分块截取可见区域，再由原生扩展进程无损拼接为一张完整长图。
- **自动复制到剪贴板**：合成后的 PNG 直接写入系统剪贴板，可直接粘贴到聊天、笔记、预览等应用。
- **页面还原**：
  - 第一屏之后自动隐藏固定/吸顶定位元素，避免导航栏在每一屏重复出现；
  - 等待视口内的懒加载图片加载完成；
  - 临时隐藏进度提示和覆盖式滚动条，避免出现在截图中；
  - 截图完成后恢复原始滚动位置和页面样式。
- **进度提示**：页面右下角显示实时进度和成功/失败提示。
- **超长页面保护**：合成尺寸超过上限（约 6400 万像素或单边 32000 像素）时自动等比缩小，避免内存耗尽。
- **完全本地处理**：不联网、不上传任何截图或浏览数据。

## 系统要求

- macOS 14.0 及以上
- 支持 Safari Web Extension 的 Safari（macOS 14+ 自带的 Safari 17+）
- Xcode 26 及以上（使用 Xcode 27.2 验证，项目使用新版 `.xcproj` 工程格式和 Icon Composer `.icon` 图标）
- 无需第三方依赖

## 项目结构

```text
SafariCapture/
├── SafariCapture/                     # 宿主 macOS 应用（SwiftUI）
│   ├── ContentView.swift              # 扩展状态检测与引导界面
│   ├── MyApp.swift                    # App 入口
│   ├── Assets.xcassets/               # AccentColor 等资源
│   └── SafariCapture.icon/            # Icon Composer App 图标（macOS 最新标准图标包）
├── SafariCaptureExtension/            # Safari Web Extension 与原生扩展
│   ├── manifest.json                  # MV3 清单
│   ├── background.js                  # 工具栏点击、截图转发、原生消息桥接
│   ├── content.js                     # 页面滚动、分块截图编排与进度提示
│   ├── SafariWebExtensionHandler.swift # 原生消息入口
│   ├── ScreenshotComposer.swift       # 分块拼接、缩放、PNG 编码、写入剪贴板
│   ├── Info.plist                     # NSExtension 配置
│   └── images/                        # 图标资源与 screen_record.svg 源文件
├── SafariCapture.xcodeproj/
├── LICENSE                            # GNU GPL v3.0
└── README.md
```

## 构建与运行

1. 用 Xcode 打开 `SafariCapture.xcodeproj`。
2. 选择 Scheme `SafariCapture` 和目标 `My Mac`，点击 Run（⌘R）。
3. 宿主应用启动后会自动检查扩展状态，并提供打开 Safari 设置、刷新状态的按钮。
4. 如果使用本地签名（Sign to Run Locally），需要先在 Safari 中允许未签名扩展（见下一节）。
5. 在 Safari 的「设置 > 扩展」中勾选 **Safari 长截图**，并将网站访问权限设为允许访问所有网站。
6. 打开任意网页，点击工具栏上的扩展图标；如未显示图标，可在 Safari 的「显示 > 自定义工具栏」中固定它。

命令行构建：

```bash
xcodebuild -project SafariCapture.xcodeproj \
  -scheme SafariCapture \
  -configuration Debug \
  -destination 'platform=macOS' \
  build
```

## 启用扩展（重要）

Safari 默认会忽略未签名的扩展。如果项目未配置 Apple Developer Team，构建产物使用的是本地签名，此时会出现 `SFErrorDomain error 1`（未找到扩展），需要这样处理：

1. 打开 Safari →「设置」→「高级」，勾选 **「显示网页开发者功能」**。
2. 进入设置中的「开发者」标签页，勾选 **「允许未签名的扩展」**。
   - 注意：退出 Safari 后该选项会重置，下次启动 Safari 需重新勾选。
3. 重新在 Xcode 中 Run 一次宿主应用。
4. 在 Safari「设置 → 扩展」中勾选 **Safari 长截图**；若列表里没有，可完全退出 Safari（⌘Q）后重新打开再试。
5. 回到宿主应用点击「刷新状态」，状态变为「Safari 扩展已启用」即可。

如果有 Apple Developer 账号，可在 Xcode 的 Signing & Capabilities 中为 `SafariCapture` 和 `SafariCapture Extension` 两个 Target 选择同一个 Team，使用正式签名后无需开启未签名扩展。

## 实现说明

### 截图流程

Safari WebExtension 公共 API 只提供 `tabs.captureVisibleTab`（截取当前可见区域），没有整页截图接口。因此本扩展采用：

1. `content.js` 计算页面总高度，逐屏滚动并等待渲染稳定；
2. `background.js` 调用 `tabs.captureVisibleTab` 截取当前可见区域；
3. 每块截图通过 `browser.runtime.sendNativeMessage` 发送给扩展原生进程，暂存为临时 PNG；
4. `ScreenshotComposer.swift` 使用 CoreGraphics 按实际滚动位置拼接所有分块，编码为 PNG 后通过 `NSPasteboard` 写入剪贴板。

### App 图标与工具栏图标

- **App 图标**：`SafariCapture/SafariCapture.icon` 是 Icon Composer 图标包（`icon.json` + `Assets/`），通过 `ASSETCATALOG_COMPILER_APPICON_NAME = SafariCapture` 由 Xcode 自动编译为 `Assets.car` 和 `SafariCapture.icns`。
- **Safari 工具栏图标**：Safari 工具栏使用单色模板图标以自动适配明暗与着色风格，且 Apple 文档要求 Web Extension 工具栏图标使用 16/19/32/38 px 的 PNG。因此由 `images/screen_record.svg` 生成 `toolbar-16.png`、`toolbar-19.png`、`toolbar-32.png`、`toolbar-38.png`（纯黑、透明背景的模板图），并在 `manifest.json` 的 `action.default_icon` 中引用。
- 扩展列表图标 `icon-48.png` 等与 App 图标保持同一套蓝底 `screen_record` 视觉风格。

### 权限说明

`manifest.json` 声明了以下权限：

- `host_permissions: ["<all_urls>"]`：向网页注入截图脚本并截取当前标签页；
- `activeTab`：响应用户点击工具栏按钮时的当前标签页访问；
- `nativeMessaging`：与扩展原生进程通信，完成拼接与剪贴板写入。

扩展不发起任何网络请求，截图数据仅在本地内存、扩展沙箱临时目录与系统剪贴板之间流转；临时分块文件会在合成或取消后删除。

## 已知限制

- 由于 Safari 没有公开的整页截图 API，长页面采用滚动分块拼接方案，截图过程中页面会滚动，完成后自动恢复位置。
- Safari 起始页、扩展画廊、PDF 查看器等浏览器内部页面无法注入内容脚本，点击图标会以红色感叹号角标提示失败。
- 对于内部滚动容器（`overflow: auto` 的固定高度容器）而非窗口滚动的页面，只能截取窗口当前可见区域。
- 固定/吸顶元素仅在首屏保留，后续屏幕会隐藏以避免重复。
- 超长页面超出像素上限时会自动等比缩小，提示中会带有「页面较长已等比缩小」说明。
- 测试环境为 macOS 27.3 / Safari 27 / Xcode 27.2。

## 打包 DMG（可选）

Xcode 的 `Distribute App > Custom > Copy App` 只导出 `.app`，需要自行用 `hdiutil` 封装为 DMG：

```bash
APP_PATH="/path/to/SafariCapture.app"
DMG_PATH="$HOME/Desktop/SafariCapture.dmg"

STAGE_DIR="$(mktemp -d)"
cp -R "$APP_PATH" "$STAGE_DIR/SafariCapture.app"
ln -s /Applications "$STAGE_DIR/Applications"
hdiutil create -volname "SafariCapture" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
rm -rf "$STAGE_DIR"
hdiutil verify "$DMG_PATH"
```

正式分发到其他 Mac 需要 Apple Developer Program 的 Developer ID 签名与公证：使用 Organizer 的 **Direct Distribution** 导出已公证的 `.app`，再创建 DMG，并对 DMG 执行 `codesign`、`notarytool submit`、`stapler staple`。

## 许可证

本项目采用 **GNU General Public License v3.0** 许可，完整条款见 [LICENSE](LICENSE)。

图标中的 `screen_record.svg` 图形源自 Google Material Symbols 的 `screen_record` 图标（Apache License 2.0）。
