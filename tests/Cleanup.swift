import Foundation
@main struct TestCleanup {
    static func main() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:home) }
        let engine = Engine(home:home)
        let live = ButtonSpec(name:"T3",bundleIDs:["local.example"])
        let folder = engine.dir(live).appendingPathComponent("Export")
        try engine.mkdir(folder)
        let current = "TapLaunch · 打开 T3 Code (Beta)"
        try Data().write(to:folder.appendingPathComponent(current + ".shortcut"))
        let names = [current,current + " 1","Wake Muse","TapLaunch Test","TapLaunch Test 1","TapLaunch Test Private","TapLaunch · 打开 Old"]
        let rows = names.map { $0 + " (" + UUID().uuidString + ")" }.joined(separator:"\n")
        let all = LibraryItem.parse(rows + "\nnot a shortcut")
        precondition(all.map(\.name) == names)
        let candidates = engine.candidates(all,buttons:[live],removed:nil)
        precondition(candidates.map(\.name) == [names[3],names[4],names[6]])
        precondition(engine.candidates(all,buttons:[live],removed:[current]).isEmpty)
        precondition(engine.candidates(all,buttons:[],removed:[current]).map(\.name) == Array(names.prefix(2)))
        print("PASS orphan matches, duplicate suffix, shared exports, unrelated names")
    }
}
