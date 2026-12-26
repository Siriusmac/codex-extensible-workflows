import Foundation

struct Project: Identifiable, Codable, Equatable {
    let path: String
    var github: String
    var id: String { path }
    var folder: URL { URL(fileURLWithPath:path, isDirectory:true) }
    var name: String { folder.lastPathComponent }
    var available: Bool {
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath:path, isDirectory:&directory) && directory.boolValue
    }

    // Only keep owner and repository. Never persist credentials, queries or fragments.
    static func repository(_ input: String) -> String? {
        var value = input.trimmingCharacters(in:.whitespacesAndNewlines)
        if value.isEmpty { return "" }
        let prefixes = ["https://github.com/", "git@github.com:", "ssh://git@github.com/", "github.com/"]
        if let prefix = prefixes.first(where:{ value.lowercased().hasPrefix($0) }) {
            value.removeFirst(prefix.count)
        }
        if value.hasSuffix("/") { value.removeLast() }
        if value.hasSuffix(".git") { value.removeLast(4) }
        guard value.range(of:#"^[a-zA-Z0-9][a-zA-Z0-9-]{0,38}/[a-zA-Z0-9_.-]{1,100}$"#, options:.regularExpression) != nil,
              !value.hasSuffix("/."), !value.hasSuffix("/..") else { return nil }
        return "https://github.com/" + value
    }

    static func origin(_ folder: URL) -> String {
        let git = Process(), pipe = Pipe()
        git.executableURL = URL(fileURLWithPath:"/usr/bin/git")
        git.arguments = ["-C",folder.path,"config","--local","--no-includes","--get","remote.origin.url"]
        git.standardOutput = pipe
        git.standardError = FileHandle.nullDevice
        git.environment = ["PATH":"/usr/bin:/bin","GIT_CEILING_DIRECTORIES":folder.deletingLastPathComponent().path]
        do { try git.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        git.waitUntilExit()
        guard git.terminationStatus == 0, let raw = String(data:data,encoding:.utf8) else { return "" }
        return repository(raw) ?? ""
    }

    static func load(_ defaults: UserDefaults = .standard) -> [Project] {
        guard let data = defaults.data(forKey:"projects"),
              let items = try? JSONDecoder().decode([Project].self,from:data) else { return [] }
        return items.filter { $0.path.hasPrefix("/") && repository($0.github) == $0.github }
    }
}
