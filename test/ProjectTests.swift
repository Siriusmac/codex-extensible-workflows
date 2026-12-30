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
        let canonical = root.resolvingSymlinksInPath()
        var linked = Project(path:canonical.path,github:expected)
        precondition(!linked.permitsLocalEdits(at:canonical.path))
        precondition(IssueAction.list.arguments(for:linked) == nil)
        linked.trustedOrigin = expected
        precondition(linked.permitsLocalEdits(at:canonical.path))
        precondition(!linked.permitsLocalEdits(at:canonical.path + "/other"))
        linked.issueAccess = "read"
        precondition(IssueAction.list.arguments(for:linked)?.last == "github.com/Test/repo")
        precondition(IssueAction.create("Test","").arguments(for:linked) == nil)
        precondition(IssueAction.close(42).arguments(for:linked) == nil)
        precondition(linked.repositoryAccess == "off")
        linked.codeAccess = "write"
        precondition(linked.repositoryAccess == "off")
        linked.codeOrigin = expected
        precondition(linked.repositoryAccess == "write")
        precondition(IssueAction.close(42).arguments(for:linked) == nil)
        defaults.set(try JSONEncoder().encode([linked]),forKey:"projects")
        precondition(Project.load(defaults).first?.repositoryAccess == "write")
        linked.github = "https://github.com/Test/other"
        precondition(linked.repositoryAccess == "off")
        linked.github = expected
        linked.codeAccess = "read"
        precondition(linked.repositoryAccess == "read")
        linked.issueAccess = "write"
        precondition(IssueAction.close(42).arguments(for:linked)?.contains("42") == true)
        precondition(IssueAction.create("--repo=other/test","-a").arguments(for:linked)?.contains("--title=--repo=other/test") == true)
        linked.github = "https://github.com/Test/other"
        precondition(!linked.permitsLocalEdits(at:canonical.path))
        linked.github = expected
        let source = UUID().uuidString
        let child = UUID().uuidString
        let step: [String:Any] = ["id":"a0","prompt":"read","options":["engine":"codex","label":"A"]]
        let op = ["state":"completed","value":"First report"]
        func store(_ id:String,_ edited:Bool) throws {
            let run = canonical.appendingPathComponent(".codex/workflow-runs/" + id)
            try FileManager.default.createDirectory(at:run,withIntermediateDirectories:true)
            var args:[String:Any] = ["tasks":[step],"goal":"Review"]
            var record:[String:Any] = ["name":"Test","id":id,"cwd":canonical.path,"updatedAt":3000,"state":"completed","operations":["parallel/guided/a0/agent/1":op]]
            if edited { args["executor"] = step; record["parentRunId"] = source }
            record["args"] = args
            try JSONSerialization.data(withJSONObject:record).write(to:run.appendingPathComponent("state.json"))
        }
        try store(source,false)
        precondition(linked.pending().first?.reports == ["First report"])
        linked.archived = [source]
        precondition(linked.pending().isEmpty)
        linked.archived = []
        try store(child,true)
        precondition(linked.pending().isEmpty)
    }
}
