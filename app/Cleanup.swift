import SwiftUI
import ApplicationServices

struct CleanupRequest: Identifiable {
    let id = UUID()
    var names: Set<String>?
}

struct Cleanup: View {
    let request: CleanupRequest
    @Environment(\.dismiss) private var dismiss
    @State private var items: [LibraryItem] = []
    @State private var busy = false
    @State private var info = ""
    @State private var loaded = false
    @State private var automatic = AXIsProcessTrusted()
    @State private var pending: LibraryItem?
    @State private var permission = false
    @State private var testOptions: [LibraryItem] = []
    @State private var testItem: LibraryItem?
    @State private var testPrompt = false
    @State private var resume: LibraryItem?

    @MainActor func locate(_ item: LibraryItem) async {
        automatic = AXIsProcessTrusted()
        guard automatic else {
            resume = item
            permission = true
            return
        }
        resume = nil
        pending = item
        do { info = try await ShortcutMenu.request(item) }
        catch {
            pending = nil
            info = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @MainActor func scan() {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let names = request.names
                let (all, buttons) = try await Task.detached {
                    let engine = Engine()
                    let all = try engine.library()
                    return (all, try engine.list())
                }.value
                let exported = buttons.reduce(into: Set<String>()) { $0.formUnion(Engine().exports(for: $1)) }
                testOptions = all.filter { exported.contains($0.name) }
                let currentNames = Set(buttons.map { $0.shortcutName(appName: title) })
                let candidates = Engine().candidates(all, buttons: buttons, removed: names).filter { !$0.matches(currentNames) }
                let jump = !loaded && names != nil && candidates.count == 1 && pending == nil
                items = candidates
                loaded = true
                if let item = pending {
                    if !all.contains(where: { $0.id == item.id }) {
                        info = "已确认「\(item.name)」已从 Mac 快捷指令库移除。"
                        pending = nil
                    } else { info = "「\(item.name)」仍在快捷指令库中。可再次前往或稍后刷新。" }
                }
                automatic = AXIsProcessTrusted()
                if let item = resume, automatic, (candidates.contains(item) || item == testItem) {
                    await locate(item)
                } else if jump, let item = candidates.first {
                    await locate(item)
                }
            } catch { loaded = false; items = []; info = "无法核对快捷指令库。\(error.localizedDescription)" }
        }
    }

    func visit(_ item: LibraryItem) {
        busy = true
        Task {
            await locate(item)
            busy = false
        }
    }

    var titleText: String { request.names == nil ? "清理残留快捷指令" : "已删除 Mac 按钮" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(symbol: "sparkles", title: titleText,
                        subtitle: "按导出名称查找可能的残留项。改过名的指令可能不会显示；删除会同步到同一 iCloud 账户的其他设备，请核对后再继续。",
                        tint: Theme.accent)

            if loaded && items.isEmpty {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(Theme.success.opacity(0.13)).frame(width: 40, height: 40)
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.success)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("未发现匹配的残留指令").font(.system(size: 13.5, weight: .semibold))
                        Text(request.names == nil ? "快捷指令库很干净，没有需要清理的 TapLaunch 指令。" : "对应的快捷指令已不在 Mac 快捷指令库中。")
                            .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(Theme.success.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.success.opacity(0.18), lineWidth: 0.8))
            }

            if !items.isEmpty {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.danger.opacity(0.10))
                                Image(systemName: "trash").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.danger)
                            }
                            .frame(width: 34, height: 34)
                            Text(item.name)
                                .font(.system(size: 13, weight: .semibold))
                                .textSelection(.enabled)
                                .lineLimit(2)
                            Spacer(minLength: 8)
                            Button("复制名称") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.name, forType: .string)
                            }
                            .buttonStyle(TintButtonStyle(tint: .secondary))
                            Button { visit(item) } label: {
                                Label("定位并删除…", systemImage: "scope")
                            }
                            .buttonStyle(GradientButtonStyle(colors: [Theme.danger, Color(red: 0.96, green: 0.42, blue: 0.34)], height: 34))
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.8))
                    }
                }
                .frame(maxHeight: 260)
                if !automatic {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top, spacing: 9) {
                            Image(systemName: "accessibility").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.warning).padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("自动定位需要辅助功能权限").font(.system(size: 12.5, weight: .semibold))
                                Text("授权后回到此窗口会自动继续。也可以复制名称，在快捷指令 App 中手动删除。")
                                    .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button("请求辅助功能权限…") { permission = true }
                            .buttonStyle(TintButtonStyle(tint: Theme.warning))
                    }
                    .padding(13)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.warning.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.warning.opacity(0.2), lineWidth: 0.8))
                }
            }

            if request.names == nil, !testOptions.isEmpty {
                Divider().opacity(0.55)
                HStack(spacing: 8) {
                    Image(systemName: automatic ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .foregroundStyle(automatic ? Theme.success : Theme.warning)
                    Text(automatic ? "辅助功能已授权" : "辅助功能未授权")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(testOptions) { option in
                            Button(option.name) { testItem = option; testPrompt = true }
                        }
                    } label: {
                        Label("测试自动定位…", systemImage: "scope").font(.system(size: 12, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("只打开系统删除确认框，不实际删除快捷指令")
                }
            }

            if !info.isEmpty {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "info.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.accent).padding(.top, 1)
                    Text(info).font(.system(size: 12.5, weight: .medium)).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Theme.accent.opacity(0.075), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.15), lineWidth: 0.8))
            }

            Divider().opacity(0.55)
            HStack(spacing: 10) {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("刷新") { scan() }
                    .buttonStyle(TintButtonStyle(tint: Theme.accent))
                Button("完成") { dismiss() }
                    .buttonStyle(GradientButtonStyle(height: 36))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620)
        .background(Color(nsColor: .windowBackgroundColor))
        .disabled(busy)
        .onAppear { scan() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in scan() }
        .alert("允许 TapLaunch 操作快捷指令窗口？", isPresented: $permission) {
            Button("取消", role: .cancel) { resume = nil }
            Button("前往授权") {
                let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                automatic = AXIsProcessTrustedWithOptions(options as CFDictionary)
                if !automatic, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }
        } message: { Text("辅助功能允许读取和控制其他应用界面。在「系统设置 → 隐私与安全性 → 辅助功能」中允许 TapLaunch，回到这里自动继续定位。最后一次删除由你确认。") }
        .alert("测试定位「\(testItem?.name ?? "")」？", isPresented: $testPrompt) {
            Button("取消", role: .cancel) {}
            Button("开始测试") { if let testItem { visit(testItem) } }
        } message: {
            Text("只打开系统删除确认框，不移除本机按钮。请在快捷指令中选择「取消」。")
        }
    }
}
