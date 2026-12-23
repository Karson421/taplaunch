import Foundation
@main struct Names {
    static func main() {
        let ids = ["Google Chrome","T3 Code (Beta)"]
        let single = ButtonSpec.opening(ids + ids, grouped:false,groupName:"",existing:[],appName:{$0})
        precondition(single.map(\.bundleIDs) == ids.map { [$0] })
        precondition(single[0].id != single[1].id && single.allSatisfy { $0.valid && $0.mode == "open" })
        precondition(single[1].shortcutName(appName:{$0}) == "TapLaunch · 打开 T3 Code (Beta)")
        let group = ButtonSpec.opening(ids, grouped:true,groupName:"",existing:single,appName:{$0})
        precondition(group.count == 1 && group[0].bundleIDs == ids)
        precondition(group[0].shortcutName(appName:{$0}) == "TapLaunch · 打开 Google Chrome + T3 Code (Beta)")
        let remaining = ButtonSpec.opening(ids, grouped:false,groupName:"",existing:group + [single[0]],appName:{$0})
        precondition(remaining.count == 1 && remaining.first?.bundleIDs == [ids[1]])
        precondition(ButtonSpec.opening(ids.reversed(),grouped:true,groupName:"",existing:group,appName:{$0}).isEmpty)
        var b = ButtonSpec(id:"taplaunch-test", name:"TapLaunch Test", bundleIDs:["Google Chrome","T3 Code (Beta)"])
        func value() -> String { b.shortcutName { $0 } }
        precondition(value() == "TapLaunch · 打开 Google Chrome + T3 Code (Beta)")
        print(value())
        b.name = "工作"
        for (mode, label) in [("close","退出"),("restart","重启")] {
            b.mode = mode
            precondition(value() == "TapLaunch · " + label + " Google Chrome + T3 Code (Beta) · 工作")
        }
        b.bundleIDs = ["Foo/Bar"]
        b.name = "Foo/Bar"
        precondition(value() == "TapLaunch · 重启 Foo／Bar")
        b.bundleIDs = Array(repeating:"示例应用", count:100)
        precondition(value().utf8.count < 240 && value().contains("100 个应用"))
    }
}
