import Foundation

struct Invalid: Error {}
typealias Dict = [String: Any]
func generate() throws {
    let args = CommandLine.arguments
    guard args.count == 4,
          args[1].wholeMatch(of: /[a-z0-9][a-z0-9-]{0,62}/) != nil,
          !args[2].isEmpty else { throw Invalid() }
    let data = try Data(contentsOf: URL(fileURLWithPath: "shortcuts/template.plist"))
    guard var workflow = try PropertyListSerialization.propertyList(from: data, format: nil) as? Dict,
          var actions = workflow["WFWorkflowActions"] as? [Dict], actions.count == 2,
          actions[0]["WFWorkflowActionIdentifier"] as? String == "is.workflow.actions.number.random",
          actions[1]["WFWorkflowActionIdentifier"] as? String == "is.workflow.actions.documentpicker.save",
          var save = actions[1]["WFWorkflowActionParameters"] as? Dict,
          save["WFAskWhereToSave"] as? Bool == false,
          save["WFSaveFileOverwrite"] as? Bool == true,
          save["WFFileDestinationPath"] as? String == "MuseWake/wake.txt"
    else { throw Invalid() }
    save["WFFileDestinationPath"] = "TapLaunch/\(args[1]).txt"
    actions[1]["WFWorkflowActionParameters"] = save
    workflow["WFWorkflowActions"] = actions
    workflow["WFWorkflowName"] = args[2]
    let output = try PropertyListSerialization.data(fromPropertyList: workflow, format: .binary, options: 0)
    try output.write(to: URL(fileURLWithPath: args[3]), options: .withoutOverwriting)
}

do { try generate() } catch {
    FileHandle.standardError.write(Data("Generation failed. Check the action ID, template, and output path: \(error)\n".utf8))
    exit(1)
}
