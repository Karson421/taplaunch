import SwiftUI
import AppKit

// MARK: - Palette

enum Theme {
    static let accent = Color(red: 0.345, green: 0.325, blue: 0.960)
    static let accentDeep = Color(red: 0.255, green: 0.220, blue: 0.800)
    static let violet = Color(red: 0.560, green: 0.360, blue: 0.965)
    static let mint = Color(red: 0.420, green: 0.940, blue: 0.850)
    static let success = Color(red: 0.125, green: 0.670, blue: 0.420)
    static let warning = Color(red: 0.940, green: 0.600, blue: 0.140)
    static let danger = Color(red: 0.900, green: 0.260, blue: 0.360)

    static let heroGradient = LinearGradient(
        colors: [Color(red: 0.300, green: 0.285, blue: 0.935), Color(red: 0.410, green: 0.290, blue: 0.950), Color(red: 0.595, green: 0.350, blue: 0.965)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let accentGradient = LinearGradient(
        colors: [accent, violet], startPoint: .leading, endPoint: .trailing
    )
    static let canvas = LinearGradient(
        colors: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .windowBackgroundColor)],
        startPoint: .top, endPoint: .bottom
    )
    static let cardFill = Color(nsColor: .controlBackgroundColor)
}

struct ModeOption: Identifiable {
    let id: String
    let name: String
    let short: String
    let blurb: String
    let symbol: String
    let tint: Color
    let colors: [Color]
}

var modeOptions: [ModeOption] {
    [
        ModeOption(id: "open", name: L("Open"), short: L("Launch or focus an app"),
                   blurb: L("Starts the app if it is not running; brings it to the front if it is. Never closes an app."),
                   symbol: "arrow.up.forward.app.fill", tint: Theme.accent,
                   colors: [Color(red: 0.310, green: 0.290, blue: 0.935), Color(red: 0.415, green: 0.290, blue: 0.950), Color(red: 0.600, green: 0.350, blue: 0.965)]),
        ModeOption(id: "close", name: L("Quit"), short: L("Ask apps to quit normally"),
                   blurb: L("Sends a normal quit request only to running target apps. Unsaved documents may leave a save prompt open; processes are never force-killed."),
                   symbol: "power", tint: Color(red: 0.910, green: 0.360, blue: 0.420),
                   colors: [Color(red: 0.760, green: 0.260, blue: 0.430), Color(red: 0.880, green: 0.340, blue: 0.400), Color(red: 0.950, green: 0.480, blue: 0.330)]),
        ModeOption(id: "restart", name: L("Restart"), short: L("Quit, then reopen"),
                   blurb: L("Requests a graceful quit, waits for the app to close, then reopens it. Waits at most 20 seconds and never force-kills."),
                   symbol: "arrow.clockwise", tint: Color(red: 0.090, green: 0.560, blue: 0.850),
                   colors: [Color(red: 0.070, green: 0.450, blue: 0.760), Color(red: 0.130, green: 0.520, blue: 0.860), Color(red: 0.360, green: 0.380, blue: 0.950)])
    ]
}

func modeOption(_ id: String) -> ModeOption {
    modeOptions.first { $0.id == id } ?? modeOptions[0]
}

// MARK: - App icons

func appURL(_ id: String) -> URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
func title(_ id: String) -> String { appURL(id)?.deletingPathExtension().lastPathComponent ?? id }

struct AppIcon: View {
    var id: String
    var size: CGFloat
    var body: some View {
        Image(nsImage: appURL(id).map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}

struct BrandMark: View {
    var size: CGFloat = 30
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// A rounded glass tile that shows an SF Symbol with a tint.
struct IconTile: View {
    var symbol: String
    var tint: Color = Theme.accent
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(tint.opacity(0.13))
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .strokeBorder(tint.opacity(0.18), lineWidth: 0.8)
            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(tint)
        }
        .frame(width: size, height: size)
    }
}

struct StatusPill: View {
    var text: String
    var tint: Color
    var symbol: String
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            Text(text).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(tint.opacity(0.18), lineWidth: 0.8))
    }
}

// MARK: - Surfaces

/// Native window material (sidebar / bars).
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .behindWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blending
        view.state = .active
        view.isEmphasized = false
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
    }
}

/// White card used for grouped settings on the main canvas.
struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.cardFill)
                    .shadow(color: Color.black.opacity(0.055), radius: 14, x: 0, y: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.065), lineWidth: 1)
            )
    }
}

/// Small rounded label used for secondary facts.
struct Chip: View {
    var symbol: String?
    var text: String
    var tint: Color = .secondary
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            Text(text).font(.system(size: 11.5, weight: .medium))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color.primary.opacity(0.055), in: Capsule())
    }
}

/// Subtle inline button used in sheets and secondary actions.
struct TintButtonStyle: ButtonStyle {
    var tint: Color = Theme.accent
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(enabled ? tint : tint.opacity(0.4))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(tint.opacity(enabled ? (configuration.isPressed ? 0.20 : 0.11) : 0.05), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(tint.opacity(enabled ? 0.18 : 0.08), lineWidth: 0.8))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Quiet icon-only button with hover feedback.
struct IconButton: View {
    var symbol: String
    var help: String
    var tint: Color = .secondary
    var action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hover ? tint : Color.secondary)
                .frame(width: 30, height: 30)
                .background(Color.primary.opacity(hover ? 0.09 : 0.05), in: Circle())
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.8))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

/// Large soft-shadowed button used for primary calls to action.
struct GradientButtonStyle: ButtonStyle {
    var colors: [Color] = [Theme.accent, Theme.violet]
    var height: CGFloat = 42
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: height)
            .background(
                LinearGradient(colors: colors.map { enabled ? $0 : $0.opacity(0.35) }, startPoint: .leading, endPoint: .trailing),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
            )
            .shadow(color: colors[0].opacity(enabled ? 0.32 : 0), radius: 10, x: 0, y: 5)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The gradient icon header used by modal sheets.
struct SheetHeader: View {
    var symbol: String
    var title: String
    var subtitle: String
    var tint: Color = Theme.accent
    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 44, height: 44)
                    .shadow(color: tint.opacity(0.30), radius: 8, x: 0, y: 4)
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 21, weight: .bold, design: .rounded))
                Text(subtitle).font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
