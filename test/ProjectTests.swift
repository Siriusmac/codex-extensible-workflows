import Foundation

@main
struct ProjectTests {
    static func main() throws {
        let expected = "https://github.com/Test/repo"
        for value in ["Test/repo","git@github.com:Test/repo.git","ssh://git@github.com/Test/repo.git","https://github.com/Test/repo/", "github.com/Test/repo"] {
            precondition(Project.repository(value) == expected)
        }
        for value in ["https://github.com.evil/Test/repo","owner/..","repo","https://key@github.com/Test/repo","Test/repo?secret=1","Test/repo#frag","file:///tmp/test","github.com/user/repo/tree/main"] {
            precondition(Project.repository(value) == nil)
        }
        precondition(Project.repository("") == "")
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        precondition(Project.origin(root) == expected)
        let project = Project(path:root.path,github:expected)
        let defaults = UserDefaults(suiteName:UUID().uuidString)!
        defaults.register(defaults:["projects":try JSONEncoder().encode([project])])
        precondition(Project.load(defaults) == [project])
        precondition(project.available)
        let oldData = try JSONSerialization.data(withJSONObject:[["path":root.path,"github":expected]])
        precondition((try? JSONDecoder().decode([Project].self,from:oldData)) == [project])
        func add(_ state:String,_ ms:Int) throws {
            let run = root.appendingPathComponent(".codex/workflow-runs/\(ms)")
            try FileManager.default.createDirectory(at:run,withIntermediateDirectories:true)
            let data = try JSONSerialization.data(withJSONObject:["state":state,"updatedAt":ms,"args":["tasks":[["id":"a0"]]]])
            try data.write(to:run.appendingPathComponent("state.json"))
        }
        try add("running",6000)
        precondition(project.history() == nil)
        try add("failed",4000)
        precondition(project.history()?.state == "failed")
        try add("completed",1000)
        try add("completed",3000)
        precondition(project.history()?.date == Date(timeIntervalSince1970:3))
    }
}
