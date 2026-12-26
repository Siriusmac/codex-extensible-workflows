import Foundation
@main struct LocalKeyTests {
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        let fm = FileManager.default
        let key = LocalKey(openAI:false,profile:0,support:root)
        let file = key.directory.appendingPathComponent(key.name)
        let dummy = Data("fixture-only".utf8)
        try key.save(dummy)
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
