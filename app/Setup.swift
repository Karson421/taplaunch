import SwiftUI

struct Setup: View {
    let selection: [String]
    let existing: [ButtonSpec]
    let finished: (ButtonSpec?) -> Void
    @State private var grouped = false
    @State private var name = ""
    @State private var working = false
    @State private var progress = ""
    @State private var files: [URL] = []
    @State private var failure = ""
    @State private var installed: [ButtonSpec] = []
    @State private var opened = Set<URL>()

    private var plan: [ButtonSpec] {
        ButtonSpec.opening(selection, grouped: grouped, groupName: name, existing: existing, appName: title)
    }
    private var complete: Bool { !files.isEmpty || !failure.isEmpty }

    private func present(_ file: URL) {
        if NSWorkspace.shared.open(file) { opened.insert(file) }
        else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }

    @MainActor private func create() {
        let batch = plan
        guard !working, !batch.isEmpty, batch.allSatisfy(\.valid) else { return }
        working = true
        Task {
            for (index, b) in batch.enumerated() {
                let export = b.shortcutName(appName: title)
                progress = Lf("Setting up %d of %d · %@", index + 1, batch.count, b.name)
                do {
                    try await Task.detached { try Engine().install(b) }.value
                    installed.append(b)
                    let file = try await Task.detached { try Engine().sign(b, shortcutName: export) }.value
                    files.append(file)
                } catch {
                    let hint = installed.contains(b)
                        ? L("Listener installed; retry generating the shortcut from this button.")
                        : L("Could not install the listener.")
                    failure = "\(b.name) · \(hint)\n\(error.localizedDescription)"
                    break
                }
            }
            working = false
            if let first = files.first { present(first) }
        }
    }

    var headerSymbol: String { working ? "wand.and.stars" : complete ? (failure.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill") : "sparkles" }
    var headerTint: Color { working ? Theme.accent : complete ? (failure.isEmpty ? Theme.success : Theme.warning) : Theme.accent }
    var headerTitle: String { working ? L("Setting Up") : complete ? L("Add to Shortcuts") : L("Create Shortcuts to Open Apps") }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            SheetHeader(symbol: headerSymbol, title: headerTitle,
                        subtitle: working ? L("Installing the listener and generating Apple-signed shortcuts. Please wait.") : complete ? L("Mac setup is complete. Confirm the final step in the system window.") : L("By default each app gets its own Open shortcut, or you can combine several apps into one."),
                        tint: headerTint)

            if working {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        ProgressView().controlSize(.regular)
                        Text(progress).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                        Spacer()
                    }
                    ProgressView().progressViewStyle(.linear).tint(Theme.accent)
                    Text(L("Creating trigger files, installing the background listener, and requesting Apple validation for the shortcuts."))
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
            } else if complete {
                if !failure.isEmpty {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.danger)
                        Text(failure).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(Theme.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.danger.opacity(0.2), lineWidth: 1))
                }
                if !files.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                        Text(files.count == 1 ? L("Generated 1 shortcut") : Lf("Generated %d shortcuts", files.count)).font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Text(L("Click Add Shortcut in the system window")).font(.system(size: 11.5)).foregroundStyle(.secondary)
                    }
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(Array(files.enumerated()), id: \.element) { index, file in
                                HStack(spacing: 12) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.11))
                                        Image(systemName: "iphone").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.accent)
                                    }
                                    .frame(width: 34, height: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(file.deletingPathExtension().lastPathComponent).font(.system(size: 12.5, weight: .semibold)).lineLimit(2)
                                        Text(Lf("Shortcut %d", index + 1)).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                    Button(opened.contains(file) ? L("Open Again") : L("Open to Import")) { present(file) }
                                        .buttonStyle(TintButtonStyle(tint: Theme.accent))
                                }
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.8))
                            }
                        }
                    }
                    .frame(maxHeight: 240)
                    if files.count > 1 {
                        Text(L("For each file, click Open to Import in the system window and add it to Shortcuts. Then click Done."))
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    Button(L("Done")) { finished(installed.last) }
                        .buttonStyle(GradientButtonStyle(height: 38))
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                if selection.count > 1 {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(L("Creation Mode")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.secondary)
                        Picker(L("Creation Mode"), selection: $grouped) {
                            Text(L("One per app")).tag(false)
                            Text(L("Combine into one")).tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        if grouped {
                            TextField(L("Group name (optional)"), text: $name)
                                .textFieldStyle(.plain)
                                .font(.system(size: 14, weight: .medium))
                                .padding(.horizontal, 12).frame(height: 38)
                                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
                        }
                    }
                    .padding(16)
                    .background(Theme.cardFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                }

                let batch = plan
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(selection, id: \.self) { id in
                            HStack(spacing: 12) {
                                AppIcon(id: id, size: 36)
                                Text(title(id)).font(.system(size: 13.5, weight: .semibold))
                                Spacer(minLength: 8)
                                if !grouped {
                                    if let item = batch.first(where: { $0.bundleIDs == [id] }) {
                                        Text(item.shortcutName(appName: title))
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(Theme.accent)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    } else {
                                        Label(L("Already has a button; will be skipped"), systemImage: "checkmark.circle").font(.system(size: 11.5)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.8))
                        }
                        if grouped, let item = batch.first {
                            HStack(spacing: 10) {
                                Image(systemName: "link").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.accent)
                                Text(L("Will generate")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                                Text(item.shortcutName(appName: title)).font(.system(size: 12.5, weight: .bold)).foregroundStyle(Theme.accent).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 10)
                            .background(Theme.accent.opacity(0.065), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent.opacity(0.15), lineWidth: 0.8))
                        }
                    }
                }
                .frame(maxHeight: min(260, CGFloat(selection.count) * 56 + (grouped ? 52 : 2)))

                if batch.isEmpty {
                    Label(L("The same Open action is already configured. View or enable the existing button on the left."), systemImage: "info.circle.fill")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                } else if !batch.allSatisfy(\.valid) {
                    Label(L("Group name must be at most 60 characters and cannot contain / or :"), systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.danger)
                } else {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "info.circle.fill").font(.system(size: 11)).foregroundStyle(Theme.accent).padding(.top, 1)
                        Text(Lf("After confirming, TapLaunch will install %d listener(s), name the buttons automatically, and generate %d shortcut(s). Apple validates copies through iCloud. For the first import, click Add Shortcut in the system window.", batch.count, batch.count))
                            .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 10) {
                    Spacer()
                    Button(L("Cancel")) { finished(nil) }
                        .buttonStyle(TintButtonStyle(tint: .secondary))
                        .keyboardShortcut(.cancelAction)
                    Button(L("Confirm and Configure")) { create() }
                        .buttonStyle(GradientButtonStyle(height: 38))
                        .keyboardShortcut(.defaultAction)
                        .disabled(batch.isEmpty || !batch.allSatisfy(\.valid))
                }
            }
        }
        .padding(26)
        .frame(width: 600)
        .background(Color(nsColor: .windowBackgroundColor))
        .interactiveDismissDisabled(working || complete)
    }
}
