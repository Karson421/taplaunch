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
                        info = Lf("Confirmed: “%@” has been removed from the Mac shortcut library.", item.name)
                        pending = nil
                    } else { info = Lf("“%@” is still in the shortcut library. Try locating it again or refresh later.", item.name) }
                }
                automatic = AXIsProcessTrusted()
                if let item = resume, automatic, (candidates.contains(item) || item == testItem) {
                    await locate(item)
                } else if jump, let item = candidates.first {
                    await locate(item)
                }
            } catch { loaded = false; items = []; info = Lf("Could not check the shortcut library. %@", error.localizedDescription) }
        }
    }

    func visit(_ item: LibraryItem) {
        busy = true
        Task {
            await locate(item)
            busy = false
        }
    }

    var titleText: String { request.names == nil ? L("Clean Up Leftover Shortcuts") : L("Mac Button Deleted") }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetHeader(symbol: "sparkles", title: titleText,
                        subtitle: L("Find possible leftover shortcuts by export name. Renamed shortcuts may not appear; deletion syncs to other devices on the same iCloud account, so check carefully before continuing."),
                        tint: Theme.accent)

            if loaded && items.isEmpty {
                HStack(spacing: 12) {
                    ZStack {
                        Circle().fill(Theme.success.opacity(0.13)).frame(width: 40, height: 40)
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.success)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("No matching leftover shortcuts found")).font(.system(size: 13.5, weight: .semibold))
                        Text(request.names == nil ? L("The shortcut library is clean; there are no TapLaunch shortcuts to clean up.") : L("The matching shortcut is no longer in the Mac shortcut library."))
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
                            Button(L("Copy Name")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(item.name, forType: .string)
                            }
                            .buttonStyle(TintButtonStyle(tint: .secondary))
                            Button { visit(item) } label: {
                                Label(L("Locate and Delete…"), systemImage: "scope")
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
                                Text(L("Auto-locate needs Accessibility permission")).font(.system(size: 12.5, weight: .semibold))
                                Text(L("After granting permission, return to this window to continue automatically. You can also copy the name and delete it manually in the Shortcuts app."))
                                    .font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button(L("Request Accessibility Permission…")) { permission = true }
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
                    Text(automatic ? L("Accessibility granted") : L("Accessibility not granted"))
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(testOptions) { option in
                            Button(option.name) { testItem = option; testPrompt = true }
                        }
                    } label: {
                        Label(L("Test Auto-Locate…"), systemImage: "scope").font(.system(size: 12, weight: .semibold))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(L("Only opens the system delete confirmation; does not delete the shortcut"))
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
                Button(L("Refresh")) { scan() }
                    .buttonStyle(TintButtonStyle(tint: Theme.accent))
                Button(L("Done")) { dismiss() }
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
        .alert(L("Allow TapLaunch to operate the Shortcuts window?"), isPresented: $permission) {
            Button(L("Cancel"), role: .cancel) { resume = nil }
            Button(L("Open Permission Settings")) {
                let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                automatic = AXIsProcessTrustedWithOptions(options as CFDictionary)
                if !automatic, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }
        } message: { Text(L("Accessibility allows reading and controlling other apps' interfaces. Allow TapLaunch in System Settings → Privacy & Security → Accessibility, then return here to continue locating. You confirm the final deletion.")) }
        .alert(Lf("Test locating “%@”?", testItem?.name ?? ""), isPresented: $testPrompt) {
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Start Test")) { if let testItem { visit(testItem) } }
        } message: {
            Text(L("Only opens the system delete confirmation; the local button is not removed. Choose Cancel in Shortcuts."))
        }
    }
}
