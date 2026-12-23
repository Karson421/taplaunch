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

enum ButtonTask: Hashable {
    case install, pause, resume, delete, sign, test

    var confirmTitle: String {
        switch self {
        case .install: return L("Confirm Install Listener")
        case .pause: return L("Confirm Pause Listener")
        case .resume: return L("Confirm Resume Listener")
        case .delete: return L("Confirm Delete Button")
        case .sign: return L("Confirm Generate Shortcut")
        case .test: return L("Confirm Local Test")
        }
    }
}

struct Dashboard: View {
    let engine = Engine()
    @AppStorage(L10n.defaultsKey) private var languageRaw = AppLanguage.english.rawValue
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
    @State var confirm: ButtonTask?
    @State var cleanup: CleanupRequest?
    @State var logs = false
    @State var logText = ""

    var saved: ButtonSpec? { buttons.first { $0.id == draft.id } }
    var shortcutName: String { draft.shortcutName(appName: title) }
    var changed: Bool { saved != draft }
    var old: Bool { legacy && draft.id == chrome.id }

    var status: AppStatusInfo {
        if old { return AppStatusInfo(text: L("Legacy Listener"), tint: Theme.warning, symbol: "bolt.fill") }
        if saved == nil { return AppStatusInfo(text: L("Not Installed"), tint: .secondary, symbol: "circle.dashed") }
        if saved?.enabled == false { return AppStatusInfo(text: L("Paused"), tint: Theme.warning, symbol: "pause.fill") }
        if running { return AppStatusInfo(text: L("Listening"), tint: Theme.success, symbol: "checkmark.circle.fill") }
        return AppStatusInfo(text: L("Needs Repair"), tint: Theme.danger, symbol: "exclamationmark.triangle.fill")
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
        panel.prompt = join ? L("Add to Group") : L("Next")
        panel.message = join ? L("The selected apps will share the current button.") : L("Choose one or more apps. By default each app gets its own Open shortcut.")
        guard panel.runModal() == .OK else { return }
        var ids: [String] = []
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, appURL(id) != nil else { errorText = L("Could not locate the app by Bundle ID"); return }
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

    func perform(_ task: ButtonTask, follow: Bool = false) {
        let b = draft
        let exportName = shortcutName
        let removedNames = follow ? engine.exports(for: b).union([exportName]) : []
        busy = true
        message = ""
        Task {
            do {
                let result = try await Task.detached { [engine] () -> String in
                    switch task {
                    case .delete:
                        try engine.remove(b)
                        return L("Local listener removed. The iCloud trigger file was kept.")
                    case .sign: return try engine.sign(b, shortcutName: exportName).path
                    case .test:
                        let result = try engine.test(b)
                        if result.isEmpty { return L("No running app needed to quit.") }
                        return result.contains("quit-requested") ? L("Quit request sent. Check for a save dialog.") : L("Local action ran. Check the target app.")
                    case .resume:
                        try engine.install(b)
                        return L("Listener resumed. Existing shortcuts keep working.")
                    case .pause:
                        try engine.install(b)
                        return L("Listener paused. iPhone buttons will not trigger Mac actions for now.")
                    case .install:
                        try engine.install(b)
                        return b.enabled ? L("Mac listener installed. Next, click Generate Shortcut and add it on your iPhone.") : L("Listener paused. iPhone buttons will not trigger Mac actions for now.")
                    }
                }.value
                refresh()
                if task == .delete {
                    select(buttons.first ?? (legacy ? chrome : ButtonSpec()))
                    if follow { cleanup = CleanupRequest(names: removedNames) }
                }
                if task == .sign {
                    if !NSWorkspace.shared.open(URL(fileURLWithPath: result)) {
                        NSWorkspace.shared.selectFile(result, inFileViewerRootedAtPath: "")
                    }
                    message = Lf("Generated “%@”. Click Add Shortcut in the system window.", exportName)
                } else { message = result }
            } catch {
                if task == .pause || task == .resume { draft.enabled.toggle() }
                errorText = error.localizedDescription + (task == .sign ? "\n" + Lf("You can create it manually: Random Number → Save File, overwrite Shortcuts/TapLaunch/%@.txt.", b.id) : "")
            }
            busy = false
        }
    }

    func request(_ task: ButtonTask) {
        let dangerousMode = draft.mode != "open" && draft.enabled && [.install, .resume, .test].contains(task)
        if task == .sign || task == .delete || dangerousMode || (old && task == .install) {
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
            name + "\n" + ((try? String(contentsOf: engine.dir(draft).appendingPathComponent(name), encoding: .utf8))?.split(separator: "\n").suffix(40).joined(separator: "\n") ?? L("No records yet"))
        }.joined(separator: "\n\n")
        logs = true
    }

    var warning: String {
        switch confirm {
        case .sign:
            return Lf("Will generate “%@”.\n\nIf this button has already been added, changing apps or actions only requires saving; the existing shortcut keeps working. To update an old name, rename it in the Shortcuts app. Re-importing may create duplicates.\n\nApple validates the shortcut copy through iCloud.", shortcutName)
        case .delete:
            return Lf("Will remove “%@”'s local configuration, listener, exported shortcut, and logs. The iCloud trigger file is kept. Choosing Delete and Open Shortcuts will find matches; final deletion must be confirmed in the system window.", draft.name)
        case .install, .pause, .resume, .test, .none:
            let legacyNote = (old && confirm == .install) ? L("The session-only Chrome test listener will be replaced by a listener that loads at login.\n") : ""
            let quitNote = draft.mode == "open" ? "" : L("This action may quit apps. Unsaved documents may leave a save prompt open, and iCloud delays may run the action later. Processes are never force-killed.") + (draft.bundleIDs.contains("com.meta.endo") ? "\n" + L("Quitting Muse will take its agent offline.") : "")
            return legacyNote + quitNote
        }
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
                        Text(L("Tap, and your Mac responds")).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 46)
                .padding(.horizontal, 18)

                Button { choose() } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus.circle.fill").font(.system(size: 14, weight: .semibold))
                        Text(L("Choose Apps")).font(.system(size: 13.5, weight: .semibold))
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
                    Text(L("My Buttons")).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary)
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
            SidebarUtility(symbol: "trash", title: L("Clean Up Leftover Shortcuts"), tint: .secondary) {
                cleanup = CleanupRequest(names: nil)
            }
            HStack(spacing: 9) {
                Image(systemName: cloud ? "icloud.fill" : "icloud.slash.fill")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(cloud ? Theme.accent : Theme.warning)
                    .frame(width: 20)
                Text(cloud ? L("iCloud folder ready") : L("iCloud folder not found"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(cloud ? Color.secondary : Theme.warning)
                Spacer()
                Circle().fill(cloud ? Theme.success : Theme.warning).frame(width: 6, height: 6)
            }
            .padding(.horizontal, 10)
            .frame(height: 32)

            SidebarUtility(symbol: "folder", title: L("Reveal Trigger Files in Finder"), tint: .secondary, disabled: !engine.exists(engine.folder)) {
                let file = engine.trigger(draft)
                NSWorkspace.shared.activateFileViewerSelecting([engine.exists(file) ? file : engine.folder])
            }
            Picker(L("Language"), selection: $languageRaw) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.nativeName).tag(language.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            HStack {
                Text("v\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                Spacer()
                Text(L("On demand · Zero resident"))
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 12)
            .padding(.top, 6)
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
                Text(L("Turn your iPhone into a Mac remote"))
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text(L("Tap once on your phone to open, quit, or restart Mac apps.\nEach app gets its own generated shortcut, or combine several apps into one."))
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { choose() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus")
                    Text(L("Choose Apps to Get Started"))
                }
            }
            .buttonStyle(GradientButtonStyle(height: 44))
            .controlSize(.large)

            HStack(spacing: 10) {
                Chip(symbol: "app.badge.checkmark", text: L("One shortcut per app"))
                Chip(symbol: "icloud.fill", text: L("Syncs through iCloud"))
                Chip(symbol: "bolt.fill", text: L("Runs on demand after closing"))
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
                Text(saved == nil && !old ? L("New Button") : L("Button Settings"))
                    .font(.system(size: 25, weight: .bold, design: .rounded))
                Text(old ? L("Legacy session-only listener. You can install it as a button that loads at login.") : saved == nil ? L("After confirming, TapLaunch installs the listener and generates the matching shortcut.") : L("Adjust the name, action, or target apps. After saving, existing shortcuts keep working."))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 10)
            StatusPill(text: status.text, tint: status.tint, symbol: status.symbol)
            if saved != nil {
                Button {
                    draft.enabled.toggle()
                    request(draft.enabled ? .resume : .pause)
                } label: {
                    Label(draft.enabled ? L("Pause Listener") : L("Resume Listener"), systemImage: draft.enabled ? "pause.fill" : "play.fill")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(TintButtonStyle(tint: draft.enabled ? .secondary : Theme.accent))
                .disabled(changed)
                .help(L("Only controls whether the Mac responds to this shortcut. It does not launch or quit apps."))
            }
            IconButton(symbol: "arrow.clockwise", help: L("Check Status")) {
                refresh()
                message = L("Checked the iCloud folder, service registration, and trigger file.")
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
                    Text(L("Button Name")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(draft.name.count) / 60").font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundStyle(.tertiary)
                }
                TextField(L("For example, Start Work"), text: $draft.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15, weight: .medium))
                    .padding(.horizontal, 13)
                    .frame(height: 42)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))

                Divider().opacity(0.55)

                Text(L("Action")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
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
                    Text(L("Target Apps")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                    Text("\(draft.bundleIDs.count)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Theme.accent)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.accent.opacity(0.11), in: Capsule())
                    Spacer()
                    if draft.bundleIDs.count > 1 {
                        Button(L("Create Separate Open Shortcuts")) { setup = Selection(apps: draft.bundleIDs) }
                            .buttonStyle(TintButtonStyle(tint: Theme.accent))
                            .help(L("Keep the current group and create a separate Open shortcut for each app."))
                    }
                    Button { choose(join: true) } label: {
                        Label(L("Add to Group"), systemImage: "plus").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(TintButtonStyle(tint: Theme.accent))
                    .help(L("Add more apps to this button. They will share one shortcut."))
                }

                if draft.bundleIDs.isEmpty {
                    Button { choose(join: true) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus.circle.fill").font(.system(size: 24))
                            Text(L("No target apps yet")).font(.system(size: 13, weight: .semibold))
                            Text(L("Click to choose Mac apps to control")).font(.system(size: 11.5)).foregroundStyle(.secondary)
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
                        Text(L("Shortcut Export Name")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                        Text(draft.bundleIDs.isEmpty ? L("Named automatically after choosing an app") : shortcutName)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(draft.bundleIDs.isEmpty ? Color.secondary : Theme.accent)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button {
                        copy(shortcutName, done: L("Name copied. You can use it to rename an existing shortcut in the Shortcuts app."))
                    } label: {
                        Label(L("Copy Name"), systemImage: "doc.on.doc")
                    }
                    .buttonStyle(TintButtonStyle(tint: Theme.accent))
                    .disabled(draft.bundleIDs.isEmpty)
                }

                Text(draft.bundleIDs.count > 1 ? L("These apps share one button and one trigger file. To control them separately, click Create Separate Open Shortcuts.") : L("Each button maps to one shortcut and one trigger file. After saving changes, existing shortcuts keep working. To update an old name, copy it into the Shortcuts app."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Chip(symbol: "doc.fill", text: draft.id + ".txt", tint: .secondary)
                    Chip(symbol: "sparkles", text: L("Source · Action · App"), tint: .secondary)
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
        let label = Label(changed ? (saved == nil ? L("Install Listener") : L("Save Changes")) : L("Repair Listener"), systemImage: changed ? "arrow.down.circle.fill" : "wrench.and.screwdriver.fill")
        if changed {
            Button { request(.install) } label: { label }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.large)
                .disabled(!draft.valid)
        } else {
            Button { request(.install) } label: { label }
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
                    Button { request(.delete) } label: {
                        Label(L("Delete Button"), systemImage: "trash")
                    }
                    .buttonStyle(TintButtonStyle(tint: Theme.danger))
                    .disabled(changed)
                    .help(L("Save changes before deleting the button"))
                    Button { openLogs() } label: {
                        Label(L("Logs"), systemImage: "doc.text.magnifyingglass")
                    }
                    .buttonStyle(TintButtonStyle(tint: .secondary))
                }
                Spacer(minLength: 8)
                if busy { ProgressView().controlSize(.small).padding(.trailing, 2) }
                Button { request(.test) } label: {
                    Label(L("Local Test"), systemImage: "play.fill")
                }
                .buttonStyle(TintButtonStyle(tint: Theme.accent))
                .controlSize(.large)
                .disabled(!draft.valid)
                .help(L("Run the action once on this Mac immediately, without iCloud."))

                installButton

                Button { request(.sign) } label: {
                    Label(L("Generate Shortcut"), systemImage: "wand.and.stars")
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.large)
                .disabled(changed || !draft.enabled)
                .help(changed ? L("Save changes first") : L("Generate an iPhone shortcut signed by Apple"))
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
        .id(languageRaw)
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
        .alert(L("Operation Failed"), isPresented: Binding(get: { !errorText.isEmpty }, set: { if !$0 { errorText = "" } })) {
            Button(L("OK")) {}
        } message: { Text(errorText) }
        .alert(confirm?.confirmTitle ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button(L("Cancel"), role: .cancel) { if confirm == .resume { draft.enabled = false } }
            if confirm == .delete {
                Button(L("Delete and Open Shortcuts"), role: .destructive) { perform(.delete, follow: true) }
                Button(L("Delete Local Button Only"), role: .destructive) { perform(.delete) }
            } else if let task = confirm { Button(L("Continue")) { perform(task) } }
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
                    Text(button.name.isEmpty ? L("Untitled Button") : button.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(Lf("%@ · %@", button.operation, appCountText(button.bundleIDs.count)))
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
                        .help(L("Listener paused"))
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
                    Text(draft.name.isEmpty ? L("New Button") : draft.name)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    HStack(spacing: 6) {
                        Image(systemName: option.symbol).font(.system(size: 10.5, weight: .semibold))
                        Text(Lf("%@ · %@ · 1 shortcut", option.name, appCountText(count)))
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
            .help(L("Remove from this button"))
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
                SheetHeader(symbol: "doc.text.magnifyingglass", title: L("Run Logs"), subtitle: L("Last 40 records per button · Times are UTC"))
                Spacer(minLength: 12)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logText, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                } label: {
                    Label(copied ? L("Copied") : L("Copy Logs"), systemImage: copied ? "checkmark" : "doc.on.doc")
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
                Button(L("Done")) { close() }
                    .buttonStyle(GradientButtonStyle(height: 36))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 620, height: 470)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
