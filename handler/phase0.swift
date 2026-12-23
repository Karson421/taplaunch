import AppKit

enum Mode: String, Decodable { case open, close, restart }

struct Action: Decodable {
    let id: String
    let name: String
    let mode: Mode
    let enabled: Bool
    let bundleIDs: [String]
    let debounceSeconds: Int

    func plan(running: Set<String>) -> (Mode, [String]) {
        switch mode {
        case .open, .restart: return (mode, bundleIDs)
        case .close: return (.close, bundleIDs.filter(running.contains))
        }
    }
}

struct Config: Decodable {
    let version: Int
    let actions: [Action]
}

// Follow the app's saved language preference without requiring the app to be running.
func helperPrefersChinese() -> Bool {
    UserDefaults(suiteName: "local.taplaunch.desktop")?.string(forKey: "TapLaunchLanguage") == "zh-Hans"
}

func htext(_ english: String, _ chinese: String) -> String {
    helperPrefersChinese() ? chinese : english
}


struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

func load(_ root: URL) throws -> [Action] {
    let data = try Data(contentsOf: root.appendingPathComponent("config.json"))
    let config = try JSONDecoder().decode(Config.self, from: data)
    var seen = Set<String>()
    guard config.version == 1, !config.actions.isEmpty else { throw Failure(htext("Version 1 and at least one action are required", "需要版本 1 和至少一个动作")) }
    for action in config.actions {
        guard action.id.wholeMatch(of: /[a-z0-9][a-z0-9-]{0,62}/) != nil,
              seen.insert(action.id).inserted, !action.bundleIDs.isEmpty,
              Set(action.bundleIDs).count == action.bundleIDs.count,
              action.bundleIDs.allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+/) != nil }),
              (1...3600).contains(action.debounceSeconds)
        else { throw Failure(htext("Check action IDs, duplicates, Bundle IDs, and debounce seconds", "请检查动作 ID、重复项、Bundle ID 和防重复秒数")) }
    }
    return config.actions.filter(\.enabled)
}

// Locate a single action. A single-button root keeps config.json directly in
// the root (used by local tests and older installs); the shared helper lives at
// the TapLaunch root and finds each button's config.json in its own subfolder.
struct LocatedAction {
    let action: Action
    let root: URL
}

func locate(_ id: String, root: URL) throws -> LocatedAction {
    let fm = FileManager.default
    if fm.fileExists(atPath: root.appendingPathComponent("config.json").path) {
        if let action = try load(root).first(where: { $0.id == id }) {
            return LocatedAction(action: action, root: root)
        }
    }
    let entries = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    for dir in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        guard fm.fileExists(atPath: dir.appendingPathComponent("config.json").path) else { continue }
        if let action = try load(dir).first(where: { $0.id == id }) {
            return LocatedAction(action: action, root: dir)
        }
    }
    throw Failure(htext("Action does not exist or is disabled", "动作不存在或已禁用"))
}

func appendLog(_ url: URL, _ line: String) {
    let fm = FileManager.default
    if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
    guard let handle = try? FileHandle(forWritingTo: url) else { return }
    defer { try? handle.close() }
    _ = try? handle.seekToEnd()
    try? handle.write(contentsOf: Data((line + "\n").utf8))
}

func generate(_ root: URL, actions: [Action]) throws {
    for action in actions {
        let label = "local.taplaunch.probe.\(root.lastPathComponent).\(action.id)"
        let trigger = root.appendingPathComponent(action.id + ".txt")
        let plist: [String: Any] = [
            "Label": label, "WatchPaths": [trigger.path], "ThrottleInterval": 10,
            "ProgramArguments": [root.appendingPathComponent("probe").path, "simulate", action.id],
            "StandardOutPath": root.appendingPathComponent("events.log").path,
            "StandardErrorPath": root.appendingPathComponent("errors.log").path
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try Data().write(to: trigger, options: .withoutOverwriting)
        try fingerprint(trigger).write(to: root.appendingPathComponent(action.id + ".stamp"), options: .withoutOverwriting)
        try data.write(to: root.appendingPathComponent(action.id + ".plist"), options: .withoutOverwriting)
    }
}

// WatchPaths can fire at registration. Only inspect metadata, never the payload.
func fingerprint(_ url: URL) throws -> Data {
    var info = stat()
    guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
        throw Failure(htext("Could not read trigger file metadata; refusing to run", "无法取得触发文件元数据，拒绝执行"))
    }
    return Data("\(info.st_ino):\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec)".utf8)
}

func accept(_ action: Action, root: URL, simulation: Bool, trigger: URL?) throws -> Bool {
    let file = root.appendingPathComponent((simulation ? "sim-" : "live-") + action.id + ".last")
    let fd = open(file.path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw Failure(htext("Could not open debounce record", "不能打开防重复记录")) }
    defer { close(fd) }
    guard flock(fd, LOCK_EX) == 0 else { throw Failure(htext("Could not lock debounce record", "不能锁定防重复记录")) }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
    if let trigger {
        let stamp = root.appendingPathComponent(action.id + ".stamp")
        let current = try fingerprint(trigger)
        let old = try Data(contentsOf: stamp)
        guard old != current else { return false }
        if !simulation {
            func time(_ data: Data) throws -> Int64 {
                let parts = String(decoding: data, as: UTF8.self).split(separator: ":")
                guard parts.count == 3, let sec = Int64(parts[1]), let ns = Int64(parts[2]),
                      (0...9000000000).contains(sec), (0..<1000000000).contains(ns)
                else { throw Failure(htext("Invalid timestamp record; repair the button", "时间记录异常，请修复按钮")) }
                return sec * 1000000000 + ns
            }
            let modified = try time(current)
            guard modified > (try time(old)) else { return false }
            let age = Date().timeIntervalSince1970 - Double(modified) / 1e9
            if age > 300 || age < -60 {
                try current.write(to: stamp, options: .atomic)
                return false
            }
        }
        try current.write(to: stamp, options: .atomic)
    }
    let now = Date().timeIntervalSince1970
    if let data = try handle.readToEnd(), let last = Double(String(decoding: data, as: UTF8.self)),
       now >= last, now - last < Double(action.debounceSeconds) { return false }
    try handle.truncate(atOffset: 0)
    try handle.seek(toOffset: 0)
    try handle.write(contentsOf: Data(String(now).utf8))
    return true
}

func execute(_ action: Action) throws -> [String] {
    let apps = action.bundleIDs.flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
    let (mode, ids) = action.plan(running: Set(apps.compactMap(\.bundleIdentifier)))
    var lines: [String] = []
    if mode == .restart {
        for app in apps where !app.terminate() { throw Failure(htext("App refused to quit", "应用拒绝退出")) }
        let deadline = Date().addingTimeInterval(20)
        while apps.contains(where: { !$0.isTerminated }) {
            guard Date() < deadline else { throw Failure(htext("Quit timed out; check for a save dialog", "退出超时，请检查保存对话框")) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
    }
    for id in ids {
        if mode == .open || mode == .restart {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            process.arguments = ["-b", id]
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw Failure(htext("Open failed: ", "打开失败：") + id) }
            lines.append("opened \(id)")
        } else {
            for app in apps where app.bundleIdentifier == id {
                guard app.terminate() else { throw Failure(htext("Quit request refused: ", "退出请求被拒绝：") + id) }
                lines.append("quit-requested \(id)")
            }
        }
    }
    return lines
}

// One launchd job watches the whole TapLaunch folder. On a folder change, check
// every enabled button's own trigger file and stamp, then execute each match.
func watchAll(root: URL, folder: URL) {
    let fm = FileManager.default
    let entries = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
    for dir in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        guard fm.fileExists(atPath: dir.appendingPathComponent("config.json").path) else { continue }
        let actions: [Action]
        do {
            actions = try load(dir)
        } catch {
            appendLog(dir.appendingPathComponent("errors.log"), "\(Date()) " + htext("Failed: ", "实验失败：") + "\(error)")
            print(htext("Failed: ", "实验失败：") + "\(error)")
            continue
        }
        for action in actions where action.id == dir.lastPathComponent {
            let trigger = folder.appendingPathComponent(action.id + ".txt")
            let stamp = dir.appendingPathComponent(action.id + ".stamp")
            guard fm.fileExists(atPath: trigger.path) else { continue }
            do {
                if !fm.fileExists(atPath: stamp.path) {
                    try fingerprint(trigger).write(to: stamp, options: .atomic)
                    continue
                }
                guard try accept(action, root: dir, simulation: false, trigger: trigger) else { continue }
                appendLog(dir.appendingPathComponent("events.log"), "\(Date()) \(action.id)")
                do {
                    for line in try execute(action) {
                        appendLog(dir.appendingPathComponent("events.log"), line)
                        print(line)
                    }
                } catch {
                    appendLog(dir.appendingPathComponent("errors.log"), "\(Date()) \(action.id) " + htext("Failed: ", "实验失败：") + "\(error)")
                    print(htext("Failed: ", "实验失败：") + "\(error)")
                }
            } catch {
                appendLog(dir.appendingPathComponent("errors.log"), "\(Date()) \(action.id) " + htext("Failed: ", "实验失败：") + "\(error)")
                print(htext("Failed: ", "实验失败：") + "\(error)")
            }
        }
    }
}

func run() throws {
    let root = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent()
    let args = Array(CommandLine.arguments.dropFirst())
    if args.count == 2, args[0] == "metadata" {
        _ = try fingerprint(URL(fileURLWithPath: args[1]))
        print("metadata-ok")
        return
    }
    if args.count == 3, args[0] == "watch-all" {
        let sharedRoot = URL(fileURLWithPath: args[1]).standardizedFileURL
        let folder = URL(fileURLWithPath: args[2]).standardizedFileURL
        watchAll(root: sharedRoot, folder: folder)
        return
    }
    if args == ["generate"] {
        let actions = try load(root)
        return try generate(root, actions: actions)
    }
    guard args.count >= 2 else { throw Failure(htext("Invalid arguments", "参数错误")) }
    let located = try locate(args[1], root: root)
    let action = located.action
    let actionRoot = located.root
    let command = args[0]
    if command == "plan" {
        let (mode, ids) = action.plan(running: Set(args.dropFirst(2)))
        print(([mode.rawValue] + ids).joined(separator: " "))
        return
    }
    let trigger: URL?
    switch (command, args.count) {
    case ("arm", 3), ("watch", 3):
        let url = URL(fileURLWithPath: args[2])
        if command == "arm" {
            try fingerprint(url).write(to: actionRoot.appendingPathComponent(action.id + ".stamp"), options: .atomic)
            return
        }
        print(Date(), action.id)
        trigger = url
    case ("simulate", 2): trigger = actionRoot.appendingPathComponent(action.id + ".txt")
    case ("live", 2): trigger = nil
    default: throw Failure(htext("Invalid arguments", "参数错误"))
    }
    let simulation = command == "simulate"
    guard try accept(action, root: actionRoot, simulation: simulation, trigger: trigger) else {
        print("skip", action.id)
        return
    }
    if simulation { print("event", action.id); return }
    for line in try execute(action) { print(line) }
}

do { try run() } catch {
    FileHandle.standardError.write(Data((htext("Failed: ", "实验失败：") + "\(error)\n").utf8))
    exit(1)
}
