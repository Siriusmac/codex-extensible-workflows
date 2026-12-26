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
