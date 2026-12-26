import Foundation

struct Project: Identifiable, Codable, Equatable {
    let path: String
    var github: String
    var review: Review?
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

extension Project {
    struct Review: Codable, Equatable, Sendable {
        let date: Date
        let state: String
        var title: String {
            switch state {
            case "completed": "Ultima revisione"
            case "stopped": "Tentativo interrotto"
            default: "Tentativo fallito"
            }
        }
        func preferred(over old: Review?) -> Bool {
            guard let old else { return true }
            if (state == "completed") != (old.state == "completed") { return state == "completed" }
            return date > old.date
        }
    }

    // Decode just the run header, never load or run project scripts.
    private struct Header: Decodable {
        struct Arguments: Decodable { let tasks: [TaskInfo] }
        struct TaskInfo: Decodable { let id: String }
        let state: String
        let updatedAt: Double
        let args: Arguments
    }
    func history() -> Review? {
        let root = folder.resolvingSymlinksInPath().appendingPathComponent(".codex/workflow-runs")
        guard root.resolvingSymlinksInPath().path == root.path,
              let runs = try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) else { return nil }
        var best: Review?
        for run in runs {
            let url = root.appendingPathComponent(run.lastPathComponent).appendingPathComponent("state.json")
            guard url.resolvingSymlinksInPath().path == url.path,
                  let info = try? url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey]),
                  info.isRegularFile == true, let size = info.fileSize, size <= 16_777_216,
                  let data = try? Data(contentsOf:url,options:.mappedIfSafe),
                  let header = try? JSONDecoder().decode(Header.self,from:data),
                  !header.args.tasks.isEmpty, ["completed","failed","stopped"].contains(header.state),
                  header.updatedAt > 0, header.updatedAt <= Date().timeIntervalSince1970 * 1000 else { continue }
            let review = Review(date:Date(timeIntervalSince1970:header.updatedAt / 1000),state:header.state)
            if review.preferred(over:best) { best = review }
        }
        return best
    }
}
