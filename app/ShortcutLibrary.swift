import Foundation

struct LibraryItem: Identifiable, Equatable {
    let id: UUID
    let name: String

    static func parse(_ output: String) -> [LibraryItem] {
        output.split(whereSeparator: \.isNewline).compactMap { line in
            guard line.hasSuffix(")"), let split = line.range(of:" (", options:.backwards),
                  let id = UUID(uuidString:String(line[split.upperBound...].dropLast())) else { return nil }
            return LibraryItem(id:id, name:String(line[..<split.lowerBound]))
        }
    }

    var branded: Bool {
        name.hasPrefix("TapLaunch · ") || name == "TapLaunch Test" || name.wholeMatch(of: /TapLaunch Test [0-9]+/) != nil
    }

    func matches(_ names: Set<String>) -> Bool {
        names.contains(name) || names.contains { base in
            let tail = name.dropFirst(base.count + 1)
            return name.hasPrefix(base + " ") && !tail.isEmpty && tail.allSatisfy(\.isNumber)
        }
    }
}

extension Engine {
    func library() throws -> [LibraryItem] {
        let raw = try run("/usr/bin/shortcuts", ["list","--show-identifiers"])
        let items = LibraryItem.parse(raw)
        guard raw.isEmpty || !items.isEmpty else { throw Problem(L("Could not parse the shortcut list")) }
        return items
    }

    func exports(for b: ButtonSpec) -> Set<String> {
        let files = (try? fm.contentsOfDirectory(at:dir(b).appendingPathComponent("Export"), includingPropertiesForKeys:nil)) ?? []
        var names = Set(files.filter { $0.pathExtension == "shortcut" }.map { $0.deletingPathExtension().lastPathComponent })
        if b.id == "taplaunch-test" { names.insert("TapLaunch Test") }
        return names
    }

    func candidates(_ all: [LibraryItem], buttons: [ButtonSpec], removed: Set<String>?) -> [LibraryItem] {
        let active = buttons.reduce(into: Set<String>()) { $0.formUnion(exports(for:$1)) }
        return all.filter { item in
            guard !item.matches(active) else { return false }
            if let removed { return item.matches(removed) }
            return item.branded
        }
    }
}
