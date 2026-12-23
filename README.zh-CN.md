# TapLaunch

**把 iPhone 快捷指令变成 Mac 的按需远程启动器。** 点一下手机按钮，通过你自己的 iCloud Drive 唤醒 Mac 上的 AI 助手或任何预先批准的应用——不用装 iPhone App、没有服务器、Mac 上也没有常驻后台进程。

**简体中文** · [English](README.md) · [架构原理](docs/zh-CN/ARCHITECTURE.md) · [开发指南](docs/zh-CN/DEVELOPMENT.md) · [方案对比](docs/zh-CN/LANDSCAPE.md) · [睡眠与唤醒](docs/zh-CN/WAKE_OPTIONS.md)

---

## 为什么做 TapLaunch

Mac 上可能长期跑着 AI 助手、编程 Agent 和一堆日常应用。你离开电脑后，常见的情况是：

- 以 macOS App 形式运行的 AI 助手或 Agent 客户端不小心退出了，你希望不用远程桌面就能让它在家里那台 Mac 上重新跑起来；
- 内存吃紧或进程太多时，系统或工具停掉了一堆任务，需要把关键应用重新打开恢复工作；
- 你只是想在外面让 Mac 打开一个应用、重启卡住的应用，或者按一下就把整套工作环境都打开；
- 你不想为了按一个按钮而常驻远程控制客户端，也不想在家开 SSH、端口转发、VPN 或第三方中转服务器。

TapLaunch 的做法很轻：**iPhone 快捷指令写入一个 iCloud 文件 → macOS 自带的 `launchd` 发现文件夹变化 → 按需启动 `TapLaunch Helper` → 执行 Mac 本地白名单里的动作 → 立刻退出。** 手机端只需要系统自带的“快捷指令”，Mac 端没有 TapLaunch 常驻进程占内存。

> **先说明边界：** TapLaunch 只能操作一台**已经醒着、已登录、联网且 iCloud Drive 正在同步的 Mac**。它不能让睡眠中的 Mac 醒来，也不能给关机的 Mac 开机；它不是远程桌面，也不是任意命令执行器。详见 [睡眠、唤醒与边界](docs/zh-CN/WAKE_OPTIONS.md)。

## 典型使用场景

| 场景 | 用法 |
| --- | --- |
| 远程唤醒 / 重启 AI 助手 | 给以 macOS App 形式运行的 AI 助手或 Agent 客户端（例如 Muse、T3 Code 等）创建“重启”或“打开”按钮。它崩溃、退出或被停掉后，在 iPhone 点一下即可重新拉起。 |
| 唤醒任何 Mac 应用 | 为 Chrome、备忘录、终端或任意已安装 App 生成独立快捷指令按钮；可以放主屏幕、锁定屏幕或绑定到 Action Button。 |
| 一键工作环境 | 把多个 App 组合成一个按钮，例如“工作模式” = 编辑器 + 浏览器 + 聊天工具。 |
| 远程退出或重启吃内存的应用 | “退出”发送正常退出请求，让 App 有机会保存或弹出保存对话框；“重启”请求正常退出，最多等待 20 秒后重新打开，不强制结束进程。 |
| 暂停某个按钮 | 暂时不想让手机触发某个动作时暂停该按钮，恢复时不需要重新导入快捷指令。 |
| 清理旧快捷指令 | 删除本机按钮后，自动定位快捷指令 App 里的对应条目并打开系统删除确认框，最终确认仍由你点击。 |

## 特性

- **零常驻**：所有按钮共用一个按需任务 `TapLaunch Helper`。macOS 只在 iCloud 的 `TapLaunch` 文件夹变化时临时启动它，执行完立即退出；配置 App 关闭最后一个窗口也会退出。
- **iPhone 不用装 App**：按钮就是系统快捷指令，支持主屏幕、锁定屏幕、Action Button 和 Siri。
- **无服务器、无账号**：没有第三方云、VPN、开放端口、遥测或第三方依赖；触发信号只走你自己的 iCloud Drive。
- **原生 SwiftUI macOS App**：macOS 14+，App 约 1.8 MB，含按钮列表、动作编辑、应用选择、日志和残留快捷指令清理。
- **自动生成并签名快捷指令**：选择 App 后自动生成 `.shortcut` 文件，通过 Apple `shortcuts sign --mode anyone` 签名；打开文件点“添加快捷指令”即可导入。
- **本地白名单安全模型**：Helper 从不把触发文件内容当作指令，只执行本机 `config.json` 中经过校验的动作和 Bundle ID。
- **可恢复的本机安装**：安装、修复、暂停、恢复、删除都幂等；plist 生成后先 `plutil -lint`，注册后用 `launchctl print` 读回确认，失败会回滚。
- **少打扰的系统通知**：所有按钮共用一个 helper，日常增删/编辑按钮只改本地配置，不重写服务文件，不会反复触发 macOS 后台活动提醒。

## 工作原理

```mermaid
flowchart LR
    A["iPhone 快捷指令<br/>生成随机数"] --> B["写入 iCloud Drive<br/>Shortcuts/TapLaunch/&lt;id&gt;.txt"]
    B --> C["macOS launchd<br/>WatchPaths 监听 TapLaunch 文件夹"]
    C --> D["按需启动 TapLaunch Helper"]
    D --> E{"核对每个按钮的<br/>文件元数据 / stamp / 锁 / 防抖"}
    E -- "无有效变化" --> X["直接退出"]
    E -- "有效触发" --> F["打开 / 退出 / 重启<br/>白名单中的 App"]
    F --> X
```

1. 在 iPhone 上点快捷指令：生成随机数，覆盖写入 `iCloud Drive/Shortcuts/TapLaunch/<按钮ID>.txt`。
2. iCloud 把变化同步到 Mac 后，macOS 自带的 `launchd` 通过 `WatchPaths` 发现 `TapLaunch` 文件夹变化，启动 `TapLaunch Helper`。
3. Helper 只检查触发文件的元数据（inode、修改时间），与每个按钮自己的 `.stamp` 比较；再通过文件锁、时间窗口和每按钮防抖过滤掉注册唤醒、iCloud 重复写入和过期事件。
4. 校验通过的按钮执行动作：`open -b <Bundle ID>` 打开或前置应用，`NSRunningApplication.terminate()` 请求正常退出；重启会等待应用退出后再打开。
5. 日志写入对应按钮目录，Helper 随即退出。**不会留下常驻内存进程。**

完整设计、状态校验和安全模型见 [docs/zh-CN/ARCHITECTURE.md](docs/zh-CN/ARCHITECTURE.md)。

## 安装与使用

### 方式一：下载 Release

从 [Releases](https://github.com/Karson421/taplaunch/releases) 下载 `TapLaunch.dmg`，打开后把 `TapLaunch.app` 拖入“应用程序”。

当前预构建版本：

- 面向 **Apple Silicon** Mac，最低 macOS 14；
- 使用 ad-hoc 本机临时签名，**未经 Apple 公证**。首次打开需要在“系统设置 → 隐私与安全性 → 仍要打开”中放行（或右键 App 选择“打开”）。

### 方式二：从源码构建

需要 macOS 14+ 和 Swift 工具链（安装 Xcode Command Line Tools 即可，没有 Xcode 工程文件）：

```bash
git clone https://github.com/Karson421/taplaunch.git
cd taplaunch

scripts/app.sh    # 编译 SwiftUI App、TapLaunch Helper、生成器和图标，输出 dist/TapLaunch.app
scripts/dmg.sh    # 校验签名并生成 dist/TapLaunch.dmg
open dist/TapLaunch.app
```

脚本只使用系统自带的 `swiftc`、`codesign`、`iconutil`、`hdiutil`，没有第三方依赖。也可以用 `scripts/build.sh` 只编译命令行 helper 到 `.build/`。

### 首次配置

1. 打开 TapLaunch，点“选择应用”，选择一个或多个 App。
   - 默认每个应用生成一条“打开”快捷指令按钮；
   - 选择“组合成一条”可把多个 App 合成一个按钮和一条快捷指令；
   - 相同打开动作的按钮会自动跳过。
2. 确认名称后点“确认并配置”。程序会安装监听、生成并签名快捷指令，然后自动打开第一条导出文件；在系统窗口点“添加快捷指令”，其余文件逐条“打开导入”。
3. 在左下角“在访达中查看触发文件”打开 iCloud 的 `TapLaunch` 文件夹，右键选择“保留下载 / Keep Downloaded”，避免 macOS 清理本地触发文件。
4. 用同一 Apple 账户开启快捷指令同步，把按钮放到 iPhone 主屏幕、锁定屏幕或 Action Button。点一下后回 Mac 的 TapLaunch 看“日志”。

> 快捷指令必须由你在系统窗口点“添加”；Apple 不允许 App 静默安装快捷指令。签名快捷指令时，副本会交给 Apple 做校验。

### 动作类型

| 动作 | 行为 |
| --- | --- |
| **打开** | 目标 App 未运行则启动；已运行则带到前台。 |
| **退出** | 只对正在运行的目标 App 发送正常退出请求，保留保存对话框和正常退出流程，不强杀。 |
| **重启** | 请求运行中的目标 App 正常退出，最多等待 20 秒，再重新打开；超时会记录错误，不会强制结束进程。 |

一个按钮可以包含多个目标 App。每个按钮独立触发、独立防抖。旧版 Toggle（开关切换）模式已移除。

## 权限、隐私与安全

- **信号来源**：只有登录同一 Apple 账户并同步 iCloud Drive 的设备能写触发文件。
- **白名单执行**：`TapLaunch Helper` 只加载本机 `~/Library/Application Support/TapLaunch/<按钮ID>/config.json` 中的配置；动作 ID 和 Bundle ID 都经过严格格式校验，触发文件内容不参与执行。
- **无服务器、无遥测**：没有第三方依赖、统计 SDK、开放端口或账号系统。
- **不强制结束进程**：退出/重启使用正常终止请求；有未保存内容的 App 可能停在保存对话框，日志记录 `quit-requested` 或超时错误，不会 `kill -9`。
- **辅助功能只用于清理快捷指令**：只有“删除并前往快捷指令”的自动定位需要辅助功能权限；它只定位并打开系统删除确认框，最终确认由你点击。不授权也可复制名称手动搜索。
- **临时签名与权限重置**：当前开发版使用 ad-hoc 签名，macOS 将辅助功能授权绑定到代码签名。重新编译后，需要在“系统设置 → 隐私与安全性 → 辅助功能”中移除旧 TapLaunch 条目，再重新添加当前 App。这不影响打开/退出/重启。
- **系统后台提醒**：首次注册 helper（或新版本更新 helper 程序）时，macOS 可能显示一条“App Background Activity — TapLaunch Helper…”通知；这是系统对后台任务的管理提示，不是 TapLaunch 的警告。日常编辑按钮不会重写服务，也不会反复弹出。

### 本机文件位置

| 位置 | 内容 |
| --- | --- |
| `~/Library/Application Support/TapLaunch/TapLaunch Helper` | 所有按钮共用、由 `launchd` 按需启动的 helper。 |
| `~/Library/Application Support/TapLaunch/<按钮ID>/` | 每个按钮的 `button.json`、`config.json`、`.stamp`、防抖记录、导出快捷指令、`events.log`、`errors.log`。 |
| `~/Library/LaunchAgents/local.taplaunch.helper.plist` | 唯一的用户级 LaunchAgent，监听 iCloud 的 `TapLaunch` 文件夹。 |
| `~/Library/Application Support/TapLaunch/events.log` / `errors.log` | `launchd` 捕获的 helper 标准输出/错误。 |
| iCloud Drive `Shortcuts/TapLaunch/<按钮ID>.txt` | 每个按钮的触发文件；删除按钮后默认保留。 |

## 已知限制

- **Mac 必须已经醒着、已登录、联网并同步 iCloud Drive。** 睡眠或关机的 Mac 无法收到 iCloud 文件事件。电源与唤醒方案见 [docs/zh-CN/WAKE_OPTIONS.md](docs/zh-CN/WAKE_OPTIONS.md)。
- **依赖 iCloud 同步**：延迟可能有几秒，也可能因网络、iCloud 队列或“优化存储”清理本地文件而丢失；手机端没有执行成功回执。
- **退出/重启不是强制结束**：有未保存文档的 App 会停在保存对话框；退出 AI 助手可能中断会话或 agent，请提前保存。重启最多等待 20 秒。
- **不是远程桌面、SSH 或通用自动化**：只支持白名单 App 动作，不接受手机传来的任意命令或脚本。
- **预构建 DMG 未公证**：它是 Apple Silicon + ad-hoc 签名；严格 Gatekeeper 环境下建议从源码构建，或使用 Developer ID 签名并公证的版本。
- **重新编译后需重新授权辅助功能**：见上文。

## 项目结构

```text
.
├── app/                       # SwiftUI macOS App 源码
│   ├── TapLaunch.swift        # 主窗口、侧栏、按钮编辑与安装流程
│   ├── Setup.swift            # 选择应用与首次配置向导
│   ├── Cleanup.swift          # 残留快捷指令清理与自动定位
│   ├── ShortcutMenu.swift     # 用辅助功能定位并打开系统删除确认框
│   ├── ShortcutLibrary.swift  # shortcuts list / 导出名称匹配
│   ├── Engine.swift           # 本机安装、共享 helper、LaunchAgent、快捷指令签名
│   └── Theme.swift            # 设计系统与通用 UI 组件
├── handler/phase0.swift       # TapLaunch Helper 源码（CLI + WatchPaths 校验 + 执行）
├── scripts/                   # 构建、DMG、图标、快捷指令生成脚本
├── shortcuts/template.plist   # 原生快捷指令动作模板
├── tests/                     # 冒烟、清理、命名、协议与本地验证脚本
├── docs/                      # 英文文档
├── docs/zh-CN/                # 中文文档
├── README.md                  # 英文介绍页（默认）
└── config.example.json        # 命令行 helper 示例配置
```

## 文档与开发

- [docs/zh-CN/ARCHITECTURE.md](docs/zh-CN/ARCHITECTURE.md)：组件、触发校验算法、共享 helper、快捷指令生成/清理、安全模型和 macOS 权限细节。
- [docs/zh-CN/DEVELOPMENT.md](docs/zh-CN/DEVELOPMENT.md)：构建流程、开发约束、测试、发布清单和隔离测试方法。
- [docs/zh-CN/LANDSCAPE.md](docs/zh-CN/LANDSCAPE.md)：TapLaunch 在远程控制方案中的定位与竞品对比。
- [docs/zh-CN/WAKE_OPTIONS.md](docs/zh-CN/WAKE_OPTIONS.md)：锁屏、睡眠、关机状态和保持 Mac 可达的方案。

快速验证（项目根目录）：

```bash
# 构建 App
scripts/app.sh

# 引擎冒烟测试（临时 home + 独立 launchd label，不改动真实按钮）
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift tests/AppSmoke.swift -o .build/smoke
.build/smoke

# 清理匹配测试
swiftc -module-cache-path .build/modules -enable-bare-slash-regex \
  app/Localization.swift app/Engine.swift app/ShortcutLibrary.swift tests/Cleanup.swift -o .build/test-cleanup
.build/test-cleanup

# 配置校验、并发防重与 plist 检查
tests/check.sh
```

## 许可

本仓库公开用于展示与作品集，**不附带开源许可证**；除另有说明外，作者保留所有权利。TapLaunch 不使用 MIT 许可。

---

**简体中文** · [English](README.md) · [架构原理](docs/zh-CN/ARCHITECTURE.md) · [开发指南](docs/zh-CN/DEVELOPMENT.md) · [方案对比](docs/zh-CN/LANDSCAPE.md) · [睡眠与唤醒](docs/zh-CN/WAKE_OPTIONS.md)
