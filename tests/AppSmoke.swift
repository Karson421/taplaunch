import Foundation
@main struct Smoke {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let testLabel = "local.taplaunch.helper.smoke." + UUID().uuidString.lowercased()
        let engine = Engine(home:root, resources:URL(fileURLWithPath:"dist/TapLaunch.app/Contents/Resources"), helperLabel:testLabel)
        var b = ButtonSpec(name:"Local Smoke",bundleIDs:["local.taplaunch.missing"])
        defer {
            try? engine.remove(b)
            try? FileManager.default.removeItem(at:root)
        }
        try engine.mkdir(engine.cloud)
        try engine.install(b)
        var retired = b
        retired.mode = "toggle"
        try JSONEncoder().encode(retired).write(to: engine.dir(b).appendingPathComponent("button.json"))
        let migrated = try engine.list()
        precondition(migrated.first?.mode == "open" && migrated.first?.enabled == false && engine.helperActive())
        try engine.install(b)
        let restored = try engine.list()
        precondition(restored == [b] && engine.helperActive())
        let helper = engine.helper
        let file = engine.trigger(b)
        let result = try engine.run(helper.path,["watch",b.id,file.path])
        precondition(result.contains("skip"))
        b.enabled = false
        try engine.install(b)
        precondition(engine.helperActive() && !engine.exists(engine.plist(b)))
        let pausedConfig = try String(contentsOf: engine.dir(b).appendingPathComponent("config.json"), encoding: .utf8)
        precondition(pausedConfig.contains("\"enabled\":false"))
        b.enabled = true
        try engine.install(b)
        try engine.remove(b)
        try engine.remove(b)
        precondition(!engine.helperActive() && !engine.exists(engine.helperPlist) && !engine.exists(engine.dir(b)) && engine.exists(file))
        let ids = ["local.fixture.chrome","local.fixture.t3"]
        let separate = ButtonSpec.opening(ids,grouped:false,groupName:"",existing:[],appName:{$0})
        let grouped = ButtonSpec.opening(ids,grouped:true,groupName:"Work",existing:separate,appName:{$0})
        let all = separate + grouped
        defer { for item in all { try? engine.remove(item) } }
        precondition(Set(all.map(engine.trigger)).count == 3)
        for item in all {
            try engine.install(item)
            let output = root.appendingPathComponent(item.id + ".shortcut")
            let name = item.shortcutName(appName:{$0})
            try engine.run(engine.resources.appendingPathComponent("generate").path, [item.id,name,output.path],cwd:engine.resources)
            let path = try engine.run("/usr/bin/plutil",["-extract","WFWorkflowActions.1.WFWorkflowActionParameters.WFFileDestinationPath","raw",output.path])
            precondition(path.trimmingCharacters(in:.newlines) == "TapLaunch/" + engine.trigger(item).lastPathComponent)
        }
        precondition(all.allSatisfy { engine.exists(engine.trigger($0)) })
        precondition(engine.helperActive() && engine.exists(engine.helperPlist))
        let plistBefore = try Data(contentsOf: engine.helperPlist)
        var edited = all[0]
        edited.name = "Renamed Without Touching Helper"
        try engine.install(edited)
        let plistAfter = try Data(contentsOf: engine.helperPlist)
        precondition(plistAfter == plistBefore)
        print("PASS independent + grouped files, shared helper and shortcut paths")
        print("PASS install / repair / skip / pause / resume / uninstall")
    }
}
