# TapLaunch

**把 iPhone 快捷指令变成 Mac 的按需远程启动器。** 点一下手机按钮，通过你自己的 iCloud Drive 唤醒 Mac 上的 AI 助手或任何应用——不用装 iPhone App、没有服务器、没有 Mac 常驻后台进程。

[![Platform](https://img.shields.io/badge/platform-macOS%2014%2B-black)](#安装与使用)
[![Language](https://img.shields.io/badge/Swift-SwiftUI-orange)](app)
[![Dependencies](https://img.shields.io/badge/dependencies-none-success)](docs/ARCHITECTURE.md)
[![Resident](https://img.shields.io/badge/resident%20process-zero-blue)](docs/ARCHITECTURE.md)

[English overview](#english-overview) · [工作原理](docs/ARCHITECTURE.md) · [开发指南](docs/DEVELOPMENT.md) · [竞品与场景](docs/LANDSCAPE.md) · [睡眠与唤醒](docs/WAKE_OPTIONS.md)

---

## 为什么做 TapLaunch

Mac 上可能长期跑着 AI 助手、编程 Agent、工作应用和一堆任务。你离开电脑后，常见的情况是：

- AI 助手或 Agent 客户端不小心退出了，你想让它在家里那台 Mac 上重新跑起来；
- 内存吃紧时，macOS 或工具停掉了一堆任务，需要把关键应用重新开场；
- 你只是想在外面让 Mac 打开一个应用、重启一个卡住的 App，或者按一下就把常用工作环境全部打开；
- 你不想为了按一个按钮而常驻一个远程控制客户端，也不想在家里开 SSH、VPN、端口转发或第三方中转服务器。

TapLaunch 的做法很轻：**iPhone 快捷指令写一个 iCloud 文件 → macOS 自带的 launchd 监听文件变化 → 临时拉起 TapLaunch Helper → 执行预先在 Mac 上批准的动作 → 立刻退出。** 手机端只用系统自带的“快捷指令”，Mac 端不驻留常开进程。

> **边界先说清楚**：TapLaunch 只能操作一台**已经醒着、已登录、联网且 iCloud Drive 在同步的 Mac**。它不能让睡眠中的 Mac 醒来，也不能给关机的 Mac 开机；它也不是远程桌面或任意命令执行器。

## 典型使用场景

| 场景 | 用法 |
| --- | --- |
| 远程唤醒 / 重启 AI 助手 | 为以 macOS App 形式运行的 AI 助手或 Agent 客户端（例如 Muse、T3 Code 等）创建一个“重启”或“打开”按钮。它崩溃、退出或被停掉后，在 iPhone 上点一下即可重新拉起。 |
| 唤醒任何 Mac 应用 | 为 Chrome、备忘录、终端或任意已安装 App 生成独立快捷指令按钮；可以放在主屏幕、锁定屏幕或绑定到 Action Button。 |
| 一键工作环境 | 把多个 App 组合成一条按钮，例如“工作模式” = 打开编辑器 + 浏览器 + 聊天工具。 |
| 远程退出或重启吃内存的应用 | “退出”会发送正常退出请求，让 App 有机会保存或弹出保存对话框；“重启”最多等待 20 秒后重新打开，不强制结束进程。 |
| 暂停某个按钮 | 暂时不想让手机触发某个动作时暂停监听，恢复时无需重新导入快捷指令。 |
| 清理旧快捷指令 | 删除本机按钮后，可以自动定位对应的“快捷指令”并请求系统显示删除确认框，最终确认仍由你点击。 |

## 特性

- **零常驻**：所有按钮共用**一个** launchd 按需任务 `TapLaunch Helper`；它只在 iCloud 的 `TapLaunch` 文件夹变化时被系统临时唤醒，执行完立即退出。配置 App 关闭最后一个窗口也会退出。
- **iPhone 不装 App**：按钮就是系统快捷指令，支持主屏幕、锁定屏幕、Action Button、Siri。
- **不依赖服务器**：没有账号系统、没有中转服务器、没有 VPN、不开端口、没有遥测和第三方依赖；信号只走你自己的 iCloud Drive。
- **原生 SwiftUI macOS App**：macOS 14+，约 1.8 MB 的 App 包，界面包含按钮列表、动作选择、目标应用管理、日志和快捷指令清理。
- **自动生成并签名快捷指令**：选择 App 后自动生成 `.shortcut` 文件，通过 Apple `shortcuts sign --mode anyone` 签名，打开文件点“添加快捷指令”即可导入。
- **安全白名单**：Helper 不读取触发文件内容，也不执行文件里的任何数据；能做什么只由 Mac 本地 `config.json` 里的动作和 Bundle ID 决定。
- **可恢复的本机安装**：安装、修复、暂停、恢复、删除都幂等；plist 生成后先 `plutil -lint`，注册后 `launchctl print` 读回确认，失败会回滚。
- **低打扰的系统通知**：只有一个共享后台 helper，日常增删或编辑按钮只改本地配置，不重写服务文件，不会反复触发 macOS 的后台活动提示。

## 工作原理

```mermaid
flowchart LR
    A["iPhone 快捷指令<br/>生成随机数"] --> B["写入 iCloud Drive<br/>Shortcuts/TapLaunch/&lt;id&gt;.txt"]
    B --> C["macOS launchd<br/>WatchPaths（监听 TapLaunch 文件夹）"]
    C --> D["按需启动 TapLaunch Helper"]
    D --> E{"核对每个按钮的<br/>文件元数据 / stamp / 锁 / 防抖"}
    E -- "无有效变化" --> X["直接退出"]
    E -- "有效触发" --> F["打开 / 退出 / 重启<br/>白名单中的 App"]
    F --> X
```

1. iPhone 上点快捷指令：生成随机数，覆盖写入 `iCloud Drive/Shortcuts/TapLaunch/<按钮ID>.txt`。
2. iCloud 把文件同步到 Mac 本地后，macOS 自带的 `launchd` 通过 `WatchPaths` 发现 `TapLaunch` 文件夹变化，启动 `TapLaunch Helper`。
3. Helper 只检查触发文件的元数据（inode、修改时间等），与每个按钮自己的 `.stamp` 比较；再通过文件锁、时间窗口和每按钮防抖过滤掉注册触发、iCloud 重复写入和过期事件。
4. 校验通过的按钮执行对应动作：`open -b <Bundle ID>` 打开/前置应用，`NSRunningApplication.terminate()` 请求正常退出；重启会等待退出完成再打开。
5. 日志写入该按钮目录，Helper 退出。**没有常驻进程占用内存。**

更完整的设计、状态与安全模型见 [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)。

## 安装与使用

### 方式一：下载 Release（推荐给直接使用者）

从 [Releases](https://github.com/Karson421/taplaunch/releases) 下载 `TapLaunch.dmg`，打开后把 `TapLaunch.app` 拖入“应用程序”。

当前预构建版本：

- 面向 **Apple Silicon** Mac，最低 macOS 14；
- 使用本机临时签名（ad-hoc），**未经过 Apple 公证**，首次打开会被 Gatekeeper 拦截，需要在“系统设置 → 隐私与安全性”里手动选择“仍要打开”（或右键 App 选择“打开”）。

### 方式二：从源码构建

需要 macOS 14+ 和 Swift 工具链（安装 Xcode Command Line Tools 即可，无需 Xcode 工程文件）：

```bash
git clone https://github.com/Karson421/taplaunch.git
cd taplaunch

scripts/app.sh    # 编译 SwiftUI App + TapLaunch Helper + 生成器 + 图标，输出 dist/TapLaunch.app
scripts/dmg.sh    # 校验签名并生成 dist/TapLaunch.dmg
open dist/TapLaunch.app
```

脚本只使用系统自带的 `swiftc`、`codesign`、`iconutil`、`hdiutil`，没有第三方依赖。也可以直接执行 `scripts/build.sh` 只编译命令行 helper 到 `.build/`。

### 首次配置

1. 打开 TapLaunch，点“选择应用”，选择一个或多个 App。
   - 默认每个应用生成一条“打开”快捷指令；
   - 选择“组合成一条”可以把多个 App 合成一个按钮（共用一条快捷指令）；
   - 已存在相同打开动作的按钮会自动跳过，避免重复创建。
2. 确认名称后点“确认并配置”。程序会安装监听、生成并签名快捷指令，然后自动打开第一条导出文件；在系统窗口里点“添加快捷指令”。其余快捷指令依次“打开导入”。
3. 在左下角“在访达中查看触发文件”打开 iCloud 的 `TapLaunch` 文件夹，右键选择“保留下载 / Keep Downloaded”，避免 macOS 把触发文件从本地清理掉。
4. 用同一 Apple 账户让快捷指令同步到 iPhone，把按钮放到主屏幕 / 锁定屏幕 / Action Button，点一下，再回到 Mac 的 TapLaunch 看“日志”。

> 快捷指令导入必须由你在系统窗口点“添加”；Apple 不允许 App 静默安装快捷指令。签名快捷指令时，副本会交给 Apple 做校验。

### 动作类型

| 动作 | 行为 |
| --- | --- |
| **打开** | 若目标 App 未运行则启动；已运行则带到前台。 |
| **退出** | 只对正在运行的目标 App 发送正常退出请求，保留保存对话框和正常退出流程，不强杀。 |
| **重启** | 请求运行中的目标 App 正常退出，最多等待 20 秒，然后重新打开。等待超时会记日志并报错，不会强制结束进程。 |

一个按钮可以包含多个目标 App。每个按钮独立触发、独立防抖；旧版的 Toggle（开关切换）模式已移除。

## 权限、隐私与安全

- **信号来源**：只有登录同一 Apple 账户并同步 iCloud Drive 的设备能写触发文件。
- **白名单执行**：`TapLaunch Helper` 只加载 Mac 本地 `~/Library/Application Support/TapLaunch/<按钮ID>/config.json`，动作 ID 和 Bundle ID 都经过格式校验；触发文件只是产生文件系统事件，它的内容从不参与执行。
- **无服务器、无遥测**：没有第三方依赖，不收集使用数据，不打开网络端口，不需要账号。
- **不强制结束进程**：退出和重启使用正常终止请求；有未保存内容的 App 可能停在保存对话框，日志会记录 `quit-requested` 或超时错误，但不会 `kill -9`。
- **快捷指令自动清理需要辅助功能权限**：只有“删除并前往快捷指令”的自动定位功能需要“辅助功能”许可；它只会定位并打开系统删除确认框，**最终删除仍需你点击确认**。不授权也能复制名称手动搜索。
- **临时签名与权限重置**：当前开发构建使用 ad-hoc 签名，macOS 把辅助功能权限和代码签名绑定。每次重新编译后，需要先在“系统设置 → 隐私与安全性 → 辅助功能”中移除旧的 TapLaunch 条目，再重新添加当前 App 并开启。
- **系统后台提醒**：macOS 在首次注册新的后台 helper（或更新 helper 程序）时可能显示一条“App Background Activity — TapLaunch Helper…”通知。这是系统对后台任务的管理提示，不是 TapLaunch 自己的警告；之后正常增删/编辑按钮不会重复弹出。

### 本机文件位置

| 位置 | 内容 |
| --- | --- |
| `~/Library/Application Support/TapLaunch/TapLaunch Helper` | 所有按钮共享的按需执行程序（由 macOS launchd 临时启动）。 |
| `~/Library/Application Support/TapLaunch/<按钮ID>/` | 每个按钮的 `button.json`、`config.json`、`.stamp`、防抖记录、导出快捷指令、`events.log`、`errors.log`。 |
| `~/Library/LaunchAgents/local.taplaunch.helper.plist` | 唯一的用户级 LaunchAgent，监听 iCloud 的 `TapLaunch` 文件夹。 |
| `~/Library/Application Support/TapLaunch/events.log` / `errors.log` | launchd 层捕获的 helper 标准输出/错误。 |
| iCloud Drive 的 `Shortcuts/TapLaunch/<按钮ID>.txt` | 每个按钮的触发文件；删除按钮后默认保留。 |

## 已知限制

- **只能触发已唤醒、已登录的 Mac**。睡眠中的 Mac 收不到 iCloud 文件事件；关机时更无法触发。Mac 上需要保持联网并登录图形会话。如果你的 Mac 经常睡眠，请参考 [docs/WAKE_OPTIONS.md](docs/WAKE_OPTIONS.md) 里的保持唤醒、网络唤醒和定时唤醒方案。
- **依赖 iCloud 同步**：延迟通常几秒，可能因网络、iCloud 队列或“优化存储”而延迟/丢失；没有手机端执行成功回执。触发文件可以保留在云端，但清理本地缓存后需要 iCloud 重新下载。
- **退出/重启不等于强制结束**：有未保存文档的 App 会停在保存对话框；关闭 AI 助手可能会让其当前会话或 agent 下线，请提前保存。重启等待上限为 20 秒。
- **不是远程桌面、SSH 或通用自动化**：只支持白名单里的打开/退出/重启 App，不接受手机传来的任意命令或脚本。
- **预构建包未公证**：DMG 是 Apple Silicon + ad-hoc 签名，首次打开需手动放行；Gatekeeper 严格环境下建议自行从源码构建或使用 Apple Developer ID 签名并公证。
- **重启应用后辅助功能需重新授权**：见上文“临时签名与权限重置”。

## 项目结构

```text
.
├── app/                  # SwiftUI macOS App 源码
│   ├── TapLaunch.swift   # 主窗口、侧栏、按钮编辑与安装流程
│   ├── Setup.swift       # 选择应用向导
│   ├── Cleanup.swift     # 残留快捷指令清理与自动定位
│   ├── ShortcutMenu.swift# 辅助功能定位快捷指令、打开系统删除确认框
│   ├── ShortcutLibrary.swift # shortcuts list / 导出名称匹配
│   ├── Engine.swift      # 本机安装、LaunchAgent、快捷指令签名
│   └── Theme.swift       # 设计系统与通用 UI 组件
├── handler/phase0.swift  # TapLaunch Helper 源码（CLI + WatchPaths 校验 + 执行）
├── scripts/              # 构建、DMG、图标、快捷指令生成脚本
├── shortcuts/template.plist # 原生快捷指令动作模板
├── tests/                # 冒烟、清理、命名、协议测试与本地验证脚本
├── docs/                 # 架构、开发、场景与电源说明
└── config.example.json   # 命令行 helper 的示例配置
```

## 开发与文档

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)：架构、触发校验算法、共享 helper、快捷指令生成/清理、安全模型和 macOS 权限细节。
- [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)：开发流程、编码约束、构建/测试/发布步骤、如何在隔离临时 home 中测试。
- [docs/LANDSCAPE.md](docs/LANDSCAPE.md)：TapLaunch 在远程控制方案里的位置、竞品对比与边界。
- [docs/WAKE_OPTIONS.md](docs/WAKE_OPTIONS.md)：睡眠、锁屏、关机三种状态，以及让 Mac 保持可达的常见方案。

快速验证（在项目根目录执行）：

```bash
# 构建 App
scripts/app.sh

# 引擎冒烟测试（使用临时 home 和独立 launchd label，不会改动真实按钮）
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Engine.swift tests/AppSmoke.swift -o .build/smoke
.build/smoke

# 清理匹配逻辑测试
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Engine.swift app/ShortcutLibrary.swift tests/Cleanup.swift -o .build/test-cleanup
.build/test-cleanup

# 配置校验、并发防重、plist 格式
tests/check.sh
```

## English overview

**TapLaunch** turns iPhone Shortcuts into a zero-resident remote control for your Mac. Tap a shortcut on your iPhone, a random-number file syncs through your own iCloud Drive, macOS `launchd` notices the folder change and starts a lightweight helper on demand, and TapLaunch opens, quits, or restarts pre-approved Mac apps by Bundle ID — then exits immediately. No iPhone app, no server, no VPN, no open ports, no telemetry, and no always-on background process.

A typical use case: your Mac at home is running an AI assistant or coding agent, and it exits unexpectedly or gets stopped under memory pressure. A single TapLaunch shortcut on your iPhone can bring it back (or wake any other Mac app) without remote desktop or SSH. TapLaunch cannot power on a Mac, wake one that is asleep, or run arbitrary commands; the Mac must be awake, logged in, online, and syncing iCloud Drive. The UI and docs are currently in Chinese, with source in Swift/SwiftUI for macOS 14+.

See [Architecture](docs/ARCHITECTURE.md) and [Development](docs/DEVELOPMENT.md) for details.
