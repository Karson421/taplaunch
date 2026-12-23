# TapLaunch 开发指南

**简体中文** · [English](../DEVELOPMENT.md) · [中文介绍页](../../README.zh-CN.md)

面向继续开发 TapLaunch 的人。先读 [中文介绍页](../../README.zh-CN.md) 和 [ARCHITECTURE](ARCHITECTURE.md)，再按这里的流程构建、测试和发布。

## 1. 环境要求

- macOS 14 或更新版本（当前开发机验证到 macOS 26 / Apple Silicon）。
- Swift 工具链：安装 Xcode Command Line Tools 即可（`swiftc`、`swift`、`codesign`、`iconutil`、`hdiutil`、`plutil`、`launchctl`、`shortcuts` 均来自系统）。
- 不依赖 Xcode 工程、CocoaPods、SwiftPM 或任何第三方包。
- 完整 UI 测试需要一个已登录的图形会话；命令行测试可以在图形会话的终端中运行。

## 2. 核心开发约束

这些约束是项目边界，改动时不要静默破坏：

1. **零常驻进程**
   - 不能增加后台守护进程、菜单栏常驻、定时轮询或 `KeepAlive` 的 helper。
   - 监听只能依赖 macOS `launchd` 的 `WatchPaths` 按需启动。
   - 配置 App 关闭最后一个窗口就退出（`applicationShouldTerminateAfterLastWindowClosed`）。
2. **一个共享 helper + 一个 LaunchAgent**
   - 所有按钮共用 `local.taplaunch.helper` / `TapLaunch Helper`，通过扫描按钮目录和各自的 `.stamp` 区分动作。
   - 不要把每个按钮重新拆成单独 LaunchAgent；那会反复触发 macOS 后台活动通知。
   - `ensureHelperBinary()`、`ensureSharedHelper()` 只有在内容变化时才写文件；不要无条件重写 plist/helper。
3. **Helper 只信本机白名单**
   - 触发文件内容永远不能作为命令、参数或脚本执行；只读取 `lstat` 元数据。
   - 动作 ID 和 Bundle ID 必须严格校验；动作白名单存在本机 `config.json`。
4. **不强制结束进程**
   - 退出/重启使用 `NSRunningApplication.terminate()` 等正常退出路径；不使用 `kill -9`、`pkill`。
   - 重启等待上限 20 秒，超时记录错误并停止，不假装成功。
5. **原生 Swift、零第三方依赖、零遥测**
   - 新功能优先使用系统框架和命令行工具。
   - 不增加网络服务、账号系统或数据上报。
6. **幂等与可回滚**
   - 安装/修复/暂停/恢复/删除必须可以重复执行。
   - 写 plist 前用 `plutil -lint` 检查，`launchctl bootstrap` 后用 `launchctl print` 验证。
   - 失败时恢复旧配置、触发文件和 plist，不让按钮处于半安装状态。
7. **测试不能碰真实按钮**
   - 所有引擎测试必须使用临时 `home` 目录和**唯一的 `helperLabel`**。
   - 原因：launchd 的用户域 label（`gui/<uid>/<label>`）是全局的；如果临时测试使用默认 label，会 bootout 真实安装的 helper。
8. **默认英文，可切换简体中文**
   - UI 文案统一走 `app/Localization.swift` 的 `L()` / `Lf()`；英文源字符串作为 key，中文在 `zh` 表里补充。
   - 不要在 SwiftUI 视图或引擎错误里直接写中文字符串；新增 UI 文案必须同时补齐中文翻译。
   - 自动生成的快捷指令动作名跟随当前语言（`ButtonSpec.operation`），但 `TapLaunch · ` 前缀保持语言无关，旧快捷指令仍可匹配。

## 3. 目录与代码地图

| 路径 | 职责 |
| --- | --- |
| `app/TapLaunch.swift` | App 入口、Dashboard 状态管理、侧栏、按钮编辑、日志面板、确认弹窗。 |
| `app/Setup.swift` | 首次配置向导：选择应用、单独/组合模式、批量创建按钮、生成快捷指令并显示导入列表。 |
| `app/Cleanup.swift` | 残留快捷指令清理、辅助功能权限提示、测试自动定位。 |
| `app/ShortcutMenu.swift` | 用 Accessibility 操作快捷指令 App，定位卡片并打开系统删除确认框。 |
| `app/ShortcutLibrary.swift` | 调用 `shortcuts list` 解析快捷指令库；按导出名/前缀匹配候选。 |
| `app/Localization.swift` | 双语支持：`AppLanguage`、`L10n`、`L()`/`Lf()` 和中英映射表。 |
| `app/Engine.swift` | 本机安装引擎：配置编码、共享 helper 与 LaunchAgent 管理、旧版迁移、快捷指令签名、按钮命名逻辑。 |
| `app/Theme.swift` | 颜色、模式卡片数据、通用卡片/按钮/标题组件。 |
| `handler/phase0.swift` | `TapLaunch Helper` 源码：配置加载、元数据校验、文件锁/防抖、动作执行与日志。 |
| `scripts/app.sh` | 完整构建：App、helper、快捷指令生成器、图标、ad-hoc 签名、替换 `dist/TapLaunch.app`。 |
| `scripts/dmg.sh` | 校验签名并生成 `dist/TapLaunch.dmg`。 |
| `scripts/build.sh` | 只编译命令行 helper 到 `.build/probe`，并复制示例配置，供命令行测试使用。 |
| `scripts/shortcut.swift` | 读取 `shortcuts/template.plist` 并参数化生成 `.shortcut`。 |
| `scripts/icon.swift` | 用 CoreGraphics 程序化生成 App 图标资源（保留项目原有视觉）。 |
| `shortcuts/template.plist` | 原生快捷指令模板（随机数 + 覆盖保存文件）。 |
| `tests/` | 引擎冒烟、清理匹配、命名规则、协议/并发测试以及旧版原型脚本。 |

构建产物在 `.build/`（临时）和 `dist/`（App 与 DMG），都被 `.gitignore` 忽略，不进入源码仓库。

## 4. 构建流程

### 4.1 构建 App

```bash
scripts/app.sh
```

脚本执行：

1. `swiftc -O -whole-module-optimization -target <arch>-apple-macosx14.0` 编译：
   - `app/*.swift` → `TapLaunch.app/Contents/MacOS/TapLaunch`
   - `handler/phase0.swift` → `TapLaunch.app/Contents/Resources/TapLaunch Helper`
   - `scripts/shortcut.swift` → `TapLaunch.app/Contents/Resources/generate`
2. `strip -rSTx` 去掉符号，减小体积。
3. 复制 `shortcuts/template.plist`。
4. 运行 `scripts/icon.swift`，用 `iconutil` 生成 `AppIcon.icns`（原图标设计）。
5. 写入 `Info.plist`（版本号目前由脚本中的 `CFBundleShortVersionString` / `CFBundleVersion` 控制）。
6. 对资源可执行文件与 App 做 ad-hoc `codesign --force --sign -`，并 `codesign --verify --deep --strict`。
7. 原子替换 `dist/TapLaunch.app`。

### 4.2 打包 DMG

```bash
scripts/dmg.sh
```

校验 `dist/TapLaunch.app` 签名，把 App 和 `/Applications` 符号链接放入临时目录，用 `hdiutil create -format UDZO` 生成 `dist/TapLaunch.dmg`，最后 `hdiutil verify`。

### 4.3 只编译原型 helper

```bash
scripts/build.sh
```

输出 `.build/probe`，并复制 `config.example.json` 为 `.build/config.json`。旧版命令行测试（`tests/check.sh`、`tests/watch.sh`、`tests/open-close.sh`、`tests/metadata.sh`、`tests/shortcut.sh`、`scripts/chrome-test.sh`）依赖这个路径。

## 5. 测试流程

### 5.1 引擎冒烟测试（推荐每次改动后运行）

```bash
scripts/app.sh
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift tests/AppSmoke.swift -o .build/smoke
.build/smoke
```

它会在临时 home 中真实注册一个带唯一 label 的 LaunchAgent，覆盖：

- 独立按钮与组合按钮的触发文件/plist/快捷指令路径；
- 安装、重复安装、暂停、恢复、卸载；
- 旧版 Toggle 配置迁移；
- helper 被触发时的跳过行为；
- 编辑按钮不会改写共享 helper plist。

### 5.2 清理匹配测试

```bash
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift app/ShortcutLibrary.swift tests/Cleanup.swift -o .build/test-cleanup
.build/test-cleanup
```

验证孤立快捷指令、重复后缀、共享导出和无关名称的匹配逻辑。

### 5.3 名称与快捷指令模板测试

```bash
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift tests/Names.swift -o .build/names
.build/names

tests/shortcut.sh
```

`tests/shortcut.sh` 生成临时未签名 `.shortcut` 并校验路径、覆盖标志和随机数输入绑定。

### 5.4 配置校验与并发防重

```bash
tests/check.sh
```

基于 `.build/probe` 和 `config.example.json` 测试 `plan`、`generate`、非法动作拒绝、12 路并发防重、禁用状态和配置校验。全部在临时目录运行，不注册服务。

### 5.5 原型 launchd 测试（可选，会临时注册服务）

以下脚本在旧版原型上运行，会在 `gui/<uid>` 注册临时 label，结束或异常时尝试清理；运行期间 macOS 可能提示后台活动通知：

```bash
tests/watch.sh       # 3 个临时模拟服务，约 30–60 秒；验证注册不误触发、并行与卸载隔离
tests/open-close.sh  # 编译并注册临时测试 App，验证关→开→关和正常退出
```

`tests/metadata.sh <已有 iCloud 文件路径>` 只验证 launchd 下能读取元数据；它不会修改文件，也不读取内容。

### 5.6 测试隔离原则

写新测试时：

```swift
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let label = "local.taplaunch.helper.test." + UUID().uuidString.lowercased()
let engine = Engine(home: root,
                    resources: URL(fileURLWithPath: "dist/TapLaunch.app/Contents/Resources"),
                    helperLabel: label)
defer {
    try? engine.remove(button)
    try? FileManager.default.removeItem(at: root)
}
```

- 不要使用 `Engine()` 默认值在测试中执行安装/卸载。
- 测试结束检查 `launchctl list | grep taplaunch`，不应留下临时 label。
- 运行 UI 或测试前，若真实 Mac 上已经安装了 TapLaunch，确认测试 label 与其他任务不冲突。

## 6. 修改与扩展指南

### 6.1 新增动作模式

1. 在 `handler/phase0.swift` 的 `Mode` 枚举、`Action.plan(running:)` 和执行逻辑中添加模式；确保仍是白名单、非强制结束。
2. 在 `app/ButtonSpec.valid`、`operation`、`shortcutName` 以及 `app/Theme.swift` 的 `modeOptions` 中补充名称、说明、图标和颜色。
3. 更新 `app/Setup.swift`（如向导需要）、`app/TapLaunch.swift`（动作卡片和警告文案）。
4. 更新 `config.example.json`、测试和本文档/架构文档。
5. 运行完整测试并手动验证“本机测试”按钮和一次真实触发。

不要重新引入没有明确语义的 Toggle；每个按钮应当是明确动作。

### 6.2 修改快捷指令模板

`shortcuts/template.plist` 是实测可用的原生模板。修改时：

- 保持随机数动作与覆盖保存动作的输入关联（`WFInput.Value.OutputUUID` 必须等于随机数动作的 `UUID`）；
- 路径占位符保持 `MuseWake/wake.txt`，由 `scripts/shortcut.swift` 校验并替换为 `TapLaunch/<id>.txt`；
- 运行 `tests/shortcut.sh` 与 `scripts/shortcut.sh --sign demo "TapLaunch Demo"` 验证签名；
- 同步更新 `docs/ARCHITECTURE.md`。

### 6.3 修改后台注册方式

- 保持单一 `local.taplaunch.helper` 与单一 plist；不要恢复每按钮 LaunchAgent。
- 如果必须修改 plist 内容，更新 `Engine.helperJob(folder:)`，并考虑现有用户升级时的迁移。
- 任何对 helper 可执行文件的更新都会让 macOS 把它视为更新后的后台项；保持版本清晰，并只在实际内容不同的时候写文件。
- 修改后验证：`plutil -lint`、`launchctl print gui/$(id -u)/local.taplaunch.helper`、`launchctl list | grep taplaunch`。

### 6.4 修改 UI 与本地化

- 颜色和常用组件集中在 `app/Theme.swift`；不要在各视图里散落硬编码颜色。
- 新增或修改文案统一使用 `L()` / `Lf()`，并在 `app/Localization.swift` 的 `zh` 表补上中文；默认英文是 key。
- 侧栏底部语言选择器通过 `@AppStorage(L10n.defaultsKey)` 切换；`Dashboard` 使用 `.id(languageRaw)` 触发子视图即时重绘。
- `tests/Names.swift` 同时验证英文和中文的快捷指令命名，改文案后确认通过。
- 主界面状态集中在 `Dashboard`（`app/TapLaunch.swift`），样式改动保持 `running = engine.helperActive() && engine.exists(engine.trigger(draft))` 与 `saved?.enabled == false` 的状态优先级。
- 快捷指令导入/删除确认属于系统窗口，不要在 App 内伪造“已完成”状态；以 `launchctl`/文件/系统返回为准。
- 图标脚本 `scripts/icon.swift` 当前保留项目原有图标设计；未经明确需求不要更换视觉标识。

## 7. 权限与签名开发注意事项

- 当前使用 ad-hoc 签名，每次 `scripts/app.sh` 都会改变 cdhash；系统设置里的“辅助功能”授权因此需要移除旧条目并重新添加当前 App。
- 这不影响“打开/退出/重启应用”本身，只影响“删除并前往快捷指令”的自动定位。
- 如果你在开发自动定位：
  - 必须先用 `AXIsProcessTrusted()` 检查权限，没有就引导用户授权，不要静默失败。
  - 自动操作只允许打到系统删除确认框，最终确认由用户完成。
  - 在测试自动定位时使用“清理残留快捷指令 → 测试自动定位”，弹出确认框后点“取消”。
- 发布正式版本时需要 Developer ID 签名 + notarization；这也会让 Accessibility 授权在版本升级间保持稳定。

## 8. 发布清单

1. 确认 `scripts/app.sh` 中版本号（`CFBundleShortVersionString` / `CFBundleVersion`）更新。
2. 运行：
   ```bash
   scripts/app.sh
   scripts/dmg.sh
   ```
3. 运行第 5 节全部自动化测试。
4. 校验：
   ```bash
   codesign --verify --deep --strict dist/TapLaunch.app
   hdiutil verify dist/TapLaunch.dmg
   ```
5. 如发布到 GitHub Releases：
   ```bash
   git tag v0.4.1
   git push origin v0.4.1
   gh release create v0.4.1 dist/TapLaunch.dmg \
     --title "TapLaunch v0.4.1" \
     --notes "zero-resident shared TapLaunch Helper; fewer background activity notices; UI refresh."
   ```
6. 说明构建限制：预构建 DMG 是当前架构（Apple Silicon）和 ad-hoc 签名，未公证；其他架构或需要无障碍自动定位的用户建议从源码构建。
7. 不提交 `dist/`、`.build/`、`.DS_Store`、`*.shortcut`、本地 `config.json` 或本地开发笔记（见 `.gitignore`）。

## 9. 调试速查

```bash
# 共享 helper 是否加载、最近运行情况
launchctl print gui/$(id -u)/local.taplaunch.helper

# 所有 TapLaunch 相关 launchd 任务
launchctl list | grep -i taplaunch

# 查看按钮配置与日志
cat "$HOME/Library/Application Support/TapLaunch/<id>/config.json"
tail -n 30 "$HOME/Library/Application Support/TapLaunch/<id>/events.log"
tail -n 30 "$HOME/Library/Application Support/TapLaunch/<id>/errors.log"

# 手动模拟一次触发（仅用于调试，会执行真实动作；可用“本机测试”按钮代替）
ls -l "$HOME/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/TapLaunch"

# 查看最近的系统后台活动提示（只读）
/usr/bin/log show --last 15m --info \
  --predicate 'process == "BackgroundTaskManagementAgent" AND eventMessage CONTAINS "Posting advisory"'
```

正常空闲状态下 helper 的 `state = not running`；这是预期行为，不是没安装成功。

## 10. 本地笔记与仓库边界

以下文件/目录是开发者本地的规划、实验记录或构建产物，已通过 `.gitignore` 排除，不会进入 GitHub：

- `PLAN.md`、`DEV-BRIEF.md`：早期规划和交接笔记。
- `docs/phase0-experiment.md`、`docs/power-wake.md`、`docs/competitors.md`、`docs/remote-control-landscape.md`：本地原始实验/调研笔记；公开版内容已整理进 `ARCHITECTURE.md`、`LANDSCAPE.md`、`WAKE_OPTIONS.md`。
- `.build/`、`dist/`、`*.shortcut`、`*.log`、`config.json`、`.DS_Store`。

新增本地笔记时优先写入上述被忽略路径，或扩展 `.gitignore`，不要把个人开发记录混进公开仓库。
