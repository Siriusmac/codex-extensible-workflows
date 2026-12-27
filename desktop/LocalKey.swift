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

enum KeyInputError: LocalizedError {
    case wrongProvider, masked, invalid, missing, verification
    var errorDescription: String? {
        switch self {
        case .wrongProvider: "La chiave sembra appartenere all’altro fornitore. Controlla il profilo selezionato."
        case .masked: "La chiave è oscurata o incompleta. Usa la copia dal Portachiavi oppure incolla la chiave completa."
        case .invalid: "Controlla il prefisso e la presenza di spazi o caratteri non validi."
        case .missing: "Chiave non disponibile nel Portachiavi per questo profilo o accesso negato. Puoi scegliere File locale e incollare la chiave completa."
        case .verification: "Verifica del file locale non riuscita. Il profilo attivo non è cambiato."
        }
    }
}

enum APIKeyInput {
    static func parse(_ raw:String, openAI:Bool) throws -> Data {
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"\u{FEFF}\u{200B}"))
        var key = raw.trimmingCharacters(in:edges)
        let variable = openAI ? "OPENAI_API_KEY" : "ANTHROPIC_API_KEY"
        if key.hasPrefix("export ") { key = String(key.dropFirst(7)).trimmingCharacters(in:edges) }
        if let equals = key.firstIndex(of:"="), key[..<equals].trimmingCharacters(in:edges) == variable {
            key = String(key[key.index(after:equals)...]).trimmingCharacters(in:edges)
        }
        for prefix in ["Authorization:", "x-api-key:", "Bearer "] where key.lowercased().hasPrefix(prefix.lowercased()) {
            key = String(key.dropFirst(prefix.count)).trimmingCharacters(in:edges)
        }
        for (start,end) in [("\"","\""),("'","'"),("“","”"),("‘","’"),("`","`")] where key.count >= 2 && key.hasPrefix(start) && key.hasSuffix(end) {
            key = String(key.dropFirst().dropLast()).trimmingCharacters(in:edges)
        }
        if key.contains("…") || key.contains("...") || key.contains("•") || key.contains("*") || key.utf8.count <= 25 {
            throw KeyInputError.masked
        }
        guard key.hasPrefix("sk-"), key.utf8.count <= 8192,
              key.utf8.allSatisfy({ (33...126).contains($0) }),
              !key.contains(where:{ "\"'`;".contains($0) }) else { throw KeyInputError.invalid }
        guard key.hasPrefix("sk-ant-") != openAI else { throw KeyInputError.wrongProvider }
        return Data(key.utf8)
    }
}

extension LocalKey {
    func saveVerified(_ data:Data) throws {
        try save(data)
        guard read() == data else { throw KeyInputError.verification }
    }

    // Only called after explicit confirmation for the selected provider and profile.
    func copyFromKeychain(_ source:() -> Data?) throws {
        guard let data = source(), !data.isEmpty else { throw KeyInputError.missing }
        try saveVerified(data)
    }
}
