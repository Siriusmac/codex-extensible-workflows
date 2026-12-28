import Foundation
import CryptoKit

struct Release: Decodable, Sendable {
    let tag_name: String
    let immutable: Bool?
    let draft: Bool
    let prerelease: Bool
    struct Asset: Decodable, Sendable {
        let name: String
        let browser_download_url: String
        let digest: String?
        let size: Int
    }
    let assets: [Asset]
    static let repo = "Siriusmac/codex-extensible-workflows"
    static let page = URL(string:"https://github.com/" + repo + "/releases")!
    static func appVersion(_ info: [String:Any]) -> String? {
        guard let base = info["CFBundleShortVersionString"] as? String,
              base.split(separator:".").count == 3, components(base) != nil else { return nil }
        guard let value = info["EWHotfix"] else { return base }
        guard let suffix = value as? String, components(base + "." + suffix) != nil else { return nil }
        return base + "." + suffix
    }
    static let current = appVersion(Bundle.main.infoDictionary ?? [:]) ?? "0.0.0"
    var version: String { tag_name.hasPrefix("v") ? String(tag_name.dropFirst()) : tag_name }
    static func components(_ v:String) -> [Int]? {
        guard v.range(of:#"^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}(?:\.[1-9][0-9]{0,5})?\z"#,options:.regularExpression) != nil else { return nil }
        return v.split(separator:".").compactMap{Int($0)}
    }
    func newer(than local:String) -> Bool {
        guard !draft,!prerelease,let a = Self.components(local),let b = Self.components(version) else { return false }
        return a.lexicographicallyPrecedes(b)
    }
    var package: Asset? {
        guard immutable == true,Self.components(version) != nil else { return nil }
        let name = "Extensible-Workflows-\(version)-arm64.zip"
        let url = "https://github.com/\(Self.repo)/releases/download/\(tag_name)/\(name)"
        return assets.first { asset in
            asset.name == name && asset.browser_download_url == url && (1...64_000_000).contains(asset.size) &&
            asset.digest?.range(of:#"^sha256:[a-f0-9]{64}$"#,options:.regularExpression) != nil
        }
    }
    static func latest() async throws -> Release? {
        var request = URLRequest(url:URL(string:"https://api.github.com/repos/\(repo)/releases/latest")!)
        request.timeoutInterval = 15
        request.setValue("Extensible-Workflows/" + current,forHTTPHeaderField:"User-Agent")
        let (data,response) = try await URLSession(configuration:.ephemeral).data(for:request)
        guard let http = response as? HTTPURLResponse,http.url == request.url else { throw URLError(.badServerResponse) }
        if http.statusCode == 404 { return nil }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Release.self,from:data)
    }
    static func matches(_ data:Data,asset:Asset) -> Bool {
        data.count == asset.size && "sha256:" + SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined() == asset.digest
    }
    static func command(_ binary:String,_ args:[String]) throws -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath:binary)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        try p.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw URLError(.cannotDecodeContentData) }
        return String(decoding:data,as:UTF8.self)
    }
    func prepare(in staging:URL) async throws -> URL {
        guard newer(than:Self.current), let asset = package,let url = URL(string:asset.browser_download_url) else { throw URLError(.badURL) }
        let (file,response) = try await URLSession(configuration:.ephemeral).download(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              response.url?.scheme == "https",["github.com","release-assets.githubusercontent.com","objects.githubusercontent.com"].contains(response.url?.host ?? ""),
              try Self.matches(Data(contentsOf:file,options:.mappedIfSafe),asset:asset) else { throw URLError(.badServerResponse) }
        let folder = "Extensible-Workflows-" + version
        let entries = try Self.command("/usr/bin/unzip",["-Z1",file.path]).split(separator:"\n")
        guard !entries.isEmpty,entries.allSatisfy({ $0.hasPrefix(folder + "/") && !$0.split(separator:"/").contains("..") }) else { throw URLError(.badURL) }
        _ = try Self.command("/usr/bin/ditto",["-x","-k",file.path,staging.path])
        let app = staging.appendingPathComponent(folder + "/Extensible Workflows.app")
        guard app.resolvingSymlinksInPath().path == app.path,
              let info = NSDictionary(contentsOf:app.appendingPathComponent("Contents/Info.plist")) as? [String:Any],
              info["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
              Self.appVersion(info) == version,
              info["CFBundleExecutable"] as? String == "Workflow" else { throw URLError(.cannotDecodeContentData) }
        _ = try Self.command("/usr/bin/codesign",["--verify","--deep","--strict",app.path])
        _ = try Self.command("/usr/bin/lipo",["-verify_arch","arm64",app.appendingPathComponent("Contents/MacOS/Workflow").path])
        return app
    }
}

struct PluginStatus: Decodable {
    let cli:String
    let available:String
    let installed:String?
    let active:Bool
    let outdated:Bool
    let duplicates:[String]
    let message:String?
    let backup:String?
    var summary:String {
        guard installed != nil else { return backup == nil ? "Non installato" : "Da verificare" }
        if !active { return "Disattivato" }
        if outdated { return "Aggiornamento disponibile" }
        return installed == available ? "Aggiornato" : "Versione diversa"
    }
}
