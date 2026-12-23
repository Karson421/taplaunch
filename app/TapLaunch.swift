import SwiftUI
import UniformTypeIdentifiers

let chrome = ButtonSpec(id: "taplaunch-test", name: "TapLaunch Test", bundleIDs: ["com.google.Chrome"])

class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }
}

@main struct TapLaunch: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window("TapLaunch", id: "main") {
            Dashboard()
                .frame(minWidth: 980, minHeight: 700)
                .tint(Theme.accent)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1060, height: 790)
        .windowResizability(.contentMinSize)
    }
}

struct AppStatusInfo {
    let text: String
    let tint: Color
    let symbol: String
}

struct Dashboard: View {
    let engine = Engine()
    @State var buttons: [ButtonSpec] = []
    @State var draft = ButtonSpec()
    struct Selection: Identifiable { let id = UUID(); let apps: [String] }
    @State var setup: Selection?
    @State var busy = false
    @State var running = false
    @State var legacy = false
    @State var cloud = false
    @State var message = ""
    @State var errorText = ""
    @State var confirm = ""
    @State var cleanup: CleanupRequest?
    @State var logs = false
    @State var logText = ""

    var saved: ButtonSpec? { buttons.first { $0.id == draft.id } }
    var shortcutName: String { draft.shortcutName(appName: title) }
    var changed: Bool { saved != draft }
    var old: Bool { legacy && draft.id == chrome.id }

    var status: AppStatusInfo {
        if old { return AppStatusInfo(text: "临时监听中", tint: Theme.warning, symbol: "bolt.fill") }
        if saved == nil { return AppStatusInfo(text: "尚未安装", tint: .secondary, symbol: "circle.dashed") }
        if saved?.enabled == false { return AppStatusInfo(text: "已暂停", tint: Theme.warning, symbol: "pause.fill") }
        if running { return AppStatusInfo(text: "监听中", tint: Theme.success, symbol: "checkmark.circle.fill") }
        return AppStatusInfo(text: "需修复", tint: Theme.danger, symbol: "exclamationmark.triangle.fill")
    }

    var listedButtons: [ButtonSpec] {
        var items = buttons
        if legacy && !items.contains(where: { $0.id == chrome.id }) { items.append(chrome) }
        if saved == nil && !old && !draft.bundleIDs.isEmpty && !items.contains(where: { $0.id == draft.id }) { items.append(draft) }
        return items
    }

    func refresh() {
        do {
            buttons = try engine.list()
            legacy = engine.active(engine.legacy)
            cloud = engine.exists(engine.cloud)
            running = engine.helperActive() && engine.exists(engine.trigger(draft))
        } catch { errorText = error.localizedDescription }
    }

    func select(_ b: ButtonSpec) {
        draft = b
        message = ""
        refresh()
    }

    func choose(join: Bool = false) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.prompt = join ? "加入组合" : "下一步"
        panel.message = join ? "所选应用将共用当前按钮。" : "选择一个或多个应用，默认每个应用创建一条打开指令。"
        guard panel.runModal() == .OK else { return }
        var ids: [String] = []
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, appURL(id) != nil else { errorText = "无法通过 Bundle ID 找到应用"; return }
            if !ids.contains(id) { ids.append(id) }
        }
        if !join {
            if !ids.isEmpty { setup = Selection(apps: ids) }
            return
        }
        for id in ids {
            if !draft.bundleIDs.contains(id) { draft.bundleIDs.append(id) }
            if draft.name.isEmpty { draft.name = title(id) }
        }
    }

    func perform(_ task: String, follow: Bool = false) {
        let b = draft
        let exportName = shortcutName
        let removedNames = follow ? engine.exports(for: b).union([exportName]) : []
        busy = true
        message = ""
        Task {
            do {
                let result = try await Task.detached { [engine] () -> String in
                    switch task {
                    case "删除":
                        try engine.remove(b)
                        return "已移除本机监听。iCloud 触发文件已保留。"
                    case "签名": return try engine.sign(b, shortcutName: exportName).path
                    case "测试":
                        let result = try engine.test(b)
                        if result.isEmpty { return "没有需要退出的应用" }
                        return result.contains("quit-requested") ? "已发送退出请求，请检查保存对话框。" : "已执行本机动作，请检查目标应用。"
                    default:
                        try engine.install(b)
                        if task == "恢复监听" { return "已恢复监听。已有快捷指令可以继续使用。" }
                        return b.enabled ? "Mac 监听已安装。首次使用请再点「生成快捷指令」并添加。" : "已暂停监听。手机按钮暂时不会触发 Mac 动作。"
                    }
                }.value
                refresh()
                if task == "删除" {
                    select(buttons.first ?? (legacy ? chrome : ButtonSpec()))
                    if follow { cleanup = CleanupRequest(names: removedNames) }
                }
                if task == "签名" {
                    if !NSWorkspace.shared.open(URL(fileURLWithPath: result)) {
                        NSWorkspace.shared.selectFile(result, inFileViewerRootedAtPath: "")
                    }
                    message = "已生成「\(exportName)」。请在系统窗口点「添加快捷指令」。"
                } else { message = result }
            } catch {
                if task == "暂停监听" || task == "恢复监听" { draft.enabled.toggle() }
                errorText = error.localizedDescription + (task == "签名" ? "\n可手动创建「随机数 → 保存文件」，覆盖写入 Shortcuts/TapLaunch/\(b.id).txt。" : "")
            }
            busy = false
        }
    }

    func request(_ task: String) {
        if task == "签名" || task == "删除" || (draft.mode != "open" && draft.enabled) || (old && task == "安装") {
            confirm = task
        } else { perform(task) }
    }

    func copy(_ value: String, done: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        message = done
    }

    func openLogs() {
        logText = ["events.log", "errors.log"].map { name in
            name + "\n" + ((try? String(contentsOf: engine.dir(draft).appendingPathComponent(name), encoding: .utf8))?.split(separator: "\n").suffix(40).joined(separator: "\n") ?? "暂无记录")
        }.joined(separator: "\n\n")
        logs = true
    }

    var warning: String {
        if confirm == "签名" { return "将生成「\(shortcutName)」。\n\n如果已添加过这个按钮，修改应用或动作后只需保存，旧指令继续有效。要更新旧名称，请在快捷指令 App 里重命名。重复导入可能产生副本。\n\nApple 会通过 iCloud 校验快捷指令副本。" }
        if confirm == "删除" { return "将移除「\(draft.name)」的本机配置、监听、导出副本和日志。iCloud 触发文件保留。选择「删除并前往快捷指令」会查找匹配项，最终删除需在系统中确认。" }
        return (old && confirm == "安装" ? "将用登录后自动加载的服务替换本次会话的 Chrome 测试监听。\n" : "") +
            (draft.mode == "open" ? "" : "此动作可能退出应用。未保存的文档可能停在保存提示，iCloud 延迟可能导致稍后执行。不会强制结束进程。" + (draft.bundleIDs.contains("com.meta.endo") ? "\n退出 Muse 会让它的 agent 离线。" : ""))
    }

    // MARK: Sidebar

    var sidebar: some View {
        ZStack {
            VisualEffect(material: .sidebar)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 11) {
                    BrandMark(size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("TapLaunch").font(.system(size: 20, weight: .heavy, design: .rounded))
                        Text("轻点，即达 Mac").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 46)
                .padding(.horizontal, 18)

                Button { choose() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 14, weight: .semibold))
                        Text("选择应用").font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).opacity(0.65)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 42)
                    .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 0.8))
                    .shadow(color: Theme.accent.opacity(0.32), radius: 10, x: 0, y: 5)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 22)

                HStack {
                    Text("我的按钮").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(listedButtons.count)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                }
                .padding(.horizontal, 20)
                .padding(.top, 22)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(listedButtons) { b in
                            SidebarRow(button: b, selected: draft.id == b.id) { select(b) }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)

                Spacer(minLength: 10)
                sidebarFooter
            }
        }
        .frame(width: 246)
    }

    var sidebarFooter: some View {
        VStack(alignment: .leading, spacing: 2) {
            Divider().opacity(0.5).padding(.horizontal, 16).padding(.bottom, 6)
            SidebarUtility(symbol: "trash", title: "清理残留快捷指令", tint: .secondary) {
                cleanup = CleanupRequest(names: nil)
            }
            HStack(spacing: 9) {
                Image(systemName: cloud ? "icloud.fill" : "icloud.slash.fill")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(cloud ? Theme.accent : Theme.warning)
                    .frame(width: 20)
                Text(cloud ? "iCloud 目录已就绪" : "未找到 iCloud 目录")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(cloud ? Color.secondary : Theme.warning)
                Spacer()
                Circle().fill(cloud ? Theme.success : Theme.warning).frame(width: 6, height: 6)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)

            SidebarUtility(symbol: "folder", title: "在访达中查看触发文件", tint: .secondary, disabled: !engine.exists(engine.folder)) {
                let file = engine.trigger(draft)
                NSWorkspace.shared.activateFileViewerSelecting([engine.exists(file) ? file : engine.folder])
            }
            HStack {
                Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                Spacer()
                Text("按需唤醒 · 不驻留")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
        .padding(.bottom, 12)
    }

    // MARK: Empty state

    var emptyState: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle().fill(Theme.accent.opacity(0.10)).frame(width: 186, height: 186)
                Circle().fill(Theme.violet.opacity(0.10)).frame(width: 132, height: 132)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Theme.heroGradient)
                    .frame(width: 88, height: 88)
                    .shadow(color: Theme.accent.opacity(0.35), radius: 18, x: 0, y: 10)
                    .overlay(
                        Image(systemName: "iphone.and.arrow.forward")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(.white)
                    )
            }
            VStack(spacing: 8) {
                Text("把 iPhone 变成 Mac 的遥控器")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text("在手机上轻点一下，就能打开、退出或重启 Mac 应用。\n每个应用自动生成一条快捷指令，也可以把多个应用组合在一起。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { choose() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                    Text("选择应用开始配置")
                }
            }
            .buttonStyle(GradientButtonStyle(height: 44))
            .controlSize(.large)

            HStack(spacing: 10) {
                Chip(symbol: "app.badge.checkmark", text: "每个应用一条指令")
                Chip(symbol: "icloud.fill", text: "通过 iCloud 同步")
                Chip(symbol: "bolt.fill", text: "关窗后按需运行")
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Editor

    var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(saved == nil && !old ? "新建按钮" : "按钮设置")
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text(old ? "旧版临时监听，可安装为登录后自动加载的按钮。" : saved == nil ? "确认后会安装监听并生成对应的快捷指令。" : "调整名称、动作或目标应用，保存后原有快捷指令继续有效。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 10)
            StatusPill(text: status.text, tint: status.tint, symbol: status.symbol)
            if saved != nil {
                Button {
                    draft.enabled.toggle()
                    request(draft.enabled ? "恢复监听" : "暂停监听")
                } label: {
                    Label(draft.enabled ? "暂停监听" : "恢复监听", systemImage: draft.enabled ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(TintButtonStyle(tint: draft.enabled ? .secondary : Theme.accent))
                .disabled(changed)
                .help("只控制 Mac 是否响应这个快捷指令，不会启动或退出应用。")
            }
            IconButton(symbol: "arrow.clockwise", help: "检查状态") {
                refresh()
                message = "已检查 iCloud 目录、服务注册和触发文件。"
            }
        }
    }

    var hero: some View {
        HeroCard(draft: draft)
    }

    var basicsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Text("本机名称").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(draft.name.count) / 60").font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundStyle(.tertiary)
                }
                TextField("例如，开始工作", text: $draft.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .padding(.horizontal, 13)
                    .frame(height: 42)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))

                Divider().opacity(0.55)

                Text("执行动作").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach(modeOptions) { option in
                        ModeCard(option: option, selected: draft.mode == option.id) { draft.mode = option.id }
                    }
                }
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "info.circle.fill").font(.system(size: 11)).foregroundStyle(modeOption(draft.mode).tint)
                    Text(modeOption(draft.mode).blurb)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    var appsCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Text("目标应用").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                    Text("\(draft.bundleIDs.count)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.11), in: Capsule())
                    Spacer()
                    if draft.bundleIDs.count > 1 {
                        Button("另建独立打开指令") { setup = Selection(apps: draft.bundleIDs) }
                            .buttonStyle(TintButtonStyle(tint: Theme.accent))
                            .help("保留当前组合，并为每个应用各生成一条独立打开指令。")
                    }
                    Button { choose(join: true) } label: {
                        Label("加入组合", systemImage: "plus").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(TintButtonStyle(tint: Theme.accent))
                    .help("把更多应用加入当前按钮，它们将共用一条快捷指令。")
                }

                if draft.bundleIDs.isEmpty {
                    Button { choose(join: true) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 24))
                            Text("还没有目标应用").font(.system(size: 13, weight: .semibold))
                            Text("点击选择要控制的 Mac 应用").font(.system(size: 11.5)).foregroundStyle(.secondary)
                        }
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                        .background(Theme.accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [6, 5])))
                    }
                    .buttonStyle(.plain)
                } else {
                    VStack(spacing: 7) {
                        ForEach(draft.bundleIDs, id: \.self) { id in
                            TargetAppRow(id: id) { draft.bundleIDs.removeAll { $0 == id } }
                        }
                    }
                }
            }
        }
    }

    var shortcutCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    IconTile(symbol: "iphone", tint: Theme.accent, size: 38)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("快捷指令导出名称").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                        Text(draft.bundleIDs.isEmpty ? "选择应用后自动命名" : shortcutName)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(draft.bundleIDs.isEmpty ? Color.secondary : Theme.accent)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button {
                        copy(shortcutName, done: "名称已复制，可在快捷指令 App 中重命名已有指令。")
                    } label: {
                        Label("复制名称", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(TintButtonStyle(tint: Theme.accent))
                    .disabled(draft.bundleIDs.isEmpty)
                }

                Text(draft.bundleIDs.count > 1 ? "这些应用共用一个按钮和一个触发文件。想分开控制，点「另建独立打开指令」。" : "每个按钮对应一条快捷指令和一个触发文件。保存修改后，已有指令继续有效。需要更新旧名称时，可复制名称到快捷指令 App。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Chip(symbol: "doc.fill", text: draft.id + ".txt", tint: .secondary)
                    Chip(symbol: "sparkles", text: "来源 · 动作 · 应用", tint: .secondary)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    var editor: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    hero
                    basicsCard
                    appsCard
                    shortcutCard
                    if !message.isEmpty {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.success)
                            Text(message).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary.opacity(0.86)).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(Theme.success.opacity(0.09), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.success.opacity(0.18), lineWidth: 0.8))
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 38)
                .padding(.bottom, 24)
                .frame(maxWidth: 880)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.automatic)
            footer
        }
        .animation(.easeInOut(duration: 0.2), value: message)
    }

    @ViewBuilder var installButton: some View {
        let label = Label(changed ? (saved == nil ? "安装监听" : "保存修改") : "修复监听", systemImage: changed ? "arrow.down.circle.fill" : "wrench.and.screwdriver.fill")
        if changed {
            Button { request("安装") } label: { label }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.large)
                .disabled(!draft.valid)
        } else {
            Button { request("安装") } label: { label }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(!draft.valid || !draft.enabled)
        }
    }

    var footer: some View {
        VStack(spacing: 0) {
            Divider().opacity(0.55)
            HStack(spacing: 10) {
                if saved != nil {
                    Button { request("删除") } label: {
                        Label("删除按钮", systemImage: "trash")
                    }
                    .buttonStyle(TintButtonStyle(tint: Theme.danger))
                    .disabled(changed)
                    .help("先保存修改，再删除按钮")
                    Button { openLogs() } label: {
                        Label("日志", systemImage: "doc.text.magnifyingglass")
                    }
                    .buttonStyle(TintButtonStyle(tint: .secondary))
                }
                Spacer(minLength: 8)
                if busy { ProgressView().controlSize(.small).padding(.trailing, 2) }
                Button { request("测试") } label: {
                    Label("本机测试", systemImage: "play.fill")
                }
                .buttonStyle(TintButtonStyle(tint: Theme.accent))
                .controlSize(.large)
                .disabled(!draft.valid)
                .help("立即在当前 Mac 上执行一次，不经过 iCloud。")

                installButton

                Button { request("签名") } label: {
                    Label("生成快捷指令", systemImage: "wand.and.stars")
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.large)
                .disabled(changed || !draft.enabled)
                .help(changed ? "请先保存修改" : "生成带 Apple 签名的 iPhone 快捷指令")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 13)
        }
        .background(VisualEffect(material: .headerView, blending: .withinWindow))
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().opacity(0.7)
            ZStack {
                Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
                LinearGradient(colors: [Theme.accent.opacity(0.075), .clear, Theme.violet.opacity(0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                if draft.bundleIDs.isEmpty && saved == nil && !old {
                    emptyState
                } else {
                    editor
                }
            }
        }
        .disabled(busy)
        .onAppear {
            refresh()
            if let b = buttons.first { select(b) } else if legacy { select(chrome) }
        }
        .sheet(item: $setup) { selection in
            Setup(selection: selection.apps, existing: buttons) { item in
                setup = nil
                if let item { select(item) }
            }
            .tint(Theme.accent)
        }
        .alert("操作未完成", isPresented: Binding(get: { !errorText.isEmpty }, set: { if !$0 { errorText = "" } })) {
            Button("好") {}
        } message: { Text(errorText) }
        .alert("确认" + confirm, isPresented: Binding(get: { !confirm.isEmpty }, set: { if !$0 { confirm = "" } })) {
            Button("取消", role: .cancel) { if confirm == "恢复监听" { draft.enabled = false } }
            if confirm == "删除" {
                Button("删除并前往快捷指令", role: .destructive) { perform("删除", follow: true) }
                Button("仅删除本机按钮", role: .destructive) { perform("删除") }
            } else { Button("继续") { perform(confirm) } }
        } message: { Text(warning) }
        .sheet(item: $cleanup) { Cleanup(request: $0).tint(Theme.accent) }
        .sheet(isPresented: $logs) { LogsSheet(logText: logText) { logs = false } }
    }
}

// MARK: - Sidebar row

struct SidebarRow: View {
    let button: ButtonSpec
    let selected: Bool
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AppIcon(id: button.bundleIDs.first ?? "", size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(button.name.isEmpty ? "未命名按钮" : button.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text("\(button.operation) · \(button.bundleIDs.count) 个应用")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                if !button.enabled {
                    Image(systemName: "pause.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Theme.warning)
                        .frame(width: 18, height: 18)
                        .background(Theme.warning.opacity(0.14), in: Circle())
                        .help("已暂停监听")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.13) : (hover ? Color.primary.opacity(0.055) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? Theme.accent.opacity(0.20) : Color.clear, lineWidth: 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct SidebarUtility: View {
    var symbol: String
    var title: String
    var tint: Color
    var disabled: Bool = false
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.system(size: 12.5, weight: .medium)).frame(width: 20)
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(disabled ? Color.secondary.opacity(0.5) : (hover ? Color.primary : Color.secondary))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(hover && !disabled ? Color.primary.opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hover = $0 }
    }
}

// MARK: - Hero

struct HeroCard: View {
    let draft: ButtonSpec
    var body: some View {
        let option = modeOption(draft.mode)
        let count = draft.bundleIDs.count
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: option.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            GeometryReader { geo in
                ZStack {
                    Circle().fill(.white.opacity(0.10)).frame(width: 260, height: 260).position(x: geo.size.width - 70, y: -40)
                    Circle().stroke(.white.opacity(0.08), lineWidth: 34).frame(width: 230, height: 230).position(x: geo.size.width - 40, y: geo.size.height + 60)
                    Circle().fill(.white.opacity(0.06)).frame(width: 180, height: 180).position(x: 60, y: geo.size.height + 30)
                    LinearGradient(colors: [.white.opacity(0.16), .clear], startPoint: .top, endPoint: .center)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .allowsHitTesting(false)

            HStack(spacing: 16) {
                ZStack {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.16))
                    RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.28), lineWidth: 1)
                    if let id = draft.bundleIDs.first {
                        AppIcon(id: id, size: 50)
                    } else {
                        Image(systemName: "plus.app.fill").font(.system(size: 30, weight: .regular)).foregroundStyle(.white.opacity(0.9))
                    }
                }
                .frame(width: 72, height: 72)
                .overlay(alignment: .bottomTrailing) {
                    if count > 1 {
                        Text("+\(count - 1)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(option.tint)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.white, in: Capsule())
                            .offset(x: 5, y: 5)
                    }
                }
                .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)

                VStack(alignment: .leading, spacing: 6) {
                    Text(draft.name.isEmpty ? "新建按钮" : draft.name)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        Image(systemName: option.symbol).font(.system(size: 10.5, weight: .semibold))
                        Text("\(option.name) · \(count) 个应用 · 1 条快捷指令")
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.82))
                }
                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    FlowBadge(symbol: "iphone", caption: "iPhone")
                    Image(systemName: "arrow.right").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.72))
                    FlowBadge(symbol: "desktopcomputer", caption: "Mac")
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
        }
        .frame(minHeight: 116)
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 1))
        .shadow(color: (option.colors.first ?? Theme.accent).opacity(0.26), radius: 16, x: 0, y: 8)
        .animation(.easeInOut(duration: 0.28), value: draft.mode)
    }
}

struct FlowBadge: View {
    var symbol: String
    var caption: String
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.14))
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.20), lineWidth: 0.8)
                Image(systemName: symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(.white)
            }
            .frame(width: 44, height: 44)
            Text(caption).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white.opacity(0.72))
        }
    }
}

// MARK: - Form pieces

struct ModeCard: View {
    let option: ModeOption
    let selected: Bool
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill(selected ? option.tint : Color.primary.opacity(0.07)).frame(width: 30, height: 30)
                    Image(systemName: option.symbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(selected ? .white : .secondary)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(.primary)
                    Text(option.short).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 2)
                if selected {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(option.tint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? option.tint.opacity(0.10) : Color.primary.opacity(hover ? 0.065 : 0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? option.tint.opacity(0.62) : Color.primary.opacity(0.055), lineWidth: selected ? 1.4 : 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct TargetAppRow: View {
    let id: String
    var remove: () -> Void
    @State private var hover = false
    var body: some View {
        HStack(spacing: 11) {
            AppIcon(id: id, size: 36)
            VStack(alignment: .leading, spacing: 1.5) {
                Text(title(id)).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                Text(id).font(.system(size: 10.5, weight: .regular, design: .monospaced)).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer(minLength: 6)
            Button(action: remove) {
                Image(systemName: "minus.circle.fill")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(hover ? Theme.danger : Color.secondary.opacity(0.55))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help("从该按钮移除")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.8))
    }
}

// MARK: - Logs sheet

struct LogsSheet: View {
    let logText: String
    var close: () -> Void
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                SheetHeader(symbol: "doc.text.magnifyingglass", title: "运行日志", subtitle: "每个按钮最近的 40 条记录 · 时间为 UTC")
                Spacer(minLength: 12)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logText, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                } label: {
                    Label(copied ? "已复制" : "复制日志", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(TintButtonStyle(tint: Theme.accent))
            }
            ScrollView {
                Text(logText)
                    .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
            HStack {
                Spacer()
                Button("完成") { close() }
                    .buttonStyle(GradientButtonStyle(height: 36))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620, height: 470)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
