import Foundation
import CryptoKit

@main
struct ReleaseTests {
    static func main() throws {
        let data = Data("release".utf8)
        let digest = "sha256:" + SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
        let name = "Extensible-Workflows-0.10.0-arm64.zip"
        let url = "https://github.com/" + Release.repo + "/releases/download/v0.10.0/" + name
        func fixture(_ link:String,locked:Bool = true,preview:Bool = false) -> Release {
            let item = Release.Asset(name:name,browser_download_url:link,digest:digest,size:data.count)
            return Release(tag_name:"v0.10.0",immutable:locked,draft:false,prerelease:preview,assets:[item])
        }
        let release = fixture(url)
        let base = ["CFBundleShortVersionString":"0.9.8"]
        precondition(Release.appVersion(base) == "0.9.8")
        precondition(Release.appVersion(base.merging(["EWHotfix":"1"]) { _,v in v }) == "0.9.8.1")
        let patch = Release(tag_name:"v0.9.8.1",immutable:true,draft:false,prerelease:false,assets:[])
        precondition(patch.newer(than:"0.9.8"))
        precondition(!patch.newer(than:"0.9.8.1"))
        precondition(!patch.newer(than:"0.9.9"))
        let stable = Release(tag_name:"v0.9.9",immutable:true,draft:false,prerelease:false,assets:[])
        precondition(stable.newer(than:patch.version))
        precondition(release.newer(than:"0.9.8.1"))
        for bad in ["0.9.8.0","0.9.8.1.1","0.9.8.x","0.9.8.1-beta","0.9.8.1\n"] {
            precondition(Release.components(bad) == nil)
        }
        precondition(release.newer(than:"0.9.0"))
        precondition(!release.newer(than:"1.0.0"))
        precondition(!release.newer(than:"0.10.0"))
        precondition(!fixture(url,preview:true).newer(than:"0.9.0"))
        precondition(fixture(url,locked:false).package == nil)
        precondition(fixture(url.replacingOccurrences(of:"github.com",with:"elsewhere.example")).package == nil)
        precondition(Release.matches(data,asset:release.package!))
        precondition(!Release.matches(Data("invalid".utf8),asset:release.package!))
    }
}
