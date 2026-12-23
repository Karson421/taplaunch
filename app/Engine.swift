import Foundation

struct ButtonSpec: Codable, Identifiable, Equatable {
    var id = UUID().uuidString.lowercased()
    var name = ""
    var mode = "open"
    var bundleIDs = [String]()
    var enabled = true
    var debounceSeconds = 10
    var operation: String {
        switch mode {
        case "open": return L("Open")
        case "close": return L("Quit")
        case "restart": return L("Restart")
        default: return mode
        }
    }

    func shortcutName(appName: (String) -> String) -> String {
        let names = bundleIDs.map(appName)
        let custom = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = custom.isEmpty || custom == "TapLaunch Test" || names.contains(custom) || custom == String(names.joined(separator:" + ").prefix(60)) ? "" : " · " + custom
        let prefix = "TapLaunch · " + operation + " "
        // Leave room for the extension and for a count when a long group is abbreviated.
        func safe(_ value: String) -> String {
            value.replacingOccurrences(of: "/", with: "／").replacingOccurrences(of: ":", with: "：")
                .components(separatedBy: .controlCharacters).joined(separator: " ")
        }
        let full = safe(prefix + names.joined(separator:" + ") + suffix)
        if full.utf8.count <= 210 { return full }
        var short = safe(prefix + names.joined(separator:" + "))
        if short.utf8.count <= 210 { return short }
        while short.utf8.count > 175 { short.removeLast() }
        return short + "…" + (names.count > 1 ? " " + Lf("(%d apps)", names.count) : "")
    }
    var valid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        name.count <= 60 && !name.contains("/") && !name.contains(":") &&
        !bundleIDs.isEmpty && ["open","close","restart"].contains(mode) &&
        (UUID(uuidString: id) != nil || id == "taplaunch-test")
    }
}
struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
struct Engine {
    let fm = FileManager.default
    let home: URL
    let resources: URL
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         resources: URL = Bundle.main.resourceURL!,
         helperLabel: String = "local.taplaunch.helper") {
        self.home = home
        self.resources = resources
        self.helperLabel = helperLabel
    }
    var base: URL { home.appendingPathComponent("Library/Application Support/TapLaunch") }
    var agents: URL { home.appendingPathComponent("Library/LaunchAgents") }
    var cloud: URL { home.appendingPathComponent("Library/Mobile Documents/iCloud~is~workflow~my~workflows/Documents") }
    var folder: URL { cloud.appendingPathComponent("TapLaunch") }
    var domain: String { "gui/\(getuid())" }
    let legacy = "local.taplaunch.test.chrome"
    let helperLabel: String
    var helper: URL { base.appendingPathComponent("TapLaunch Helper") }
    var helperPlist: URL { agents.appendingPathComponent(helperLabel + ".plist") }
    func helperActive() -> Bool { active(helperLabel) }
    func dir(_ b: ButtonSpec) -> URL { base.appendingPathComponent(b.id) }
    func trigger(_ b: ButtonSpec) -> URL { folder.appendingPathComponent(b.id + ".txt") }
    func label(_ b: ButtonSpec) -> String { "local.taplaunch.button." + b.id }
    func plist(_ b: ButtonSpec) -> URL { agents.appendingPathComponent(label(b) + ".plist") }
    func exists(_ u: URL) -> Bool { fm.fileExists(atPath: u.path) }
    func mkdir(_ u: URL) throws { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
    @discardableResult func run(_ path: String, _ args: [String], cwd: URL? = nil) throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.currentDirectoryURL = cwd
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let msg = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw Problem(msg.isEmpty ? Lf("Operation failed: %@", path) : msg) }
        return msg
    }
    func active(_ name: String) -> Bool {
        (try? run("/bin/launchctl", ["print",domain + "/" + name])) != nil
    }
    func stop(_ name: String) throws {
        if active(name) { try run("/bin/launchctl", ["bootout",domain + "/" + name]) }
    }

    func encodeState(_ b: ButtonSpec) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(b)
    }
    func configData(_ b: ButtonSpec) throws -> Data {
        let state = try encodeState(b)
        let config: [String: Any] = ["version": 1, "actions": [try JSONSerialization.jsonObject(with: state)]]
        return try JSONSerialization.data(withJSONObject: config, options: [.sortedKeys])
    }
    func ensureHelperBinary() throws {
        try mkdir(base)
        let wanted = try Data(contentsOf: resources.appendingPathComponent("TapLaunch Helper"))
        if let current = try? Data(contentsOf: helper), current == wanted {
            let attrs = try? fm.attributesOfItem(atPath: helper.path)
            if (attrs?[.posixPermissions] as? NSNumber)?.intValue == 0o700 { return }
        }
        try wanted.write(to: helper, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
    }
    func helperJob(folder: URL) -> [String: Any] {
        ["Label": helperLabel,
         "WatchPaths": [folder.path],
         "ThrottleInterval": 1,
         "ProgramArguments": [helper.path, "watch-all", base.path, folder.path],
         "StandardOutPath": base.appendingPathComponent("events.log").path,
         "StandardErrorPath": base.appendingPathComponent("errors.log").path]
    }
    func ensureSharedHelper(folder: URL) throws {
        try ensureHelperBinary()
        let wanted = try PropertyListSerialization.data(fromPropertyList: helperJob(folder: folder), format: .xml, options: 0)
        let existing = try? Data(contentsOf: helperPlist)
        let wasActive = active(helperLabel)
        if existing == wanted {
            if !wasActive {
                try run("/bin/launchctl", ["bootstrap",domain,helperPlist.path])
                try run("/bin/launchctl", ["print",domain + "/" + helperLabel])
            }
            return
        }
        do {
            try stop(helperLabel)
            try wanted.write(to: helperPlist, options: .atomic)
            try run("/usr/bin/plutil", ["-lint",helperPlist.path])
            try run("/bin/launchctl", ["bootstrap",domain,helperPlist.path])
            try run("/bin/launchctl", ["print",domain + "/" + helperLabel])
        } catch {
            let reason = error
            try? stop(helperLabel)
            if let existing { try? existing.write(to: helperPlist, options: .atomic) }
            else if exists(helperPlist) { try? fm.removeItem(at: helperPlist) }
            if wasActive, existing != nil, exists(helperPlist) {
                _ = try? run("/bin/launchctl", ["bootstrap",domain,helperPlist.path])
            }
            throw reason
        }
    }
    func hasAnyButton() -> Bool {
        guard exists(base) else { return false }
        let entries = (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
        return entries.contains { exists($0.appendingPathComponent("button.json")) }
    }
    func cleanupUnusedHelper() throws {
        guard !hasAnyButton() else { return }
        try stop(helperLabel)
        let leftovers = [helperPlist, helper,
                         base.appendingPathComponent("events.log"),
                         base.appendingPathComponent("errors.log")]
        for file in leftovers where exists(file) { try fm.removeItem(at: file) }
    }
    // Migrates older per-button LaunchAgents into the single shared helper.
    func reconcile(_ buttons: [ButtonSpec]) throws {
        if buttons.isEmpty { try cleanupUnusedHelper(); return }
        guard exists(cloud) else { return }
        try mkdir(folder)
        try mkdir(base)
        try ensureHelperBinary()
        for b in buttons {
            let d = dir(b)
            try mkdir(d)
            let configURL = d.appendingPathComponent("config.json")
            let cfg = try configData(b)
            if (try? Data(contentsOf: configURL)) != cfg { try cfg.write(to: configURL, options: .atomic) }
            let stateURL = d.appendingPathComponent("button.json")
            let state = try encodeState(b)
            if (try? Data(contentsOf: stateURL)) != state { try state.write(to: stateURL, options: .atomic) }
            let stamp = d.appendingPathComponent(b.id + ".stamp")
            if b.enabled, exists(trigger(b)), !exists(stamp) {
                _ = try? run(helper.path, ["arm", b.id, trigger(b).path])
            }
        }
        try ensureSharedHelper(folder: folder)
        for b in buttons {
            if exists(plist(b)) {
                try? stop(label(b))
                try fm.removeItem(at: plist(b))
            }
            let oldProbe = dir(b).appendingPathComponent("probe")
            if exists(oldProbe) { try fm.removeItem(at: oldProbe) }
        }
    }
    func list() throws -> [ButtonSpec] {
        guard exists(base) else { return [] }
        let items: [ButtonSpec] = try fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil).compactMap { u -> ButtonSpec? in
            let file = u.appendingPathComponent("button.json")
            guard exists(file) else { return nil }
            var b = try JSONDecoder().decode(ButtonSpec.self, from: Data(contentsOf: file))
            // Retire legacy toggle agents without activating a replacement action.
            if b.mode == "toggle" && b.id == u.lastPathComponent {
                b.mode = "open"
                b.enabled = false
                try install(b)
            }
            guard b.valid, b.id == u.lastPathComponent else { throw Problem(L("Button configuration is damaged")) }
            return b
        }.sorted { $0.name < $1.name }
        try reconcile(items)
        return items
    }
    func prepare(_ b: ButtonSpec, at d: URL) throws -> URL {
        guard b.valid else { throw Problem(L("Enter a name and choose at least one app")) }
        try mkdir(d)
        let helper = d.appendingPathComponent("TapLaunch Helper")
        try Data(contentsOf: resources.appendingPathComponent("TapLaunch Helper")).write(to: helper, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
        try configData(b).write(to: d.appendingPathComponent("config.json"), options: .atomic)
        try run(helper.path, ["plan",b.id])
        return helper
    }
    func test(_ b: ButtonSpec) throws -> String {
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:tmp) }
        var copy = b
        copy.enabled = true
        return try run(prepare(copy, at:tmp).path, ["live",b.id])
    }
    func remove(_ b: ButtonSpec) throws {
        guard b.valid else { throw Problem(L("Invalid button")) }
        try stop(label(b))
        if exists(plist(b)) { try fm.removeItem(at:plist(b)) }
        if exists(dir(b)) { try fm.removeItem(at:dir(b)) }
        try cleanupUnusedHelper()
    }
    func install(_ b: ButtonSpec) throws {
        guard b.valid else { throw Problem(L("Invalid button")) }
        let d = dir(b), path = trigger(b)
        if b.enabled {
            guard exists(cloud) else { throw Problem(L("Turn on iCloud Drive and save a file once from Shortcuts first")) }
            try mkdir(folder)
            if !exists(path) { try Data().write(to:path,options:.withoutOverwriting) }
        }
        try mkdir(agents)
        try mkdir(d)
        try ensureHelperBinary()
        let stateURL = d.appendingPathComponent("button.json")
        let configURL = d.appendingPathComponent("config.json")
        let stampURL = d.appendingPathComponent(b.id + ".stamp")
        let tracked = [stateURL, configURL, stampURL]
        let backups = try tracked.map { exists($0) ? try Data(contentsOf:$0) : nil }
        let oldPlist = try? Data(contentsOf: helperPlist)
        let oldHelper = try? Data(contentsOf: helper)
        let wasActive = active(helperLabel)
        do {
            let newConfig = try configData(b)
            if (try? Data(contentsOf: configURL)) != newConfig { try newConfig.write(to: configURL, options: .atomic) }
            let newState = try encodeState(b)
            if (try? Data(contentsOf: stateURL)) != newState { try newState.write(to: stateURL, options: .atomic) }
            if b.enabled {
                _ = try run(helper.path, ["plan", b.id])
                _ = try run(helper.path, ["arm", b.id, path.path])
            }
            try ensureSharedHelper(folder: folder)
            try stop(label(b))
            if exists(plist(b)) { try fm.removeItem(at: plist(b)) }
            let oldProbe = d.appendingPathComponent("probe")
            if exists(oldProbe) { try fm.removeItem(at: oldProbe) }
            if b.id == "taplaunch-test" { try stop(legacy) }
        } catch {
            let reason = error
            try? stop(helperLabel)
            for (file, data) in zip(tracked, backups) {
                if let data { try? data.write(to: file, options: .atomic) }
                else if exists(file) { try? fm.removeItem(at: file) }
            }
            if let oldPlist { try? oldPlist.write(to: helperPlist, options: .atomic) }
            else if exists(helperPlist) { try? fm.removeItem(at: helperPlist) }
            if let oldHelper {
                try? oldHelper.write(to: helper, options: .atomic)
                try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: helper.path)
            } else if exists(helper) { try? fm.removeItem(at: helper) }
            if wasActive, exists(helperPlist) {
                _ = try? run("/bin/launchctl", ["bootstrap",domain,helperPlist.path])
            }
            throw reason
        }
    }
    func sign(_ b: ButtonSpec, shortcutName: String) throws -> URL {
        guard b.valid else { throw Problem(L("Invalid button")) }
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try mkdir(tmp)
        defer { try? fm.removeItem(at:tmp) }
        guard !shortcutName.isEmpty, !shortcutName.contains("/") else { throw Problem(L("Invalid shortcut name")) }
        let input = tmp.appendingPathComponent(shortcutName + ".shortcut")
        let out = dir(b).appendingPathComponent("Export")
        try mkdir(out)
        let file = out.appendingPathComponent(input.lastPathComponent)
        try run(resources.appendingPathComponent("generate").path,[b.id,shortcutName,input.path],cwd:resources)
        let signed = tmp.appendingPathComponent("signed")
        try mkdir(signed)
        let result = signed.appendingPathComponent(input.lastPathComponent)
        try run("/usr/bin/shortcuts",["sign","--mode","anyone","--input",input.path,"--output",result.path])
        try Data(contentsOf:result).write(to:file,options:.atomic)
        return file
    }
}

extension ButtonSpec {
    static func opening(_ ids: [String], grouped: Bool, groupName: String,
                        existing: [ButtonSpec], appName: (String) -> String) -> [ButtonSpec] {
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        guard !unique.isEmpty else { return [] }
        let groups = grouped ? [unique] : unique.map { [$0] }
        return groups.compactMap { targets in
            guard !existing.contains(where: {
                $0.mode == "open" && Set($0.bundleIDs) == Set(targets)
            }) else { return nil }
            let custom = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
            let automatic = targets.map(appName).joined(separator: " + ")
                .replacingOccurrences(of: ":", with: "：").replacingOccurrences(of: "/", with: "／")
            let name = targets.count > 1 && !custom.isEmpty ? custom : String(automatic.prefix(60))
            return ButtonSpec(name: name, bundleIDs: targets)
        }
    }
}
