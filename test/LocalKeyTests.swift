import Foundation
@main struct LocalKeyTests {
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        let fm = FileManager.default
        let key = LocalKey(openAI:false,profile:0,support:root)
        let file = key.directory.appendingPathComponent(key.name)
        let dummy = Data("fixture-only".utf8)
        let token = "sk-ant-" + String(repeating:"A",count:40)
        let otherToken = "sk-proj-" + String(repeating:"B",count:40)
        for paste in [token, "  “" + token + "”  ", "export ANTHROPIC_API_KEY=\"" + token + "\"",
                      "x-api-key: " + token, "Authorization: Bearer " + token, "\u{FEFF}" + token + "\n"] {
            let parsed = try APIKeyInput.parse(paste,openAI:false)
            precondition(parsed == Data(token.utf8))
        }
        let openAI = try APIKeyInput.parse("OPENAI_API_KEY='" + otherToken + "'",openAI:true)
        precondition(openAI == Data(otherToken.utf8))
        for bad in [otherToken,token + "…",token + " text",token + "\nHeader: value", "sk-ant-****"] {
            precondition((try? APIKeyInput.parse(bad,openAI:false)) == nil)
        }
        precondition((try? APIKeyInput.parse(token,openAI:true)) == nil)
        try key.save(dummy)
        do {
            try key.copyFromKeychain { nil }
            preconditionFailure("Missing source accepted")
        } catch KeyInputError.missing {}
        precondition(key.read() == dummy)
        var reads = 0
        try key.copyFromKeychain { reads += 1; return Data(token.utf8) }
        precondition(reads == 1 && key.read() == Data(token.utf8))
        try key.saveVerified(dummy)
        precondition(key.read() == dummy)
        precondition(LocalKey(openAI:true,profile:0,support:root).read() == nil)
        precondition(LocalKey(openAI:false,profile:1,support:root).read() == nil)
        let mode = try fm.attributesOfItem(atPath:file.path)[.posixPermissions] as? Int
        precondition(mode == 0o600)
        try fm.setAttributes([.posixPermissions:0o644],ofItemAtPath:file.path)
        precondition(key.read() == nil)
        try key.remove()
        let other = root.appendingPathComponent("other")
        try dummy.write(to:other)
        try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:other.path)
        try fm.createSymbolicLink(at:file,withDestinationURL:other)
        precondition(key.read() == nil)
        try key.save(Data("changed".utf8))
        let after = try Data(contentsOf:other)
        precondition(after == dummy)
        try key.remove()
        precondition(key.read() == nil)
    }
}
