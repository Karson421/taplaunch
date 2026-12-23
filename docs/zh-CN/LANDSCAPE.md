# TapLaunch 在远程控制方案中的位置

**简体中文** · [English](../LANDSCAPE.md) · [中文介绍页](../../README.zh-CN.md)

> 调研时间：2026 年 12 月。产品和价格可能变化，下文用于说明设计取舍，不构成实时购买建议。

## 一句话定位

TapLaunch 处在“**按钮触发 Mac 预设动作**”这一层：iPhone 系统快捷指令 → 自己的 iCloud Drive → macOS `launchd WatchPaths` → 按需启动的本地 helper → 白名单 App 动作。它的组合特点是：

- **零常驻**：Mac 上没有 TapLaunch 的后台守护进程占用内存；
- **iPhone 不装 App**：使用系统快捷指令，可放主屏幕、锁定屏幕或 Action Button；
- **无服务器、无账号、无端口**：信号只走用户自己的 iCloud；
- **窄而专**：只做打开 / 退出 / 重启预先选择的 App（可组合），安全面小；
- **配置简单**：选择 App 后自动生成 Mac 端配置和签名快捷指令。

## 按控制深度分层

| 层级 | 能力 | 代表方案 | TapLaunch 的位置 |
| --- | --- | --- | --- |
| 1. 按钮触发预设动作 | 手机一点，Mac 打开/退出/重启 App，运行预设快捷指令或宏等 | TapLaunch、Hyperduck、Keyboard Maestro Remote Trigger、Alfred Remote | **在这一层** |
| 2. 系统与媒体控制 | 锁屏、睡眠、音量、亮度、媒体播放、演示翻页 | BetterTouchTool、Stream Deck Mobile、快捷指令 | 可扩展方向，但当前不做 |
| 3. 完整远程桌面 | 手机看到 Mac 屏幕，模拟鼠标键盘，传文件 | Screens/VNC、Jump Desktop、TeamViewer、AnyDesk、RustDesk | 不重叠；需要常驻被控端 |
| 4. 命令行与文件 | 手机 SSH / Tailscale 执行任意命令、访问共享文件夹 | iPhone 快捷指令 Run Script Over SSH、Termius、Tailscale | 不重叠；能力更大但安全责任更高 |
| 5. 内容传送 | 发链接、剪贴板、Handoff、AirDrop | Hyperduck、通用剪贴板、AirDrop | 不重叠 |
| 6. 电源唤醒 | 让睡眠/关机 Mac 可用 | Wake-on-LAN、always-on 家中设备、定时开关机、智能插座 | 不重叠；见 [WAKE_OPTIONS.md](WAKE_OPTIONS.md) |

## 按信号到达 Mac 的方式分类

| 方式 | 外网可用 | Mac 需要常驻 | 例子 | 代价 |
| --- | --- | --- | --- | --- |
| 同一局域网直连 | 否 | 是 | Alfred Remote、VNC、Wake-on-LAN | 离开家失效 |
| iCloud 中转 | 是 | Hyperduck 是；TapLaunch 否 | Hyperduck、TapLaunch | iCloud 同步延迟、需要 iCloud Drive |
| 厂商云中转 | 是 | 是 | TeamViewer、AnyDesk、Keyboard Maestro 远程触发 | 账号/订阅/信任厂商服务器 |
| VPN 组网 | 是 | 是 | Tailscale + SSH/VNC/文件共享 | 两端要配置，手机占 VPN 名额 |
| 端口转发/公网暴露 | 是 | 是 | 路由器转发 SSH/VNC | 安全风险高，不推荐 |

TapLaunch 选择 iCloud Drive 是一种取舍：换取零常驻、无服务器和外网可用，代价是受 iCloud 同步延迟和“优化存储”影响，而且不提供手机端回执。

## 最接近的方案

### Hyperduck（Sindre Sorhus）

- iPhone/iPad 通过 iCloud 把链接或命令发给 Mac，可在 Mac 上运行快捷指令；支持外网，付费。
- 差异：Hyperduck 需要两端安装 App，Mac 端保持运行；用户要自己在 Mac 和 iPhone 建快捷指令。TapLaunch 只做 App 动作，但配置向导和自动生成按钮更省事，并且 Mac 端无常驻进程。

### Keyboard Maestro Remote Trigger

- 任意设备访问特殊 URL 触发 Mac 上的宏；支持外网。
- 差异：需要购买 Keyboard Maestro 且 Mac 端常驻；经过厂商服务器中转；官方明确提醒 URL 知道者即可触发，无强认证。TapLaunch 只走同一 Apple 账户的 iCloud，白名单在本地。

### Alfred Remote / BetterTouch Tool Remote 等

- 通过同一 Wi-Fi 遥控 Mac，可启动 App 或执行动作；需要 iPhone App 和 Mac 端常驻。
- 差异：TapLaunch 不需要同一 Wi-Fi，也不需要 iPhone 装 App；但只支持有限的白名单 App 动作。

### SSH / Tailscale / 远程桌面

- 能力上限最高，能做任何事，但需要网络配置、安全加固和常驻的远程服务；远程桌面还要求 Mac 端运行时占用资源。
- TapLaunch 不试图替代它们：只解决“按一下让 Mac 打开/退出/重启某个 App”这一件事。

### 机制先例（DIY）

- 公开社区里有使用相同机制（快捷指令写入 iCloud 文件 + `launchd WatchPaths` + 脚本）从手机触发 Mac 动作的博客和示例。这证明了路线的可行性，也说明机制本身不是 TapLaunch 的独占卖点；TapLaunch 的价值在于完整的配置 App、自动生成/签名快捷指令、白名单安全模型、共享 helper、卸载与清理流程。

## 坦诚面对的限制

- 功能上限低于 Hyperduck、Keyboard Maestro、SSH：不能传任意输入、运行任意脚本或传文件。
- 没有手机端执行成功回执；iCloud 延迟也只能如实告知。
- 首次配置需要用户手动在“快捷指令”里点一次“添加快捷指令”（Apple 限制），并给 iCloud 文件夹勾选“保留下载”。
- 未公证的开发版 DMG 需要用户手动放行；安装目录和辅助功能授权在 ad-hoc 重建后需要重新处理。
- 不能唤醒睡眠/关机的 Mac。

## 未来可扩展方向（按契合度排序）

1. **系统动作按钮**：锁屏、睡眠、音量、亮度等仍是白名单预设动作，不需要扩大权限面。
2. **回执**：评估 helper 写回 iCloud 状态文件是否触发 TCC 或同步副作用，再决定是否提供手机端“已完成”反馈。
3. **分发完善**：Developer ID 签名 + notarization、通用架构构建、正式发布流程。
4. **更多 App 动作**：例如“启动并等待就绪”“打开指定文件或 URL”，仍保持本地白名单。
5. **界面双语/可访问性**：当前界面以中文为主。

不建议扩展到远程桌面或任意命令执行：那是成熟且拥挤的领域，也会破坏“零常驻 + 小安全面”的核心取舍。
