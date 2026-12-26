import Foundation
import Darwin

// Only the credential helper accesses this directory. No keys in defaults or argv.
struct LocalKey {
    let directory: URL
    let name: String
    init(openAI: Bool, profile: Int, support: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")) {
        directory = support.appendingPathComponent("Extensible Workflows/Private", isDirectory:true)
        name = (openAI ? "openai" : "anthropic") + "-\(profile).key"
    }

    private func folder(create: Bool = false) throws -> Int32 {
        if create {
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        var info = stat()
        guard fstat(fd,&info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0 else {
            close(fd)
            throw CocoaError(.fileReadNoPermission)
        }
        return fd
    }

    func read() -> Data? {
        guard let dir = try? folder() else { return nil }
        defer { close(dir) }
        let fd = openat(dir,name,O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd,&info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
              (1...8192).contains(info.st_size) else { return nil }
        var data = Data(count:Int(info.st_size))
        let n = data.withUnsafeMutableBytes { Darwin.read(fd,$0.baseAddress, $0.count) }
        guard n == data.count, data.allSatisfy({ (33...126).contains($0) }) else { return nil }
        return data
    }

    func save(_ data:Data) throws {
        guard (1...8192).contains(data.count), data.allSatisfy({ (33...126).contains($0) }) else { throw CocoaError(.fileWriteUnknown) }
        let dir = try folder(create:true)
        defer { close(dir) }
        let temp = UUID().uuidString
        let fd = openat(dir,temp,O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC,mode_t(0o600))
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(fd); unlinkat(dir,temp,0) }
        let n = data.withUnsafeBytes { Darwin.write(fd,$0.baseAddress,$0.count) }
        guard n == data.count, fsync(fd) == 0, renameat(dir,temp,dir,name) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    func remove() throws {
        let dir = try folder()
        defer { close(dir) }
        guard unlinkat(dir,name,0) == 0 else { throw CocoaError(.fileWriteNoPermission) }
    }
}
