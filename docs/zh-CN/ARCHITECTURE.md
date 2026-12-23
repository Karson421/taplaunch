# TapLaunch 架构与实现原理

**简体中文** · [English](../ARCHITECTURE.md) · [中文介绍页](../../README.zh-CN.md)

本文说明 TapLaunch 的实际工作方式、为什么这样设计、安全边界以及 macOS 交互细节。面向使用者请先读 [中文介绍页](../../README.zh-CN.md) 或 [English README](../../README.md)。

## 1. 设计目标

TapLaunch 要解决的问题是：**从 iPhone 远程、轻量、可靠地触发 Mac 上预先批准的 App 动作，同时不在 Mac 上留下常驻后台进程。**

### 目标

1. **零常驻**：配置 App 关闭即退出，不驻留菜单栏、没有守护进程、没有轮询；监听依靠 macOS 自带的 `launchd` 按需启动。
2. **iPhone 端零安装**：只使用系统“快捷指令”，按钮可以放主屏幕、锁定屏幕或 Action Button。
3. **无服务器**：不依赖账号、云端服务、VPN、端口转发或第三方中转；触发信号只通过用户自己的 iCloud Drive 传递。
4. **安全白名单**：手机只能触发 Mac 本地配置过的动作；触发文件内容永远不会成为命令、脚本或路径。
5. **可恢复、幂等、不丢数据**：安装、修复、暂停、恢复、卸载都可以重复执行；退出和重启使用正常终止流程，不强制杀进程。
6. **低资源占用**：原生 Swift + SwiftUI，无第三方依赖；预构建 App 约 1.8 MB，DMG 约 1.6 MB。

### 非目标

- 不是通用远程命令执行、SSH、远程桌面或文件传输工具。
- 不能给关机 Mac 开机，也不能唤醒正在睡眠的 Mac（详见 [WAKE_OPTIONS.md](WAKE_OPTIONS.md)）。
- 不支持手机端任意输入参数或任意脚本；只支持本地白名单中的 App 动作。
- 不提供手机端“执行成功”回执（v1 限制）；日志只在 Mac 本机。
- 不支持 Toggle（开关切换）模式；动作显式分为“打开 / 退出 / 重启”，避免状态歧义和意外操作。

## 2. 组件总览

```text
┌──────────────────────── iPhone ────────────────────────┐
│ 快捷指令：Random Number (1…9999999999)                  │
│          → Save File，覆盖写入                          │
│            Shortcuts/TapLaunch/<按钮ID>.txt             │
└──────────────────────────┬─────────────────────────────┘
                           │ iCloud Drive 同步
                           ▼
┌──────────────────────── macOS ─────────────────────────┐
│ launchd（系统自带）                                      │
│   WatchPaths = .../iCloud~is~workflow~my~workflows/     │
│                 Documents/TapLaunch                     │
│   Label = local.taplaunch.helper                        │
└──────────────────────────┬─────────────────────────────┘
                           │ 文件夹变化时按需启动
                           ▼
┌──────────────────── TapLaunch Helper ──────────────────┐
│ 读取 ~/Library/Application Support/TapLaunch/<id>/      │
│   config.json（白名单）与 button.json                    │
│ 检查 trigger 文件元数据、stamp、文件锁、防抖              │
│ 执行 open -b / terminate() / restart                    │
│ 写该按钮 events.log / errors.log，然后退出               │
└─────────────────────────────────────────────────────────┘
```

本机组件对照：

| 组件 | 位置 | 生命周期 |
| --- | --- | --- |
| SwiftUI 配置 App | `dist/TapLaunch.app`（或 `/Applications`） | 用户打开；关闭最后一个窗口后退出 |
| 共享 helper | `~/Library/Application Support/TapLaunch/TapLaunch Helper` | launchd 按需启动，单次执行后退出 |
| LaunchAgent | `~/Library/LaunchAgents/local.taplaunch.helper.plist` | 常驻配置，由 macOS `launchd` 管理；无进程常驻 |
| 每按钮配置 | `~/Library/Application Support/TapLaunch/<按钮ID>/` | 持久保存，删除按钮时移除该目录 |
| 触发文件夹 | iCloud Drive `Shortcuts/TapLaunch/` | iCloud 同步；每个按钮一个 `.txt` |

## 3. 按钮配置模型

App 中每个按钮对应一个 `ButtonSpec`，保存到 `~/Library/Application Support/TapLaunch/<id>/button.json`：

```json
{
  "id": "7f5674d8-7330-41b7-9b3c-ffac0d405246",
  "name": "Muse",
  "mode": "open",
  "bundleIDs": ["com.meta.endo"],
  "enabled": true,
  "debounceSeconds": 10
}
```

- `id`：小写 UUID（或旧版测试 ID），同时是目录名和触发文件名。
- `name`：本机显示名称，最长 60 个字符，不包含 `/`、`:`。
- `mode`：`open` / `close` / `restart`。
- `bundleIDs`：目标应用 Bundle ID 白名单，使用 Bundle ID 而不是应用名称定位 App。
- `enabled`：暂停时为 `false`。共享 helper 仍可能注册着，但 `config.json` 里该动作会被 `load()` 过滤掉，不会执行。
- `debounceSeconds`：同一按钮的去重间隔，默认 10 秒，允许 1…3600。

同一目录下的 `config.json` 是 helper 真正读取的白名单：

```json
{
  "version": 1,
  "actions": [
    {
      "id": "7f5674d8-7330-41b7-9b3c-ffac0d405246",
      "name": "Muse",
      "mode": "open",
      "enabled": true,
      "bundleIDs": ["com.meta.endo"],
      "debounceSeconds": 10
    }
  ]
}
```

`load()` 会校验：版本为 1、至少一个动作；动作 ID 匹配 `[a-z0-9][a-z0-9-]{0,62}`、不重复；Bundle ID 符合反向域名格式且不重复；`debounceSeconds` 在 1…3600；并且只返回 `enabled == true` 的动作。任何校验失败都拒绝执行。

## 4. 触发流程与防误触

### 4.1 launchd WatchPaths

每个启用的按钮有一个触发文件：

```text
~/Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents/TapLaunch/<按钮ID>.txt
```

所有按钮共用同一个 LaunchAgent，它的 `WatchPaths` 指向整个 `TapLaunch` 文件夹：

```xml
<key>Label</key><string>local.taplaunch.helper</string>
<key>WatchPaths</key><array>
  <string>.../Documents/TapLaunch</string>
</array>
<key>ThrottleInterval</key><integer>1</integer>
<key>ProgramArguments</key><array>
  <string>.../TapLaunch Helper</string>
  <string>watch-all</string>
  <string>.../Application Support/TapLaunch</string>
  <string>.../Documents/TapLaunch</string>
</array>
```

`WatchPaths` 可能在注册监听时、iCloud 替换文件时、甚至其他按钮文件变化时启动 helper，而且 launchd 不会告诉程序是哪一个文件变化、也不保证事件恰好一次。因此 helper 使用自己的每个按钮状态来判定是否执行。

### 4.2 只检查元数据

Helper **不读取触发文件内容作为指令**，只通过 `lstat` 获取：

```text
<inode>:<mtime 秒>:<mtime 纳秒>
```

它将该值与该按钮目录里的 `<id>.stamp` 比较：

1. 当前元数据与 `.stamp` 相同 → 跳过（例如注册监听产生的唤醒）。
2. 修改时间没有前进（`modified <= old`）→ 跳过（避免文件替换/时钟回拨误触）。
3. 修改时间相对当前时间超过 300 秒或超前超过 60 秒 → 更新 `.stamp` 并跳过（过期事件或未来时间）。
4. 校验通过 → 写回新 `.stamp`，继续防抖检查。

随机数内容只用于让 iCloud 和文件系统看到一次真实的写入事件；哪怕文件内容是任意文本，也不会改变要执行的动作。

### 4.3 锁与防抖

每个按钮目录下有：

- `live-<id>.last`：记录上次执行时间戳，用 `O_CREAT | O_RDWR | O_NOFOLLOW` 打开并对它 `flock(LOCK_EX)`，防止并发 helper 同时执行同一按钮。
- 若当前时间与 `.last` 的差值小于 `debounceSeconds`，跳过；否则写入当前时间并执行。

这样即使 iCloud 短时间重复写文件或一次变化触发多次 launchd 唤醒，每个按钮在防抖窗口内也最多执行一次。不同按钮有各自的 `.stamp` 和 `.last`，不会互相影响。

### 4.4 日志

- 执行事件写入该按钮目录的 `events.log`（触发时间、动作 ID、执行结果，例如 `opened com.meta.endo`、`quit-requested com.google.Chrome`）。
- 元数据异常、权限问题、打开失败或退出超时写入 `errors.log`。
- launchd 自身捕获的 helper stdout/stderr 写入应用支持根目录的 `events.log` / `errors.log`。
- App 的“日志”面板显示当前按钮的 `events.log` 和 `errors.log`。

时间日志使用 UTC。手机端没有回执，所以“日志里出现执行记录”才是 Mac 端已处理的可靠证据。

## 5. 执行语义

`Action.plan(running:)` 根据模式和当前运行状态决定目标：

| 模式 | 当前 App 状态 | 行为 |
| --- | --- | --- |
| `open` | 未运行 | `/usr/bin/open -b <bundleID>` 启动 |
| `open` | 已运行 | `open -b` 将应用带到前台 |
| `close` | 运行中 | `NSRunningApplication.terminate()` 发送正常退出请求 |
| `close` | 未运行 | 无事发生 |
| `restart` | 任意 | 对运行中的目标请求正常退出，等待最多 20 秒确认退出，再 `open -b` 打开 |

约束：

- 绝不使用 `kill -9` 或强杀；被拒绝退出、保存对话框阻塞或 20 秒超时都会记录错误，而不是强拆进程。
- 退出/重启 AI 助手类应用可能中断其会话、agent 或未保存内容；App 的警告文案会针对已知的这类应用做提醒。
- 多个目标应用在同一按钮里按配置顺序处理；`open` / `restart` 逐个用 `open -b` 打开，`close` 只针对计划中正在运行的应用。
- `open` 的退出码非 0 会被视为失败写入 `errors.log`。

## 6. 为什么是一个共享 helper

早期原型为每个按钮单独生成一个 LaunchAgent（`local.taplaunch.button.<id>.plist`）和一份 `probe` 可执行文件。这样虽然隔离简单，但在实际使用中有一个明显问题：**每次新建按钮、保存修改、暂停/恢复都会写入新的 plist 或 helper，macOS Background Task Management（BTM）会把它们当作新的后台项目，反复弹出 “App Background Activity — probe can run in the background”。**

当前实现改为：

1. 所有按钮共用一个 `local.taplaunch.helper.plist` 和一个 `TapLaunch Helper`。
2. `WatchPaths` 只监听 `TapLaunch` 文件夹；helper 被唤醒后扫描本机按钮目录，自己找出哪个按钮的触发文件变化了。
3. 新建、编辑、暂停、恢复按钮只更新本机 `config.json` / `button.json`，不重写 plist 和 helper 文件。
4. `ensureHelperBinary()` 只有在文件字节不同时才替换 helper；`ensureSharedHelper()` 只有 plist 字节不同或任务未加载时才重新注册。
5. 旧版每个按钮的 plist、`probe` 可执行文件会在新版首次刷新时自动清理。

这样做的代价是：不同按钮共享 launchd 的 `ThrottleInterval`（设为 1 秒），但每个按钮自己的 10 秒防抖和防重逻辑仍然独立；正常点按几乎无感，并且换来稳定的后台项和更少通知。首次注册 `/local.taplaunch.helper` 或更新 helper 程序时，macOS 仍可能显示一次系统后台活动提示；这是 BTM 的设计，不是本 App 的自定义通知。

## 7. 快捷指令生成

`shortcuts/template.plist` 保存两个原生快捷指令动作，来源是实测可用的“随机数 + 保存文件”组合：

1. `is.workflow.actions.number.random`：生成 1…9999999999 的随机数。
2. `is.workflow.actions.documentpicker.save`：`Ask Where to Save = false`、`Save File Overwrite = true`，目标路径改写为 `TapLaunch/<按钮ID>.txt`，输入绑定到随机数输出。

生成过程（`scripts/shortcut.swift` / App 内置 `generate`）：

- 校验模板结构和目标路径原值；
- 替换 `WFFileDestinationPath` 为 `TapLaunch/<id>.txt`、设置 `WFWorkflowName`；
- 输出二进制 plist 为未签名 `.shortcut`；
- App 再调用 `/usr/bin/shortcuts sign --mode anyone --input … --output …` 得到可用副本，写入该按钮的 `Export/` 目录。

快捷指令命名规则（`ButtonSpec.shortcutName`）：

- 以 `TapLaunch · <动作> ` 开头，例如 `TapLaunch · 打开 Google Chrome + T3 Code (Beta)`；
- 用户自定义的本机名称在不重复、不超长时作为后缀追加；
- `/` 与 `:` 替换为全角字符，控制字符替换为空格；
- 总长度控制在 210 UTF-8 字节内，超长应用列表会缩写并加应用数量。
- 动作名称跟随软件当前语言：默认英文为 **Open / Quit / Restart**，切换中文后为 **打开 / 退出 / 重启**；`TapLaunch · ` 前缀保持不变，旧快捷指令仍可匹配。

这些名称让导出文件、快捷指令库和日志可以互相匹配，也方便清理残留快捷指令。

## 8. 自动定位与清理快捷指令

“删除并前往快捷指令”用于解决：在 TapLaunch 删除本机按钮后，快捷指令 App 里可能还留着对应的快捷指令。

1. `ShortcutLibrary` 通过 `shortcuts list --show-identifiers` 读取快捷指令库，并用按钮导出文件名和 `TapLaunch · ` 前缀匹配候选指令。
2. 用户点击定位后，`ShortcutMenu.request` 先确认当前进程有辅助功能权限（`AXIsProcessTrusted()`），并重新确认目标名称在快捷指令库中唯一。
3. 打开快捷指令 App，用 Accessibility API 找到资料库窗口、聚焦搜索框并输入目标名称；确认结果只剩一个匹配的按钮卡片。
4. 通过 `AXUIElementCopyElementAtPosition` 验证卡片位置，发送右键事件打开上下文菜单，等待菜单中出现 `deleteMenuItemActivated:` 动作并触发它。
5. 检查系统是否弹出包含目标名称的删除确认 sheet（识别 `action-button-2` 取消按钮等元素），然后**停下**，由用户点击最终“删除”。

设计约束：

- 不代点最终删除，不静默删数据。
- 名称重名、焦点变化、无法确认唯一卡片或菜单时都会中止并提示，不做猜测。
- 快捷指令库之外的任何内容都不会被修改。
- 该功能需要“辅助功能”权限；因为当前是 ad-hoc 签名，每次重新构建后 macOS 会把它当作新的 App，需要重新授权。

## 9. 安全与隐私模型

### 威胁边界

- **能修改 iCloud 触发文件的人**：只有登录同一 Apple 账户并能访问该 iCloud Drive 的设备。对方能触发的最坏结果也仅限于本机按钮白名单里的打开/退出/重启，不能注入命令或读取文件内容。
- **触发文件内容**：完全不被解析为指令；helper 只比较元数据。文件名来自本地白名单动作 ID（`<id>.txt`），不来自 iCloud 内容。
- **本地配置**：`config.json` 存在用户目录且由用户自己控制；helper 以当前登录用户身份运行，不需要 root。
- **快捷指令签名**：`shortcuts sign --mode anyone` 会把快捷指令副本交给 Apple 校验，这是 Apple 的签名流程；TapLaunch 本身不上传其他数据。
- **无第三方依赖**：没有网络库、数据库或统计 SDK；App 包只包含自己编译的 Swift 代码和资源。

### 数据流隐私

TapLaunch 不创建账号，不发送遥测，不起服务器，不开监听端口。iPhone 和 Mac 之间唯一的数据通道是 iCloud Drive 中每个按钮的一个文本文件；随机数只用于产生可检测的写入事件，不携带任何业务数据。

## 10. macOS 权限与签名细节

### 辅助功能（Accessibility）

仅用于“自动定位快捷指令删除确认框”。不授权时，打开/退出/重启监听、快捷指令生成和手动复制名称都正常工作。授权入口在“系统设置 → 隐私与安全性 → 辅助功能”。TCC 会把授权绑定到当前代码签名（cdhash）；本项目使用本地 ad-hoc 签名，因此每次重新构建都会让旧授权失效，这是开发版已知限制，不是功能缺陷。

### 后台任务与通知

- 配置 App 通过 `launchctl bootstrap gui/<uid> <plist>` 将 `local.taplaunch.helper` 注册到当前图形登录会话；用 `launchctl print` 读回确认；暂停/删除最后按钮时通过 `launchctl bootout` 清理。
- macOS Background Task Management 会在新的后台项注册时提示一次；之后如果服务文件/程序没有变化，不会重复提示。
- 本地不常驻 helper：正常情况下 `launchctl print` 显示 `state = not running`，只有 iCloud 文件夹变化时才会短暂启动。

### 签名与分发

当前 `scripts/app.sh` 使用 `codesign --force --sign -` 做 ad-hoc 签名并 `--verify --deep --strict` 校验；`scripts/dmg.sh` 校验 App 签名、创建 `UDZO` 格式 DMG 并用 `hdiutil verify` 检查校验和。ad-hoc 签名不是 Developer ID，也未经 Apple 公证，因此从网络下载后首次打开需要用户在系统设置里手动放行。正式公开发布时的下一步是使用 Developer ID 签名 + notarization。

## 11. 已验证行为与测试

- **引擎冒烟测试**（`tests/AppSmoke.swift`）：独立/组合快捷指令路径、安装、修复、跳过、暂停、恢复、卸载、共享 helper 保持不变、旧版 toggle 配置迁移。测试使用临时 home 和独立的 launchd label，不接触真实按钮。
- **清理匹配测试**（`tests/Cleanup.swift`）：孤立指令、重复后缀、共享导出、无关名称过滤。
- **协议与并发测试**（`tests/check.sh`）：动作计划、配置拒绝、非法动作 ID、并发防重、旧版 plist 格式。
- **真实 launchd 验证**（开发期，临时目录）：`WatchPaths` 在注册时可能触发但被 `.stamp` 跳过；有效写入对应一次事件；同一按钮并发调用只接受一次。当前共享 helper 的整文件夹监听也通过临时 home 与真实 launchd 验证：修改触发文件可唤醒 helper 并写入按钮日志。
- **快捷指令**：已实际签名并通过系统导入/运行测试；iPhone 端仍需用户手动点一次“添加快捷指令”。

## 12. 本地化

- 软件界面默认**英文**，可在侧栏底部的语言选择器（`English | 简体中文`）切换为**简体中文**，选择保存在 `UserDefaults` 的 `TapLaunchLanguage`，不需要修改系统语言。
- 文案集中在 `app/Localization.swift`：英文源字符串作为 key，中文表提供翻译；缺失 key 时回退到英文。
- 新生成的快捷指令名称跟随当前界面语言；已有快捷指令仍然有效，因为触发 ID 和 `TapLaunch · ` 前缀与语言无关。
- Helper 诊断信息跟随软件保存的语言偏好（默认英文）；构建脚本为英文。文档默认英文，位于 `docs/`，中文翻译位于 `docs/zh-CN/`，主 README 链接到 `README.zh-CN.md`。

## 13. 相关文档

- [DEVELOPMENT.md](DEVELOPMENT.md)：如何构建、测试、扩展和发布。
- [LANDSCAPE.md](LANDSCAPE.md)：方案对比与差异化。
- [WAKE_OPTIONS.md](WAKE_OPTIONS.md)：Mac 睡眠/关机场景下能做到什么、不能做到什么。
